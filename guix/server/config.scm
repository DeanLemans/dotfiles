;; D1host (M93p), test box for the server
(use-modules (gnu)
             (srfi srfi-1)
             (nongnu packages linux)
             (nongnu system linux-initrd)
             (nonguix transformations)
             (gnu packages shells)
             (guix packages)
             (sops services sops))
(use-service-modules desktop dns guix linux mcron networking shepherd ssh sysctl)

;; site ports (protocols.scm): same port twice = error
(define %protocols (load "protocols.scm"))

(for-each (lambda (entry)
            (when (> (count (lambda (other)
                              (and (= (cadr entry) (cadr other))
                                   (eq? (caddr entry) (caddr other))))
                            %protocols)
                     1)
              (error "port used twice in protocols.scm:" entry)))
          %protocols)

(define (protocol-port name)
  (let ((entry (assq name %protocols)))
    (unless entry
      (error "not in protocols.scm:" name))
    (cadr entry)))

(define (file-with-substitutions name file substitutions)
  (computed-file name
                 #~(begin
                     (use-modules (ice-9 textual-ports) (ice-9 string-fun) (srfi srfi-1))
                     (call-with-output-file #$output
                       (lambda (port)
                         (put-string port
                                     (fold (lambda (pair text)
                                             (string-replace-substring text (car pair) (cdr pair)))
                                           (call-with-input-file #$file get-string-all)
                                           '#$substitutions)))))))

(define (protocol-ports transport)
  (string-join (map (lambda (entry) (number->string (cadr entry)))
                    (filter (lambda (entry) (eq? (caddr entry) transport)) %protocols))
               ", "))

(define %nftables-ruleset
  (file-with-substitutions
   "nftables.conf" (local-file "nftables.conf")
   (list (cons "@SITE_RULES@"
               (string-append "ip6 saddr 200::/7 tcp dport { " (protocol-ports 'tcp) " } accept\n"
                              "    ip6 saddr 200::/7 udp dport { " (protocol-ports 'udp) " } accept")))))

(define %monitrc
  (file-with-substitutions
   "monitrc" (local-file "monitrc")
   (list (cons "@PROTOCOL_CHECKS@"
               (apply string-append
                      (filter-map
                       (lambda (entry)
                         (let ((name (car entry)) (port (cadr entry)) (monit (cadddr entry)))
                           (cond ((string? monit)
                                  (format #f "check process ~a matching \"~a\"\n    group protocols\n" name monit))
                                 (monit
                                  (format #f "check host ~a with address 127.0.0.1\n    group protocols\n    if failed port ~a then alert\n" name port))
                                 (else #f))))
                       %protocols))))))

;; packages by job. only the ones in %packages-enabled get installed

(define %packages-base
  (specifications->packages '("btrfs-progs" "curl" "git" "monit" "smartmontools")))

(define %packages-backup
  (specifications->packages '("btrbk" "age")))

(define %packages-shell
  (specifications->packages '("fish")))

(define %packages-minecraft
  (specifications->packages '("openjdk@25")))

(define %packages-networks
  (specifications->packages '("i2pd" "gnunet" "python-meshtastic")))

(define %packages-site
  (specifications->packages '("quark" "gmid" "geomyidae" "inetutils" "pandoc")))

(define %packages-files
  (specifications->packages '("diod" "netcat-openbsd")))

(define %packages-enabled
  (append %packages-base
          %packages-backup
          %packages-minecraft
          %packages-files))

;; services by job. only the ones in %services-enabled run

(define %services-base
  (list (service dhcpcd-service-type)
        ;; creates /run/user/<uid> on login (also ssh), guix home needs it
        (service elogind-service-type)
        (service openssh-service-type
                 (openssh-configuration
                  (password-authentication? #f)
                  (permit-root-login #f)))
        (service nftables-service-type
                 (nftables-configuration
                  (ruleset %nftables-ruleset)))
        (service openntpd-service-type)
        (service zram-device-service-type
                 (zram-device-configuration
                  (size "4G")
                  (compression-algorithm 'zstd)
                  (priority 100)))))

;; private key in /etc/yggdrasil-private.conf, never in the repo.
;; no relay yet ∴ public NL peers, tls only
(define %services-yggdrasil
  (list (service yggdrasil-service-type
                 (yggdrasil-configuration
                  (json-config
                   '((peers . #("tls://cirno.nadeko.net:44442"
                                "tls://5.252.118.13:443"
                                "tls://nl1.route172.de:443?key=000000002643ae27bad63e2a81f1d30554ce9ea634f5990062a9e079e23593cd"))
                     (multicast-interfaces . #())))))))

(define %services-home
  (list (service guix-home-service-type
                 `(("d1user" ,(load "home.scm"))))))

;; decrypted to /run/secrets at boot. age key in /root/.config/sops/age/keys.txt
;; (same key as main pc), encrypted files in guix/secrets/, recipients in .sops.yaml
(define %services-secrets
  (list (service sops-secrets-service-type
                 (sops-service-configuration
                  (secrets '())))))

;; monit refuses a config thats readable by others ∴ copy out of the store, 0700
(define %services-monitoring
  (list (simple-service 'monit shepherd-root-service-type
                        (list (shepherd-service
                               (provision '(monit))
                               (requirement '(user-processes networking))
                               (documentation "monit, see guix/server/monitrc.")
                               (start #~(lambda _
                                          (unless (file-exists? "/var/lib/monit")
                                            (mkdir "/var/lib/monit"))
                                          (copy-file #$%monitrc "/var/lib/monit/monitrc")
                                          (chmod "/var/lib/monit/monitrc" #o700)
                                          ((make-forkexec-constructor
                                            (list #$(file-append (specification->package "monit") "/bin/monit")
                                                  "-I" "-c" "/var/lib/monit/monitrc")
                                            #:log-file "/var/log/monit-daemon.log"))))
                               (stop #~(make-kill-destructor)))))))

;; daily 04:30, see backup.sh
(define %services-backup
  (list (simple-service 'backup shepherd-root-service-type
                        (list (shepherd-timer '(backup) "30 4 * * *"
                                              #~("/bin/sh" #$(local-file "backup.sh")
                                                 #$(local-file "btrbk.conf")
                                                 #$(local-file "backup-recipient.txt"))
                                              #:requirement '(user-processes))))))

;; public ipv4 -> dynv6 zone, so players use the name when the ip changes
(define %services-dns-update
  (list (simple-service 'dns-update shepherd-root-service-type
                        (list (shepherd-timer '(dns-update) "*/5 * * * *"
                                              #~("/bin/sh" #$(local-file "dns-update.sh"))
                                              #:requirement '(networking user-processes))))))

;; always #t, a failed fastfetch must not block the console login
(define %services-console
  (list (simple-service 'fastfetch-console shepherd-root-service-type
                        (list (shepherd-service
                               (provision '(fastfetch-console))
                               (requirement '(user-processes host-name udev virtual-terminal))
                               (one-shot? #t)
                               (documentation "Print fastfetch on tty1 once at boot.")
                               (start #~(lambda _
                                          (spawn-command
                                           (list "/bin/sh" "-c"
                                                 (string-append #$(file-append (specification->package "fastfetch")
                                                                               "/bin/fastfetch")
                                                                " >/dev/tty1 2>&1")))
                                          #t)))))))

(define %services-boot-report
  (list (simple-service 'boot-report shepherd-root-service-type
                        (list (shepherd-service
                               (provision '(boot-report))
                               (requirement '(user-processes))
                               (one-shot? #t)
                               (documentation "Print the status checks on tty1 after boot.")
                               (start #~(make-forkexec-constructor
                                         (list "/bin/sh" #$(local-file "boot-report.sh")
                                               #$(file-append (specification->package "monit") "/bin/monit")))))))))

(define %services-minecraft (load "minecraft.scm"))
(define %services-networks (load "networks.scm"))
(define %services-site ((load "site.scm") protocol-port))

(define %services-dns
  (list (service unbound-service-type)))

(define %services-jobs
  (list (service mcron-service-type)))

(define %services-enabled
  (append %services-base
          %services-yggdrasil
          %services-home
          %services-secrets
          %services-monitoring
          %services-dns-update
          %services-console
          %services-minecraft
          %services-site
          %services-boot-report
          %services-backup
          %services-networks))

((compose (nonguix-transformation-guix)
          (nonguix-transformation-linux))
 (operating-system
   (host-name "D1host")
   (timezone "Europe/Amsterdam")
   (locale "en_US.utf8")

   ;; purpur needs one fast core
   (kernel-arguments (cons "cpufreq.default_governor=performance"
                           %default-kernel-arguments))

   (bootloader (bootloader-configuration
                (bootloader grub-efi-bootloader)
                (targets '("/boot/efi"))))

   ;; btrfs label guix: rootfs (/), rootfs/gnu/store (nested, no mount needed),
   ;; home, world, tmp. no compression
   (file-systems (append
                  (list (file-system
                          (mount-point "/")
                          (device (file-system-label "guix"))
                          (type "btrfs")
                          (options "subvol=rootfs"))
                        (file-system
                          (mount-point "/home")
                          (device (file-system-label "guix"))
                          (type "btrfs")
                          (options "subvol=home"))
                        (file-system
                          (mount-point "/srv/minecraft")
                          (device (file-system-label "guix"))
                          (type "btrfs")
                          (options "subvol=world"))
                        ;; on disk not tmpfs: guix builds in /tmp + minecraft = out of ram.
                        ;; no noexec, breaks guix builds
                        (file-system
                          (mount-point "/tmp")
                          (device (file-system-label "guix"))
                          (type "btrfs")
                          (options "subvol=tmp")
                          (flags '(no-suid no-dev)))
                        (file-system
                          (mount-point "/boot/efi")
                          (device (file-system-label "EFI"))
                          (type "vfat")))
                  %base-file-systems))

   (users (cons (user-account
                  (name "d1user")
                  (group "users")
                  (shell (file-append fish "/bin/fish"))
                  (supplementary-groups '("wheel" "netdev")))
                %base-user-accounts))

   (packages (append %packages-enabled
                     %base-packages))

   (services (append %services-enabled
                     (modify-services %base-services
                       ;; tty1 waits for fastfetch + doesnt clear the screen
                       (mingetty-service-type config =>
                                              (if (string=? (mingetty-configuration-tty config) "tty1")
                                                  (mingetty-configuration
                                                   (inherit config)
                                                   (clear-on-logout? #f)
                                                   (shepherd-requirement
                                                    (cons 'fastfetch-console
                                                          (mingetty-configuration-shepherd-requirement config))))
                                                  config))
                       (sysctl-service-type config =>
                                            (sysctl-configuration
                                             (settings (append '(("kernel.yama.ptrace_scope" . "1")
                                                                 ("kernel.kptr_restrict" . "2")
                                                                 ("net.ipv4.conf.all.accept_redirects" . "0")
                                                                 ("net.ipv4.conf.default.accept_redirects" . "0")
                                                                 ("net.ipv4.conf.all.send_redirects" . "0")
                                                                 ("net.ipv4.conf.default.send_redirects" . "0")
                                                                 ("net.ipv6.conf.all.accept_redirects" . "0")
                                                                 ("net.ipv6.conf.default.accept_redirects" . "0"))
                                                               %default-sysctl-settings)))))))))
