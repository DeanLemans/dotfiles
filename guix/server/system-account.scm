;; group + user of 1 daemon, cant log in. home /var/lib/<name>, only that user can read it
;; w/ "/var/empty" as home it owns nothing
(use-modules (gnu))

(lambda* (name #:optional (home (string-append "/var/lib/" name)))
  (list (user-group (name name) (system? #t))
        (user-account (name name)
                      (group name)
                      (system? #t)
                      (home-directory home)
                      (shell (file-append (specification->package "shadow") "/sbin/nologin")))))
