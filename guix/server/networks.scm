;; arti is not in guix: ~/.local/bin/install-arti builds it, until then that service fails
(use-modules (gnu))
(use-service-modules shepherd)

(define %nomadnet (load "reticulum.scm"))
(define %nncp (load "nncp.scm"))
(define %low-priority (load "low-priority.scm"))

(lambda (user)
  (define home (string-append "/home/" user))
  (define networks-env
    (list (string-append "HOME=" home) (string-append "USER=" user) (string-append "LOGNAME=" user)
          "PATH=/run/current-system/profile/bin"))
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
                             (respawn-delay 5)
                               (start #~(lambda _
                                          (unless (file-exists? "/var/lib/i2pd")
                                            (mkdir "/var/lib/i2pd"))
                                          (let ((pw (getpwnam "i2pd")))
                                            (chown "/var/lib/i2pd" (passwd:uid pw) (passwd:gid pw)))
                                          ((make-forkexec-constructor
                                            (list #$@%low-priority #$(file-append (specification->package "i2pd") "/bin/i2pd")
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
                             (respawn-delay 5)
                               (start #~(make-forkexec-constructor
                                         (list #$@%low-priority #$(file-append %nomadnet "/bin/nomadnet") "--daemon" "--console")
                                         #:user #$user #:group "users"
                                         #:directory #$home
                                         #:environment-variables '#$networks-env
                                         #:log-file "/var/log/nomadnet.log"))
                               (stop #~(make-kill-destructor)))
                              (shepherd-service
                               (provision '(arti))
                               (requirement '(networking user-processes user-homes))
                               (documentation "arti onion services, config ~/.config/arti/arti.toml.")
                             (respawn-delay 5)
                               (start #~(make-forkexec-constructor
                                         (list #$@%low-priority #$(string-append home "/.local/bin/arti") "proxy"
                                               "-c" #$(string-append home "/.config/arti/arti.toml"))
                                         #:user #$user #:group "users"
                                         #:directory #$home
                                         #:environment-variables '#$networks-env
                                         #:log-file "/var/log/arti.log"))
                               (stop #~(make-kill-destructor)))
                              ;; gnunet-arm -s starts its services in the background and exits
                              (shepherd-service
                               (provision '(gnunet))
                               (requirement '(networking user-processes user-homes))
                               (one-shot? #t)
                               (documentation "gnunet node, config ~/.config/gnunet.conf.")
                               (start #~(make-forkexec-constructor
                                         (list #$@%low-priority #$(file-append (specification->package "gnunet") "/bin/gnunet-arm") "-s")
                                         #:user #$user #:group "users"
                                         #:directory #$home
                                         #:environment-variables '#$networks-env
                                         #:log-file "/var/log/gnunet.log")))
                              ;; needs ~/.config/nncp.hjson = keys, made by hand ∴ not started at boot:
                              ;; nncp-cfgnew > ~/.config/nncp.hjson, add the neighbours, sudo herd start nncp
                              (shepherd-service
                               (provision '(nncp))
                               (requirement '(networking user-processes user-homes))
                               (auto-start? #f)
                               (documentation "nncp-daemon (port in protocols.scm).")
                               (start #~(make-forkexec-constructor
                                         (list #$@%low-priority #$(file-append %nncp "/bin/nncp-daemon")
                                               "-cfg" #$(string-append home "/.config/nncp.hjson"))
                                         #:user #$user #:group "users"
                                         #:directory #$home
                                         #:environment-variables '#$networks-env
                                         #:log-file "/var/log/nncp.log"))
                               (stop #~(make-kill-destructor)))))
        ;; `server` profile, only outgoing connections (4001 is closed) ∴ works as a client behind the modem
        (simple-service 'ipfs shepherd-root-service-type
                        (list (shepherd-service
                               (provision '(ipfs))
                               (requirement '(networking user-processes user-homes))
                               ;; off for now. on: sudo herd start ipfs, the monit check + site-update step are in git history
                               (auto-start? #f)
                               (documentation "ipfs (kubo).")
                               (start #~(make-forkexec-constructor
                                         (list #$@%low-priority "/bin/sh" "-c"
                                               #$(let ((ipfs (file-append (specification->package "kubo") "/bin/ipfs")))
                                                   #~(string-append "[ -d \"$HOME/.ipfs\" ] || " #$ipfs " init --profile server; exec "
                                                                    #$ipfs " daemon --enable-gc")))
                                         #:user #$user #:group "users"
                                         #:directory #$home
                                         #:environment-variables '#$networks-env
                                         #:log-file "/var/log/ipfs.log"))
                               (stop #~(make-kill-destructor)))))))
