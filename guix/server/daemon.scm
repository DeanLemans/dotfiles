;; the shepherd service every long running daemon here is: lower priority than purpur, restarted
;; when it dies, logs in /var/log (guix rotates those). last expression = the procedure
(use-modules (gnu))
(use-service-modules shepherd)

(define %low-priority (load "low-priority.scm"))

(define* (daemon names documentation command
                 #:key user (group user) directory environment (prepare #~#t)
                 (requirement '(networking user-processes))
                 (auto-start? #t) (log (symbol->string (car names))))
  (shepherd-service
   (provision names)
   (documentation documentation)
   (requirement requirement)
   (auto-start? auto-start?)
   (respawn-delay 5)
   ;; prepare = gexp run as root before each start
   (start #~(lambda _
              #$prepare
              ((make-forkexec-constructor
                (list #$@%low-priority #$@command)
                #:user #$user
                #:group #$group
                #:directory #$(or directory "/")
                #:environment-variables #$(if environment
                                              #~(list #$@environment)
                                              #~(default-environment-variables))
                #:log-file #$(string-append "/var/log/" log ".log")))))
   (stop #~(make-kill-destructor))))

daemon
