;; D1host (M93p), test box for the server
(use-modules (gnu)
             (nongnu packages linux)
             (nongnu system linux-initrd)
             (nonguix transformations))
(use-service-modules desktop dns guix linux mcron networking ssh sysctl)

;; packages by job. only the ones in %packages-enabled get installed

(define %packages-base
  (specifications->packages '("btrfs-progs" "git" "smartmontools")))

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
  %packages-base)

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

(define %services-dns
  (list (service unbound-service-type)))

(define %services-jobs
  (list (service mcron-service-type)))

(define %services-enabled
  (append %services-base
          %services-yggdrasil
          %services-home))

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
   ;; home, world. no compression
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
                        (file-system
                          (mount-point "/boot/efi")
                          (device (file-system-label "EFI"))
                          (type "vfat")))
                  %base-file-systems))

   (users (cons (user-account
                  (name "d1user")
                  (group "users")
                  (supplementary-groups '("wheel" "netdev")))
                %base-user-accounts))

   (packages (append %packages-enabled
                     %base-packages))

   (services (append %services-enabled
                     (modify-services %base-services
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
