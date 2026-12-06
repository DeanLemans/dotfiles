;; D1host (M93p), test box for the server
(use-modules (gnu)
             (nongnu packages linux)
             (nongnu system linux-initrd)
             (nonguix transformations)
             (gnu packages shells)
             (guix packages)
             (sops services sops))
(use-service-modules desktop dns guix linux mcron networking shepherd ssh sysctl)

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
                  (ruleset (local-file "nftables.conf"))))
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

;; monit checks disk, services, ports + dns every 30s (guix/server/monitrc).
;; `monit summary` shows it, fish prints it on login when smth is not ok.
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
                                          (copy-file #$(local-file "monitrc") "/var/lib/monit/monitrc")
                                          (chmod "/var/lib/monit/monitrc" #o700)
                                          ((make-forkexec-constructor
                                            (list #$(file-append (specification->package "monit") "/bin/monit")
                                                  "-I" "-c" "/var/lib/monit/monitrc")
                                            #:log-file "/var/log/monit-daemon.log"))))
                               (stop #~(make-kill-destructor)))))))

;; daily 04:30: snapshots + age encrypted full streams in /var/backups, see backup.sh
(define %services-backup
  (list (simple-service 'backup shepherd-root-service-type
                        (list (shepherd-timer '(backup) "30 4 * * *"
                                              #~("/bin/sh" #$(local-file "backup.sh")
                                                 #$(local-file "btrbk.conf")
                                                 #$(local-file "backup-recipient.txt"))
                                              #:requirement '(user-processes))))))

;; the other networks. i2pd + arti publish the site (quark on 80) as an eepsite / onion,
;; nomadnet daemon = reticulum node, gnunet node. nothing needs an open port, all connect outward.
;; arti is not in guix: ~/.local/bin/install-arti (chezmoi) builds it, until then that service just fails
(define %nomadnet (load "reticulum.scm"))

(define %networks-env
  (list "HOME=/home/d1user" "USER=d1user" "LOGNAME=d1user"
        "PATH=/run/current-system/profile/bin"))

(define %services-networks
  (list (simple-service 'i2pd-account account-service-type
                        (list (user-group (name "i2pd") (system? #t))
                              (user-account (name "i2pd")
                                            (group "i2pd")
                                            (system? #t)
                                            (comment "i2pd")
                                            (home-directory "/var/lib/i2pd")
                                            (shell (file-append (specification->package "shadow")
                                                                "/sbin/nologin")))))
        (simple-service 'networks shepherd-root-service-type
                        (list (shepherd-service
                               (provision '(i2pd))
                               (requirement '(networking user-processes))
                               (documentation "i2pd, see i2pd.conf + i2pd-tunnels.conf.")
                               (start #~(lambda _
                                          (unless (file-exists? "/var/lib/i2pd")
                                            (mkdir "/var/lib/i2pd"))
                                          (let ((pw (getpwnam "i2pd")))
                                            (chown "/var/lib/i2pd" (passwd:uid pw) (passwd:gid pw)))
                                          ((make-forkexec-constructor
                                            (list #$(file-append (specification->package "i2pd") "/bin/i2pd")
                                                  "--datadir" "/var/lib/i2pd"
                                                  "--conf" #$(local-file "i2pd.conf")
                                                  "--tunconf" #$(local-file "i2pd-tunnels.conf")
                                                  ;; the guix package has no certificates, the source does
                                                  "--certsdir" #$(file-append (package-source (specification->package "i2pd"))
                                                                              "/contrib/certificates")
                                                  "--pidfile" "/var/lib/i2pd/i2pd.pid")
                                            #:user "i2pd" #:group "i2pd"
                                            #:directory "/var/lib/i2pd"
                                            #:log-file "/var/log/i2pd.log"))))
                               (stop #~(make-kill-destructor)))
                              (shepherd-service
                               (provision '(nomadnet))
                               (requirement '(networking user-processes user-homes))
                               (documentation "nomadnet daemon, config in ~/.reticulum + ~/.nomadnetwork.")
                               (start #~(make-forkexec-constructor
                                         (list #$(file-append %nomadnet "/bin/nomadnet") "--daemon" "--console")
                                         #:user "d1user" #:group "users"
                                         #:directory "/home/d1user"
                                         #:environment-variables '#$%networks-env
                                         #:log-file "/var/log/nomadnet.log"))
                               (stop #~(make-kill-destructor)))
                              (shepherd-service
                               (provision '(arti))
                               (requirement '(networking user-processes user-homes))
                               (documentation "arti onion services, config ~/.config/arti/arti.toml.")
                               (start #~(make-forkexec-constructor
                                         (list "/home/d1user/.local/bin/arti" "proxy"
                                               "-c" "/home/d1user/.config/arti/arti.toml")
                                         #:user "d1user" #:group "users"
                                         #:directory "/home/d1user"
                                         #:environment-variables '#$%networks-env
                                         #:log-file "/var/log/arti.log"))
                               (stop #~(make-kill-destructor)))
                              ;; gnunet-arm -s starts its services in the background and exits
                              (shepherd-service
                               (provision '(gnunet))
                               (requirement '(networking user-processes user-homes))
                               (one-shot? #t)
                               (documentation "gnunet node as d1user, config ~/.config/gnunet.conf.")
                               (start #~(make-forkexec-constructor
                                         (list #$(file-append (specification->package "gnunet") "/bin/gnunet-arm") "-s")
                                         #:user "d1user" #:group "users"
                                         #:directory "/home/d1user"
                                         #:environment-variables '#$%networks-env
                                         #:log-file "/var/log/gnunet.log")))))))

;; more small internet protocols, all serve the gemtext tree (/srv/site/gemini), yggdrasil only (nftables).
;; plain tcp (shepherd does the sockets, the script runs as nobody per connection): mercury 1958, text 1961,
;; scorpion 1517. tls (socat in front of a script, own self signed cert): scroll 5699, molerat 2693,
;; gophers 7070 (tls in front of geomyidae). udp: guppy 6775 (guppy.scm). nncp-daemon 5400 (own keys,
;; see the nncp service). not done: titan (gmid has no
;; upload side), terse (no spec found), fsp (not in guix)
(define %guppys (load "guppy.scm"))
(define %nncp (load "nncp.scm"))
(define %smolnet-lib (local-file "smolnet-lib.sh"))

(define (inetd-service name port command)
  (shepherd-service
   (provision (list name))
   (requirement '(networking user-processes))
   (documentation (format #f "~a on tcp ~a" name port))
   (start #~(make-inetd-constructor
             (list #$@command)
             (list (endpoint (make-socket-address AF_INET INADDR_ANY #$port))
                   (endpoint (make-socket-address AF_INET6 IN6ADDR_ANY #$port)))
             #:user "nobody" #:group "nogroup"))
   (stop #~(make-inetd-destructor))))

;; target = a socat address (a gexp): what the tls connection is handed to
(define (tls-service name port target)
  (shepherd-service
   (provision (list name))
   (requirement '(networking user-processes smolnet-tls))
   (documentation (format #f "~a on tls ~a (socat)" name port))
   (start #~(make-forkexec-constructor
             (list #$(file-append (specification->package "socat") "/bin/socat")
                   #$(format #f "OPENSSL-LISTEN:~a,pf=ip6,reuseaddr,fork,cert=/var/lib/smolnet-tls/cert.pem,key=/var/lib/smolnet-tls/key.pem,verify=0" port)
                   #$target)
             #:user "nobody" #:group "nogroup"
             #:log-file #$(format #f "/var/log/~a.log" name)))
   (stop #~(make-kill-destructor))))

(define (script-address script) ; script = (local-file "x.sh")
  #~(string-append "EXEC:/bin/sh " #$script " " #$%smolnet-lib))

(define %services-smolnet
  (list (simple-service 'smolnet shepherd-root-service-type
                        (list (shepherd-service
                               (provision '(smolnet-tls))
                               (requirement '(user-processes))
                               (one-shot? #t)
                               (documentation "Self signed cert for the tls protocols, owned by nobody.")
                               (start #~(lambda _
                                          (unless (file-exists? "/var/lib/smolnet-tls/cert.pem")
                                            (unless (file-exists? "/var/lib/smolnet-tls")
                                              (mkdir "/var/lib/smolnet-tls"))
                                            (system* #$(file-append (specification->package "openssl") "/bin/openssl")
                                                     "req" "-x509" "-newkey" "rsa:2048" "-nodes" "-days" "3650"
                                                     "-subj" "/CN=localhost"
                                                     "-keyout" "/var/lib/smolnet-tls/key.pem"
                                                     "-out" "/var/lib/smolnet-tls/cert.pem"))
                                          (let ((pw (getpwnam "nobody")))
                                            (for-each (lambda (file) (chown file (passwd:uid pw) (passwd:gid pw)))
                                                      '("/var/lib/smolnet-tls"
                                                        "/var/lib/smolnet-tls/cert.pem"
                                                        "/var/lib/smolnet-tls/key.pem")))
                                          #t)))
                              (inetd-service 'mercury 1958
                                             (list "/run/current-system/profile/bin/cat" (local-file "mercury.txt")))
                              (inetd-service 'text 1961
                                             (list "/bin/sh" (local-file "text.sh") %smolnet-lib))
                              (inetd-service 'scorpion 1517
                                             (list "/bin/sh" (local-file "scorpion.sh") %smolnet-lib))
                              (tls-service 'scroll 5699 (script-address (local-file "scroll.sh")))
                              (tls-service 'molerat 2693 (script-address (local-file "molerat.sh")))
                              (tls-service 'gophers 7070 #~"TCP:127.0.0.1:70")
                              ;; needs ~/.config/nncp.hjson = keys, made by hand ∴ not started at boot:
                              ;; nncp-cfgnew > ~/.config/nncp.hjson, add the neighbours, sudo herd start nncp
                              (shepherd-service
                               (provision '(nncp))
                               (requirement '(networking user-processes user-homes))
                               (auto-start? #f)
                               (documentation "nncp-daemon (tcp 5400) as d1user.")
                               (start #~(make-forkexec-constructor
                                         (list #$(file-append %nncp "/bin/nncp-daemon")
                                               "-cfg" "/home/d1user/.config/nncp.hjson")
                                         #:user "d1user" #:group "users"
                                         #:directory "/home/d1user"
                                         #:environment-variables '#$%networks-env
                                         #:log-file "/var/log/nncp.log"))
                               (stop #~(make-kill-destructor)))
                              (shepherd-service
                               (provision '(guppy))
                               (requirement '(networking user-processes))
                               (documentation "guppy (udp 6775), chroots into /srv/site/gemini + drops to nobody.")
                               (start #~(make-forkexec-constructor
                                         (list #$(file-append %guppys "/bin/guppys"))
                                         #:directory "/srv/site/gemini"
                                         #:log-file "/var/log/guppy.log"))
                               (stop #~(make-kill-destructor)))))))

;; kubo (ipfs). the node keeps its keys + blocks in ~/.ipfs, the site is added by site-update.
;; `server` profile = no local discovery. only outgoing connections (4001 is not open),
;; so it works as a client behind the modem
(define %services-ipfs
  (list (simple-service 'ipfs shepherd-root-service-type
                        (list (shepherd-service
                               (provision '(ipfs))
                               (requirement '(networking user-processes user-homes))
                               (documentation "ipfs (kubo) as d1user.")
                               (start #~(make-forkexec-constructor
                                         (list "/bin/sh" "-c"
                                               #$(let ((ipfs (file-append (specification->package "kubo") "/bin/ipfs")))
                                                   #~(string-append "[ -d \"$HOME/.ipfs\" ] || " #$ipfs " init --profile server; exec "
                                                                    #$ipfs " daemon --enable-gc")))
                                         #:user "d1user" #:group "users"
                                         #:directory "/home/d1user"
                                         #:environment-variables '#$%networks-env
                                         #:log-file "/var/log/ipfs.log"))
                               (stop #~(make-kill-destructor)))))))

;; public ipv4 -> dynv6 zone, so players use the name when the ip changes
(define %services-dns-update
  (list (simple-service 'dns-update shepherd-root-service-type
                        (list (shepherd-timer '(dns-update) "*/5 * * * *"
                                              #~("/bin/sh" #$(local-file "dns-update.sh"))
                                              #:requirement '(networking user-processes))))))

;; fastfetch on the screen (tty1) once at boot, before the login prompt.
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

;; 9p file server. no auth + unencrypted ∴ nftables only lets the main pc in over
;; yggdrasil (encrypted). everyone gets squashed to d1user.
;; mc stuff on the minipc, music + photos once there are disks
(define %services-files
  (list (simple-service 'diod shepherd-root-service-type
                        (list (shepherd-service
                               (provision '(diod))
                               (requirement '(networking user-processes))
                               (documentation "9p file server (diod).")
                               (start #~(make-forkexec-constructor
                                         (list #$(file-append (specification->package "diod") "/sbin/diod")
                                               "--foreground" "--no-auth" "--no-hostname-lookup"
                                               "--allsquash" "--squashuser" "d1user"
                                               "--listen" "[::]:564"
                                               "--export" "/srv/minecraft"
                                               "--export" "/home/d1user/purpur-server"
                                               "--export" "/home/d1user/velocity")
                                         #:log-file "/var/log/diod.log"))
                               (stop #~(make-kill-destructor)))))))

;; mc start as d1user at boot (zellij sessions, same as by hand). waits until both
;; servers are up. no stop here: at shutdown java gets sigterm = clean save, `mc stop` before reboots is nicer
;; mc + zellij come from chezmoi + guix home, so after a broken chezmoi this just fails + monit shows velocity down
(define %services-minecraft
  (list (simple-service 'minecraft shepherd-root-service-type
                        (list (shepherd-service
                               (provision '(minecraft))
                               (requirement '(networking user-processes user-homes guix-home-d1user))
                               (one-shot? #t)
                               (documentation "Start purpur + velocity (mc start) at boot.")
                               (start #~(make-forkexec-constructor
                                         (list "/bin/sh" "-c"
                                               "mkdir -p \"$ZELLIJ_SOCKET_DIR\" && exec \"$HOME/.local/bin/mc\" start")
                                         #:user "d1user" #:group "users"
                                         #:directory "/home/d1user"
                                         #:log-file "/var/log/minecraft.log"
                                         #:environment-variables
                                         (list "HOME=/home/d1user" "USER=d1user" "LOGNAME=d1user"
                                               "PATH=/home/d1user/.guix-home/profile/bin:/run/current-system/profile/bin"
                                               "PURPUR_RAM=3G" "MC_WORLD_DIR=/srv/minecraft"
                                               "ZELLIJ_SOCKET_DIR=/home/d1user/.cache/zellij-run"))))))))

;; the site on yggdrasil only for now (nftables): http quark 80, gemini gmid 1965,
;; gopher geomyidae 70, finger inetd 79, nex 1900 + spartan 300 (own scripts, serve the gemtext).
;; content: site-update (chezmoi, site/build.sh) writes /srv/site/<protocol>, d1user needs to own /srv/site:
;; sudo chown -R d1user:users /srv/site
(define %services-site
  (list (simple-service 'site-dirs activation-service-type
                        #~(begin
                            (use-modules (guix build utils))
                            (for-each mkdir-p '("/srv/site/http" "/srv/site/gemini"
                                                "/srv/site/gopher" "/srv/site/finger"))))
        (simple-service 'site-servers shepherd-root-service-type
                        (list (shepherd-service
                               (provision '(quark))
                               (requirement '(networking user-processes))
                               (documentation "http (quark), no tls.")
                               (start #~(make-forkexec-constructor
                                         (list #$(file-append (specification->package "quark") "/bin/quark")
                                               "-p" "80" "-h" "::" "-u" "nobody" "-g" "nogroup"
                                               "-d" "/srv/site/http")
                                         #:log-file "/var/log/quark.log"))
                               (stop #~(make-kill-destructor)))
                              (shepherd-service
                               (provision '(geomyidae))
                               (requirement '(networking user-processes))
                               (documentation "gopher (geomyidae).")
                               (start #~(make-forkexec-constructor
                                         (list #$(file-append (specification->package "geomyidae") "/bin/geomyidae")
                                               "-d" "-e" "-b" "/srv/site/gopher" "-p" "70" "-o" "70"
                                               "-u" "nobody" "-g" "nogroup")
                                         #:log-file "/var/log/geomyidae.log"))
                               (stop #~(make-kill-destructor)))
                              ;; nex 1900 + spartan 300: sh scripts per connection, shepherd does the sockets
                              (shepherd-service
                               (provision '(nex))
                               (requirement '(networking user-processes))
                               (documentation "nex, see nex.sh.")
                               (start #~(make-inetd-constructor
                                         (list "/bin/sh" #$(local-file "nex.sh"))
                                         (list (endpoint (make-socket-address AF_INET INADDR_ANY 1900))
                                               (endpoint (make-socket-address AF_INET6 IN6ADDR_ANY 1900)))
                                         #:user "nobody" #:group "nogroup"))
                               (stop #~(make-inetd-destructor)))
                              (shepherd-service
                               (provision '(spartan))
                               (requirement '(networking user-processes))
                               (documentation "spartan, see spartan.sh.")
                               (start #~(make-inetd-constructor
                                         (list "/bin/sh" #$(local-file "spartan.sh"))
                                         (list (endpoint (make-socket-address AF_INET INADDR_ANY 300))
                                               (endpoint (make-socket-address AF_INET6 IN6ADDR_ANY 300)))
                                         #:user "nobody" #:group "nogroup"))
                               (stop #~(make-inetd-destructor)))
                              ;; gemini needs tls: self signed cert, made once
                              (shepherd-service
                               (provision '(gmid))
                               (requirement '(networking user-processes))
                               (documentation "gemini (gmid), self signed cert in /var/lib/gmid.")
                               (start #~(lambda _
                                          (unless (file-exists? "/var/lib/gmid/cert.pem")
                                            (unless (file-exists? "/var/lib/gmid")
                                              (mkdir "/var/lib/gmid"))
                                            (system* #$(file-append (specification->package "openssl") "/bin/openssl")
                                                     "req" "-x509" "-newkey" "rsa:2048" "-nodes" "-days" "3650"
                                                     "-subj" "/CN=localhost"
                                                     "-keyout" "/var/lib/gmid/key.pem"
                                                     "-out" "/var/lib/gmid/cert.pem"))
                                          ((make-forkexec-constructor
                                            (list #$(file-append (specification->package "gmid") "/bin/gmid")
                                                  "-f" "-c" #$(plain-file "gmid.conf"
                                                                          "# chroot defaults to the home of user = /nonexistent for nobody. paths are relative to it, cert + key not
user \"nobody\"
chroot \"/srv/site/gemini\"
server \"*\" {
	listen on * port 1965
	root \"/\"
	cert \"/var/lib/gmid/cert.pem\"
	key \"/var/lib/gmid/key.pem\"
	auto index on
}
"))
                                            #:log-file "/var/log/gmid.log"))))
                               (stop #~(make-kill-destructor)))))
        ;; finger: every request gets the plan file, nothing parsed from the client.
        ;; tcp6 only listens on ipv6, so ipv4 (monit, lan) needs its own entry
        (service inetd-service-type
                 (inetd-configuration
                  (entries (map (lambda (protocol)
                                  (inetd-entry
                                   (name "finger")
                                   (socket-type 'stream)
                                   (protocol protocol)
                                   (wait? #f)
                                   (user "nobody")
                                   (program "/run/current-system/profile/bin/cat")
                                   (arguments '("cat" "/srv/site/finger/plan"))))
                                '("tcp" "tcp6")))))))

;; monit summary on tty1 once everything had time to start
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
          %services-files
          %services-minecraft
          %services-site
          %services-boot-report
          %services-backup
          %services-networks
          %services-smolnet
          %services-ipfs))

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
