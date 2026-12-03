;; first install of D1host (M93p), minimal: boots, network, ssh, user
(use-modules (gnu)
             (nongnu packages linux)
             (nongnu system linux-initrd)
             (nonguix transformations))
(use-service-modules networking ssh)

((compose (nonguix-transformation-guix)
          (nonguix-transformation-linux))
 (operating-system
   (host-name "D1host")
   (timezone "Europe/Amsterdam")
   (locale "en_US.utf8")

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

   (packages (append (specifications->packages '("btrfs-progs" "git"))
                     %base-packages))

   (services (append (list (service dhcpcd-service-type)
                           (service openssh-service-type
                                    (openssh-configuration
                                     (password-authentication? #t)
                                     (permit-root-login #f))))
                     %base-services))))
