;; minecraft + the 9p server for its files
(use-modules (gnu))
(use-service-modules shepherd)

;; diod: no auth + unencrypted ∴ nftables only lets the main pc in, over yggdrasil
;; no stop on minecraft: java gets sigterm at shutdown = clean save, `mc stop` before reboots is nicer
;; mc + zellij come from chezmoi + guix home ∴ a broken chezmoi makes this fail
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
                             (stop #~(make-kill-destructor)))))
      (simple-service 'minecraft shepherd-root-service-type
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
                                             "ZELLIJ_SOCKET_DIR=/home/d1user/.cache/zellij-run")))))))
