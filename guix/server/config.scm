;; first install of D1host (M93p), minimal: boots, network, ssh, user
(use-modules (gnu)
             (nongnu packages linux)
             (nongnu system linux-initrd)
             (nonguix transformations))
(use-service-modules linux networking ssh sysctl)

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

   (packages (append (specifications->packages '("btrfs-progs" "git" "smartmontools"))
                     %base-packages))

   (services (append (list (service dhcpcd-service-type)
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
                                     (priority 100))))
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
