;; minecraft + the 9p server for its files
(use-modules (gnu))
(use-service-modules shepherd)

;; diod: no auth + unencrypted ∴ nftables only lets the main pc in, over yggdrasil
;; no stop on minecraft: java gets sigterm at shutdown = clean save, `mc stop` before reboots is nicer
;; mc + zellij come from chezmoi + guix home ∴ a broken chezmoi makes this fail
(lambda (user)
  (define home (string-append "/home/" user))
  (list (simple-service 'diod shepherd-root-service-type
                        (list (shepherd-service
                               (provision '(diod))
                               (requirement '(networking user-processes))
                               (documentation "9p file server (diod).")
                               (start #~(make-forkexec-constructor
                                         (list #$(file-append (specification->package "diod") "/sbin/diod")
                                               "--foreground" "--no-auth" "--no-hostname-lookup"
                                               "--allsquash" "--squashuser" #$user
                                               "--listen" "[::]:564"
                                               "--export" "/srv/minecraft"
                                               "--export" #$(string-append home "/purpur-server")
                                               "--export" #$(string-append home "/velocity"))
                                         #:log-file "/var/log/diod.log"))
                               (stop #~(make-kill-destructor)))))
        (simple-service 'minecraft shepherd-root-service-type
                        (list (shepherd-service
                               (provision '(minecraft))
                               (requirement (list 'networking 'user-processes 'user-homes
                                                       (string->symbol (string-append "guix-home-" user))))
                               (one-shot? #t)
                               (documentation "Start purpur + velocity (mc start) at boot.")
                               (start #~(make-forkexec-constructor
                                         (list "/bin/sh" "-c"
                                               "mkdir -p \"$ZELLIJ_SOCKET_DIR\" && exec \"$HOME/.local/bin/mc\" start")
                                         #:user #$user #:group "users"
                                         #:directory #$home
                                         #:log-file "/var/log/minecraft.log"
                                         #:environment-variables
                                         (list #$(string-append "HOME=" home) #$(string-append "USER=" user) #$(string-append "LOGNAME=" user)
                                               #$(string-append "PATH=" home "/.guix-home/profile/bin:/run/current-system/profile/bin")
                                               "PURPUR_RAM=4608M" "MC_WORLD_DIR=/srv/minecraft"
                                               #$(string-append "ZELLIJ_SOCKET_DIR=" home "/.cache/zellij-run")))))))))
