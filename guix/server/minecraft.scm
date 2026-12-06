;; minecraft as its own user (config.scm: no sudo, no login) + the 9p server for its files
(use-modules (gnu))
(use-service-modules shepherd)

;; sourced by mc + mc-watch. test box has 7.7G ∴ 4.5G, not the default 6G.
;; worlds in the btrfs world subvolume (snapshots). openssl: guix has no system libcrypto,
;; geysers bedrock library wants one (velocity/start.sh)
(define %environment
  (mixed-text-file "minecraft-env"
                   "export HOME=/home/minecraft USER=minecraft LOGNAME=minecraft SHELL=/bin/sh\n"
                   "export PATH=/run/current-system/profile/bin\n"
                   "export PURPUR_RAM=4608M MC_WORLD_DIR=/srv/minecraft\n"
                   "export ZELLIJ_SOCKET_DIR=/home/minecraft/.cache/zellij-run\n"
                   "export MC_OPENSSL_LIB=" (specification->package "openssl") "/lib\n"))

(define (as-minecraft log script . arguments)
  #~(make-forkexec-constructor
     (list "/bin/sh" #$script #$@arguments)
     #:user "minecraft" #:group "minecraft"
     #:directory "/home/minecraft"
     #:log-file #$(string-append "/var/log/" log ".log")
     #:environment-variables (list "PATH=/run/current-system/profile/bin")))

;; diod: no auth + unencrypted ∴ nftables only lets the main pc in, over yggdrasil
;; no stop on minecraft: java gets sigterm at shutdown = clean save, `mc stop` before reboots is nicer
(list (simple-service 'minecraft-scripts etc-service-type
                      `(("minecraft"
                         ,(file-union "minecraft"
                                      `(("env" ,%environment)
                                        ("mc" ,(local-file "../../home/dot_local/bin/executable_mc" "mc"))
                                        ("mc-watch" ,(local-file "mc-watch.sh")))))))
      (simple-service 'diod shepherd-root-service-type
                      (list (shepherd-service
                             (provision '(diod))
                             (requirement '(networking user-processes user-homes))
                             (documentation "9p file server (diod).")
                             (start #~(make-forkexec-constructor
                                       (list #$(file-append (specification->package "diod") "/sbin/diod")
                                             "--foreground" "--no-auth" "--no-hostname-lookup"
                                             "--allsquash" "--squashuser" "minecraft"
                                             "--listen" "[::]:564"
                                             "--export" "/srv/minecraft"
                                             "--export" "/home/minecraft/purpur-server"
                                             "--export" "/home/minecraft/velocity")
                                       #:log-file "/var/log/diod.log"))
                             (stop #~(make-kill-destructor)))))
      (simple-service 'minecraft shepherd-root-service-type
                      (list (shepherd-service
                             (provision '(minecraft))
                             (requirement '(networking user-processes user-homes))
                             (one-shot? #t)
                             (documentation "Start purpur + velocity (mc start) at boot.")
                             (start (as-minecraft "minecraft" "/etc/minecraft/mc" "start")))
                            (shepherd-service
                             (provision '(mc-watch))
                             (requirement '(user-processes user-homes))
                             (respawn-delay 5)
                             (documentation "Answers !status + !backup in minecraft chat.")
                             (start (as-minecraft "mc-watch" "/etc/minecraft/mc-watch"))
                             (stop #~(make-kill-destructor))))))
