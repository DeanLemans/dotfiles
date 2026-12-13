;; D1host (M93p), test box for the server
(use-modules (gnu)
             (srfi srfi-1)
             (nongnu packages linux)
             (nongnu system linux-initrd)
             (nonguix transformations)
             (gnu packages shells)
             (gnu packages admin)
             (guix packages)
             (guix utils)
             (ice-9 rdelim)
             (ice-9 regex)
             (sops secrets)
             (sops services sops))
(use-service-modules desktop guix linux networking shepherd ssh sysctl)

;; shared w/ chezmoi: user, addresses, ports
(define %shared
  (call-with-input-file (string-append (current-source-directory) "/../../home/.chezmoidata.toml")
    (lambda (port)
      (let loop ((entries '()))
        (let ((line (read-line port)))
          (if (eof-object? line)
              entries
              (let ((found (string-match "^([A-Za-z]+) *= *\"?([^\"# ]+)" line)))
                (loop (if found
                          (acons (match:substring found 1) (match:substring found 2) entries)
                          entries)))))))))

(define (shared name)
  (or (assoc-ref %shared name)
      (error "not in home/.chezmoidata.toml:" name)))

(define %store-path (load "store-path.scm"))
(define script (assq-ref %store-path 'script))
(define %sh (assq-ref %store-path 'sh))

;; this machine: what differs between boxes, change it here (+ home/.chezmoidata.toml)
(define %user (shared "serverUser"))
(define %host-name "D1host")
(define %disk-label "guix")               ; btrfs with the subvolumes rootfs, home, world, tmp
(define %efi? #t)                         ; #f = bios
(define %efi-label "EFI")                 ; only for efi
(define %boot-target "/boot/efi")         ; efi: the mount point. bios: the disk, e.g. "/dev/sda"
(define %smart-device "/dev/sda")         ; monit checks its smart status
(define %lan-subnet "192.168.178.0/24")   ; may ssh in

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
                                           ;; values can be store files too
                                           (list #$@(map (lambda (pair) #~(cons #$(car pair) #$(cdr pair)))
                                                         substitutions)))))))))

(define (protocol-ports transport)
  (string-join (map (lambda (entry) (number->string (cadr entry)))
                    (filter (lambda (entry) (eq? (caddr entry) transport)) %protocols))
               ", "))

(define %nftables-ruleset
  (file-with-substitutions
   "nftables.conf" (local-file "nftables.conf")
   (list (cons "@LAN_SUBNET@" %lan-subnet)
         (cons "@MAIN_PC@" (shared "mainPcAddress"))
         (cons "@MINECRAFT_PORT@" (shared "minecraftPort"))
         (cons "@BEDROCK_PORT@" (shared "bedrockPort"))
         (cons "@STATUS_PORT@" (number->string (protocol-port 'status)))
         (cons "@SITE_RULES@"
               (string-append "ip6 saddr 200::/7 tcp dport { " (protocol-ports 'tcp) " } accept\n"
                              "    ip6 saddr 200::/7 udp dport { " (protocol-ports 'udp) " } accept")))))

(define %monitrc
  (file-with-substitutions
   "monitrc" (local-file "monitrc")
   (list (cons "@SMART_DEVICE@" %smart-device)
         (cons "@SMARTCTL@" (file-append (specification->package "smartmontools") "/sbin/smartctl"))
         (cons "@NFT@" (file-append (specification->package "nftables") "/sbin/nft"))
         (cons "@MINECRAFT_PORT@" (shared "minecraftPort"))
         (cons "@PURPUR_PORT@" (shared "purpurPort"))
         (cons "@PUBLIC_PORT@" (shared "publicPort"))
         (cons "@NNCP_PORT@" (number->string (protocol-port 'nncp)))
         (cons "@PROTOCOL_CHECKS@"
               (apply string-append
                      (filter-map
                       (lambda (entry)
                         (let ((name (car entry)) (port (cadr entry)) (monit (cadddr entry)))
                           (cond ((string? monit)
                                  (format #f "check process ~a matching \"~a\"\n    group protocols\n" name monit))
                                 (monit
                                  (format #f "check host ~a with address 127.0.0.1\n    group ~a\n    if failed port ~a then alert\n"
                                          name (if (eq? monit 'networks) 'networks 'protocols) port))
                                 (else #f))))
                       %protocols))))))

;; packages by job. only the ones in %packages-enabled get installed

(define %packages-base
  (specifications->packages '("btrfs-progs" "curl" "git" "monit" "rsync" "smartmontools")))

(define %packages-backup
  (specifications->packages '("btrbk" "age")))

(define %packages-minecraft
  (specifications->packages '("openjdk@25" "jq" "unzip")))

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
        ;; ram runs low: asks the biggest process to quit (java saves the world, shepherd restarts it),
        ;; the kernel would just kill it. never what i need to get back in
        (service earlyoom-service-type
                 (earlyoom-configuration
                  (avoid-regexp "^(shepherd|sshd.*|yggdrasil)$")))
        (service zram-device-service-type
                 (zram-device-configuration
                  (size "4G")
                  (compression-algorithm 'zstd)
                  (priority 100)))
        ;; 1st of the month: drops generations older than a month + what nothing uses anymore.
        ;; arti is built outside the system, server-apply keeps its libraries
        (simple-service 'guix-gc shepherd-root-service-type
                        (list (shepherd-timer '(guix-gc) "0 12 1 * *"
                                              #~(#$(file-append (specification->package "guix") "/bin/guix")
                                                 "gc" "--delete-generations=1m")
                                              #:requirement '(user-processes guix-daemon))))))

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
                 `((,%user ,(load "home.scm"))))))

;; decrypted to /run/secrets at boot. age key in /root/.config/sops/age/keys.txt
;; (same key as main pc), encrypted file guix/secrets/secrets.yaml (sops guix/secrets/secrets.yaml),
;; recipients in .sops.yaml. a missing file stops the reconfigure
(define* (secret name #:optional (group "root"))
  (sops-secret (key (list name))
               (file (local-file "../secrets/secrets.yaml"))
               (group group)))

(define %services-secrets
  (list (service sops-secrets-service-type
                 (sops-service-configuration
                  (secrets (list (secret "dynv6-token")
                                 (secret "duckdns-token")
                                 (secret "mc-forwarding-secret" "minecraft")
                                 (secret "mc-management-secret" "minecraft")))))))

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

;; what server-apply restarts: a reconfigure leaves running services on the old config. nftables +
;; sops-secrets are one-shot, every port in protocols.scm is a service (nncp is started by hand)
(define %services-restart-list
  (list (simple-service 'restart-list etc-service-type
                        `(("restart-services"
                           ,(plain-file "restart-services"
                                        (string-join
                                         (append '("sops-secrets" "monit" "nftables" "diod" "arti" "i2pd")
                                                 (filter-map (lambda (entry)
                                                               (and (not (eq? (car entry) 'nncp))
                                                                    (symbol->string (car entry))))
                                                             %protocols))
                                         "\n" 'suffix)))))))

;; server-apply (my user, no sudo) leaves a request, root applies it within a minute, see apply.sh.
;; the timer runs /etc/server-apply ∴ a new apply.sh is used w/o restarting the timer.
;; build-binaries: arti + nostr (build.sh), after each apply + daily
(define %services-apply
  (list (simple-service 'server-apply-script etc-service-type
                        `(("server-apply" ,(script "server-apply" (local-file "apply.sh")
                                                   "git" "gnupg" "coreutils" "grep" "sed"))
                          ;; apply.sh only applies commits signed w/ this key (public, gpg --export)
                          ("server-apply-key.asc" ,(local-file "signing-key.asc"))))
        (simple-service 'server-apply shepherd-root-service-type
                        (list (shepherd-timer '(server-apply) "* * * * *"
                                              #~("/etc/server-apply")
                                              #:requirement '(networking user-processes))
                              (shepherd-timer '(build-binaries) "0 5 * * *"
                                              #~(#$(script "build-binaries" (local-file "build.sh")
                                                           "coreutils" "grep" "s6" "diffutils")
                                                 #$(local-file "../channels.scm"))
                                              #:requirement '(networking user-processes guix-daemon))))))

;; where the server can be reached, server-status prints it (∴ also the status page). built from
;; .chezmoidata.toml + protocols.scm. the onion only has the ports in arti.toml
(define %addresses
  (let* ((ygg (string-append "[" (shared "serverAddress") "]"))
         (name (shared "publicName"))
         (onion (shared "onionAddress"))
         (status (number->string (protocol-port 'status)))
         (url (lambda (scheme host port) (format #f "    ~a://~a:~a/\n" scheme host port)))
         (site-protocols '(http gemini gopher gophers finger spartan scorpion nex mercury text molerat scroll guppy)))
    (plain-file "server-addresses"
                (string-append
                 "reachable at\n"
                 "minecraft\n"
                 "  java: " name " or " (shared "publicNameBackup") ", yggdrasil " ygg ":" (shared "minecraftPort") "\n"
                 "  bedrock: " name ", port " (shared "bedrockPort") "\n"
                 "status (this page)\n"
                 "  http://" name ":" status "/ (curl " name ":" status ")\n"
                 "  http://" ygg ":" status "/\n"
                 "  finger status@" ygg ", tor: finger status@" onion "\n"
                 "site\n"
                 "  https://deanlemans.github.io\n"
                 "  yggdrasil:\n"
                 (apply string-append
                        (map (lambda (protocol) (url protocol ygg (protocol-port protocol))) site-protocols))
                 "  tor:\n"
                 (apply string-append
                        (map (lambda (protocol) (url protocol onion (protocol-port protocol))) '(http gemini gopher finger)))
                 "  gnunet: gnunet-search deanlemans\n"))))

;; server-status for finger + the status page (smolnet.sh), see status-snapshot.sh
(define %services-status-snapshot
  (list (simple-service 'server-addresses etc-service-type `(("server-addresses" ,%addresses)))
        (simple-service 'status-snapshot shepherd-root-service-type
                        (list (shepherd-timer '(status-snapshot) "*/10 * * * *"
                                              #~(#$(script "status-snapshot" (local-file "status-snapshot.sh")
                                                           "coreutils" "curl" "grep" "sed" "s6")
                                                 #$(local-file "../../home/dot_local/bin/executable_server-status"
                                                               "server-status"))
                                              #:requirement '(user-processes monit))))))

;; daily 04:30, see backup.sh
(define %services-backup
  (list (simple-service 'backup shepherd-root-service-type
                        (list (shepherd-timer '(backup) "30 4 * * *"
                                              #~(#$(script "backup" (local-file "backup.sh")
                                                           "btrbk" "btrfs-progs" "coreutils" "grep" "tar" "zstd" "age")
                                                 #$(local-file "btrbk.conf")
                                                 #$(local-file "backup-recipient.txt"))
                                              #:requirement '(user-processes))))))

;; public ipv4 -> dynv6 zone, so players use the name when the ip changes
(define %services-dns-update
  (list (simple-service 'dns-update shepherd-root-service-type
                        (list (shepherd-timer '(dns-update) "*/5 * * * *"
                                              #~(#$(script "dns-update" (local-file "dns-update.sh")
                                                           "coreutils" "curl" "grep"))
                                              #:requirement '(networking user-processes sops-secrets))))))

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
                                           (list #$%sh "-c"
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
                                         (list #$(script "boot-report" (local-file "boot-report.sh")
                                                       "coreutils" "grep" "iproute2")
                                               #$%user #$(shared "minecraftPort")))))))))

(define %services-minecraft ((load "minecraft.scm") shared))
(define %services-networks ((load "networks.scm") %user protocol-port))
(define %services-site ((load "site.scm") protocol-port (shared "serverAddress")))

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
          %services-apply
          %services-status-snapshot
          %services-networks
          %services-restart-list))

((compose (nonguix-transformation-guix)
          (nonguix-transformation-linux))
 (operating-system
   (host-name %host-name)
   (timezone "Europe/Amsterdam")
   (locale "en_US.utf8")

   ;; purpur needs one fast core. rest is hardening: zeroed + shuffled memory, no old vsyscall,
   ;; unused network protocols off
   (kernel-arguments (cons* "cpufreq.default_governor=performance"
                            "init_on_alloc=1"
                            "slab_nomerge"
                            "page_alloc.shuffle=1"
                            "randomize_kstack_offset=on"
                            "vsyscall=none"
                            "module_blacklist=dccp,sctp,rds,tipc"
                            %default-kernel-arguments))

   (bootloader (bootloader-configuration
                (bootloader (if %efi? grub-efi-bootloader grub-bootloader))
                (targets (list %boot-target))))

   ;; rootfs (/), rootfs/gnu/store (nested, no mount needed), home, world, tmp. no compression
   (file-systems (append
                  (list (file-system
                          (mount-point "/")
                          (device (file-system-label %disk-label))
                          (type "btrfs")
                          (options "subvol=rootfs"))
                        (file-system
                          (mount-point "/home")
                          (device (file-system-label %disk-label))
                          (type "btrfs")
                          (options "subvol=home"))
                        (file-system
                          (mount-point "/srv/minecraft")
                          (device (file-system-label %disk-label))
                          (type "btrfs")
                          (options "subvol=world"))
                        ;; on disk not tmpfs: guix builds in /tmp + minecraft = out of ram.
                        ;; no noexec, breaks guix builds
                        (file-system
                          (mount-point "/tmp")
                          (device (file-system-label %disk-label))
                          (type "btrfs")
                          (options "subvol=tmp")
                          (flags '(no-suid no-dev))))
                  (if %efi?
                      (list (file-system
                              (mount-point %boot-target)
                              (device (file-system-label %efi-label))
                              (type "vfat")))
                      '())
                  %base-file-systems))

   ;; build: compiles arti + nostr (apply.sh)
   (groups (cons* (user-group (name "minecraft") (system? #t))
                  (user-group (name "build") (system? #t))
                  %base-groups))

   ;; minecraft runs the servers: a bad plugin only gets those, not my account
   (users (cons* (user-account
                   (name %user)
                   (group "users")
                   (shell (file-append fish "/bin/fish"))
                   ;; no wheel: nothing daily needs root (server-apply asks apply.sh), so a break-in on
                   ;; my user doesnt reach root. root jobs: su -. minecraft: read its files
                   ;; wheel back for now: root has no working password yet. remove it once `su -` works
                   (supplementary-groups '("wheel" "netdev" "minecraft")))
                 (user-account
                   (name "minecraft")
                   (group "minecraft")
                   (system? #t)
                   (home-directory "/home/minecraft")
                   (shell (file-append shadow "/sbin/nologin")))
                 (user-account
                   (name "build")
                   (group "build")
                   (system? #t)
                   (home-directory "/var/lib/build")
                   (shell (file-append shadow "/sbin/nologin")))
                 %base-user-accounts))

   ;; mc runs itself as minecraft, without a password: thats less rights than i have. wheel is empty
   (sudoers-file (plain-file "sudoers"
                             (string-append "root ALL=(ALL) ALL\n"
                                            "%wheel ALL=ALL\n"
                                            %user " ALL=(minecraft) NOPASSWD: ALL\n")))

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
                                                                 ("net.ipv6.conf.default.accept_redirects" . "0")
                                                                 ("net.ipv4.conf.all.secure_redirects" . "0")
                                                                 ("net.ipv4.conf.default.secure_redirects" . "0")
                                                                 ("net.ipv4.conf.all.accept_source_route" . "0")
                                                                 ("net.ipv4.conf.default.accept_source_route" . "0")
                                                                 ("net.ipv6.conf.all.accept_source_route" . "-1")
                                                                 ("net.ipv6.conf.default.accept_source_route" . "-1")
                                                                 ("net.core.bpf_jit_harden" . "2")
                                                                 ("fs.protected_fifos" . "2")
                                                                 ("fs.protected_regular" . "2")
                                                                 ;; bbr: better for players on bad connections (?)
                                                                 ("net.core.default_qdisc" . "fq")
                                                                 ("net.ipv4.tcp_congestion_control" . "bbr"))
                                                               %default-sysctl-settings)))))))))
