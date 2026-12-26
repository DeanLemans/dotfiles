;; D1host (M93p), test box for server
(use-modules (gnu)
             (srfi srfi-1)
             (nongnu packages linux)
             (nongnu system linux-initrd)
             (nonguix transformations)
             (gnu packages shells)
             (gnu packages admin)
             (guix channels)
             (guix packages)
             (guix utils)
             (ice-9 match)
             (ice-9 rdelim)
             (ice-9 regex)
             (sops secrets)
             (sops services sops))
(use-service-modules admin desktop dns guix linux monitoring networking shepherd ssh sysctl)

;; shared w/ chezmoi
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

(define %channels (load "../channels.scm"))
(define %store-path (load "store-path.scm"))
(define script (assq-ref %store-path 'script))
(define with-substitutions (assq-ref %store-path 'with-substitutions))
(define %sh (assq-ref %store-path 'sh))

;; differs /machine (+ home/.chezmoidata.toml)
(define %user (shared "serverUser"))
(define %host-name "D1host")
(define %disk-label "guix")               ; btrfs with the subvolumes rootfs, home, world, tmp
(define %efi? #t)                         ; #f = bios
(define %efi-label "EFI")                 ; only for efi
(define %boot-target "/boot/efi")         ; efi: the mount point. bios: the disk, e.g. "/dev/sda"
(define %smart-device "/dev/sda")         ; monit checks its smart status
(define %watchdog "iTCO_wdt")             ; chip that resets it, cat /sys/class/watchdog/*/identity
(define %lan-subnet "192.168.178.0/24")   ; may ssh in

;; same port twice = error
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

(define (protocol-ports transport)
  (string-join (map (lambda (entry) (number->string (cadr entry)))
                    (filter (lambda (entry) (eq? (caddr entry) transport)) %protocols))
               ", "))

(define %nftables-ruleset
  (with-substitutions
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
  (with-substitutions
   "monitrc" (local-file "monitrc")
   (list (cons "@SMART_DEVICE@" %smart-device)
         (cons "@SMARTCTL@" (file-append (specification->package "smartmontools") "/sbin/smartctl"))
         (cons "@BTRFS@" (file-append (specification->package "btrfs-progs") "/bin/btrfs"))
         (cons "@NFT@" (file-append (specification->package "nftables") "/sbin/nft"))
         (cons "@MINECRAFT_PORT@" (shared "minecraftPort"))
         (cons "@PURPUR_PORT@" (shared "purpurPort"))
         (cons "@PUBLIC_PORT@" (shared "publicPort"))
         (cons "@PUBLIC_NAME@" (shared "publicName"))
         (cons "@PUBLIC_NAME_BACKUP@" (shared "publicNameBackup"))
         (cons "@NNCP_PORT@" (number->string (protocol-port 'nncp)))
         (cons "@PROTOCOL_CHECKS@"
               (apply string-append
                      (filter-map
                       (lambda (entry)
                         (let ((name (car entry)) (port (cadr entry)) (monit (cadddr entry)))
                           (cond ((string? monit)
                                  (format #f "check process ~a matching \"~a\"\n    group protocols\n" name monit))
                                 (monit
                                  (format #f "check host ~a with address 127.0.0.1\n    every \"*/2 * * * *\"\n    group protocols\n    if failed port ~a then alert\n"
                                          name port))
                                 (else #f))))
                       %protocols))))))

;; only ones in %packages-enabled get installed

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

;; only ones in %services-enabled run

(define %services-base
  (list (service dhcpcd-service-type)
        ;; creates /run/user/<uid> on login, guix home needs it
        (service elogind-service-type)
        (service openssh-service-type
                 (openssh-configuration
                  (password-authentication? #f)
                  (permit-root-login #f)))
        (service nftables-service-type
                 (nftables-configuration
                  (ruleset %nftables-ruleset)))
        (service openntpd-service-type)
        ;; low ram: asks biggest process to quit, kernel would just kill it. java + what i need to get back in only when nothing else is left
        (service earlyoom-service-type
                 (earlyoom-configuration
                  (avoid-regexp "^(shepherd|sshd.*|yggdrasil|java)$")))
        (service zram-device-service-type
                 (zram-device-configuration
                  (size "4G")
                  (compression-algorithm 'zstd)
                  (priority 100)))
        ;; weekly like logs of services, these arent from one
        (simple-service 'more-logs log-rotation-service-type
                        '("/var/log/monit.log" "/var/log/server-apply.log" "/var/log/server-build.log"))
        ;; reads everything once a month ∴ rotten blocks show up in monit (disk-errors) before backups are full of them
        (service btrfs-scrub-service-type
                 (btrfs-scrub-configuration
                  (schedule "0 6 1-7 * 0")))))

;; asks root servers itself + remembers ∴ dns of provider can break. only for this machine (127.0.0.1)
;; provider stays behind it in /etc/resolv.conf ∴ unbound down = slower, not offline
(define %services-dns
  (list (service unbound-service-type)
        (simple-service 'dns-order etc-service-type
                        `(("resolvconf.conf"
                           ,(plain-file "resolvconf.conf"
                                        "resolv_conf=/etc/resolv.conf\nname_servers=127.0.0.1\nresolv_conf_local_only=NO\n"))))))

;; private key in /etc/yggdrasil-private.conf, never in repo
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

;; decrypted to /run/secrets at boot, age key in /root/.config/sops/age/keys.txt (same as main pc)
;; edit: sops guix/secrets/secrets.yaml. missing file stops reconfigure
(define* (secret name #:optional (group "root"))
  (sops-secret (key (list name))
               (file (local-file "../secrets/secrets.yaml"))
               (group group)))

(define %services-secrets
  (list (service sops-secrets-service-type
                 (sops-service-configuration
                  (secrets (list (secret "dynv6-token")
                                 (secret "duckdns-token")
                                 (secret "alert-mail")
                                 (secret "mc-forwarding-secret" "minecraft")
                                 (secret "mc-management-secret" "minecraft")))))))

;; root runs copy from store, never the one in my home
(define %server-status
  (local-file "../../home/dot_local/bin/executable_server-status" "server-status"))

;; monit refuses config readable by others ∴ copy out of store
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
                               (stop #~(make-kill-destructor)))))
        ;; traffic row of dashboard
        (service vnstat-service-type)))

;; not `daemon` ∵ low priority = resets machine thats just busy
(define %services-watchdog
  (list (simple-service 'watchdog shepherd-root-service-type
                        (list (shepherd-service
                               (provision '(watchdog))
                               (requirement '(user-processes udev))
                               (documentation "Reset the machine when the kernel hangs, see watchdog.sh.")
                               (respawn-delay 5)
                               (start #~(make-forkexec-constructor
                                         (list #$(script "watchdog" (local-file "watchdog.sh") "watchdogd") #$%watchdog)
                                         #:log-file "/var/log/watchdog.log"))
                               (stop #~(make-kill-destructor)))))))

;; every timer except server-apply: name, schedule, time limit, requirement, command
;; server-job.sh reports when 1 fails ∴ requirement only what it cant start without, else it waits + nobody knows
(define %jobs
  (list
   (list 'alert "*/5 * * * *" "4m" '(networking user-processes)
         (script "alert" (local-file "alert.sh") "coreutils" "curl" "grep" "sed" "s6")
         %server-status %user)
   (list 'service-check "*/5 * * * *" "4m" '(user-processes)
         (program-file "service-check" #~(primitive-load #$(local-file "service-check.scm"))))
   ;; for finger + status page (smolnet.sh)
   (list 'status-snapshot "*/10 * * * *" "9m" '(user-processes)
         (script "status-snapshot" (local-file "status-snapshot.sh") "coreutils" "curl" "grep" "sed" "s6")
         %server-status)
   ;; players use name ∵ ip changes
   (list 'dns-update "*/5 * * * *" "4m" '(networking user-processes)
         (script "dns-update" (local-file "dns-update.sh") "coreutils" "curl" "grep")
         (shared "publicName") (shared "publicNameBackup"))
   (list 'backup "30 4 * * *" "8h" '(user-processes)
         (script "backup" (local-file "backup.sh")
                 "btrbk" "btrfs-progs" "coreutils" "grep" "tar" "zstd" "age")
         (local-file "btrbk.conf") (local-file "backup-recipient.txt"))
   (list 'build-binaries "0 5 * * *" "8h" '(networking user-processes guix-daemon)
         (script "build-binaries" (local-file "build.sh") "coreutils" "grep" "s6" "diffutils")
         (local-file "../channels.scm"))
   (list 'git-mirror "0 3 * * *" "2h" '(networking user-processes git)
         (script "git-mirror" (local-file "git-mirror.sh") "coreutils" "git" "s6")
         "/var/lib/git"
         "https://github.com/deanlemans/dotfiles.git"
         "https://github.com/deanlemans/deanlemans.github.io.git")
   ;; 1st of month: drops generations older than 1 month. nostr is built outside system, build.sh keeps its libraries
   (list 'guix-gc "0 12 1 * *" "8h" '(user-processes guix-daemon)
         (file-append (specification->package "guix") "/bin/guix") "gc" "--delete-generations=1m")
   ;; disk tests itself, 2nd sunday ≠ scrub week. failed = monit smart check (-l selftest)
   (list 'disk-self-test "0 6 8-14 * 0" "5m" '(user-processes)
         (file-append (specification->package "smartmontools") "/sbin/smartctl") "-t" "long" %smart-device)))

(define %server-job
  (script "server-job" (local-file "server-job.sh") "coreutils" "grep" "util-linux"))

(define %services-jobs
  (list (simple-service 'jobs shepherd-root-service-type
                        (map (match-lambda
                               ((name schedule limit requirement command ...)
                                (shepherd-timer (list name) schedule
                                                #~(#$%server-job #$(symbol->string name) #$limit #$@command)
                                                #:requirement requirement)))
                             %jobs))))

;; reconfigure leaves running services on old config ∴ server-apply restarts these. nftables + sops-secrets are one-shot
;; timers too: they keep their old script till restart. stops a running backup, next one is tomorrow
(define %services-restart-list
  (list (simple-service 'restart-list etc-service-type
                        `(("restart-services"
                           ,(plain-file "restart-services"
                                        (string-join
                                         (append '("sops-secrets" "monit" "nftables" "diod" "arti" "i2pd" "navidrome")
                                                 (map (compose symbol->string car) %jobs)
                                                 (filter-map (lambda (entry)
                                                               (and (cadddr entry)
                                                                    (symbol->string (car entry))))
                                                             %protocols))
                                         "\n" 'suffix)))))))

;; server-apply (no sudo) leaves request, root applies it within 1 minute (apply.sh)
;; timer runs /etc/server-apply ∴ new apply.sh works w/o restarting timer
(define %services-apply
  (list (simple-service 'server-apply-script etc-service-type
                        `(("server-apply" ,(script "server-apply" (local-file "apply.sh")
                                                   "git" "gnupg" "coreutils" "grep" "sed" "util-linux"))
                          ;; only commits signed w/ this key get applied (public, gpg --export)
                          ("server-apply-key.asc" ,(local-file "signing-key.asc"))))
        (simple-service 'server-apply shepherd-root-service-type
                        (list (shepherd-timer '(server-apply) "* * * * *"
                                              #~("/etc/server-apply")
                                              #:requirement '(networking user-processes))))))

;; where server can be reached, for server-status. onion only has ports in arti.toml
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
                 "  gnunet: gnunet-search deanlemans\n"
                 "code\n"
                 "  git clone git://" ygg "/dotfiles\n"))))

(define %services-addresses
  (list (simple-service 'server-addresses etc-service-type `(("server-addresses" ,%addresses)))))

;; always #t ∵ failed fastfetch must not block console login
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
          %services-dns
          %services-yggdrasil
          %services-home
          %services-secrets
          %services-monitoring
          %services-watchdog
          %services-jobs
          %services-console
          %services-minecraft
          %services-site
          %services-boot-report
          %services-apply
          %services-addresses
          %services-networks
          %services-restart-list))

((compose (nonguix-transformation-guix #:channel? #f) ; already in channels.scm
          (nonguix-transformation-linux))
 (operating-system
   (host-name %host-name)
   (timezone "Europe/Amsterdam")
   (locale "en_US.utf8")

   ;; purpur needs 1 fast core. damon_stat = memory stats nobody reads, 9% of a core. rest is hardening
   (kernel-arguments (cons* "cpufreq.default_governor=performance"
                            "damon_stat.enabled=N"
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

   ;; rootfs/gnu/store is nested ∴ no mount needed. no compression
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
                          (options "subvol=home")
                          (flags '(no-suid no-dev)))
                        (file-system
                          (mount-point "/srv/minecraft")
                          (device (file-system-label %disk-label))
                          (type "btrfs")
                          (options "subvol=world")
                          (flags '(no-suid no-dev)))
                        ;; on disk ≠ tmpfs ∵ guix builds in /tmp + minecraft = out of ram. noexec breaks guix builds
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

   ;; compiles nostr
   (groups (cons* (user-group (name "minecraft") (system? #t))
                  (user-group (name "build") (system? #t))
                  %base-groups))

   ;; bad plugin only gets servers, not my account
   (users (cons* (user-account
                   (name %user)
                   (group "users")
                   (shell (file-append fish "/bin/fish"))
                   ;; ⚠ wheel only till root has working password (`su -`), then remove it: break-in on my user should not reach root
                   ;; minecraft: read its files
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

   ;; mc runs itself as minecraft w/o password: fewer rights than i have
   (sudoers-file (plain-file "sudoers"
                             (string-append "root ALL=(ALL) ALL\n"
                                            "%wheel ALL=ALL\n"
                                            %user " ALL=(minecraft) NOPASSWD: ALL\n")))

   (packages (append %packages-enabled
                     %base-packages))

   (services (append %services-enabled
                     (modify-services %base-services
                       ;; `guix pull` there gets same commits as system. 1 core stays free for purpur while it builds
                       (guix-service-type config =>
                                          (guix-configuration
                                           (inherit config)
                                           (channels %channels)
                                           (extra-options '("--cores=3"))))
                       ;; waits for fastfetch + doesnt clear screen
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
                                                                 ("kernel.dmesg_restrict" . "1")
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
                                                                 ;; had many root holes, nothing here uses it (java has epoll)
                                                                 ("kernel.io_uring_disabled" . "2")
                                                                 ;; else any user loads old tty modules
                                                                 ("dev.tty.ldisc_autoload" . "0")
                                                                 ("fs.protected_fifos" . "2")
                                                                 ("fs.protected_regular" . "2")
                                                                 ;; better for players on bad connections (?)
                                                                 ("net.core.default_qdisc" . "fq")
                                                                 ("net.ipv4.tcp_congestion_control" . "bbr"))
                                                               %default-sysctl-settings)))))))))
