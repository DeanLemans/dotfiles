;; every network daemon besides yggdrasil. none of arti, nostr are in guix: apply.sh compiles
;; them, till then those fail. nomadnet + gnunet run as me (configs in ~, site-update publishes on
;; gnunet), the rest has its own user. a procedure: user + (protocol-port name) > the services
(use-modules (gnu)
             (gnu packages base)
             (gnu packages gcc)
             (guix packages)
             (srfi srfi-1))
(use-service-modules shepherd)

(define daemon (load "daemon.scm"))
(define %binaries (load "binaries.scm"))
(define %nomadnet (load "reticulum.scm"))
(define %nncp (load "nncp.scm"))
(define %store-path (load "store-path.scm"))

(define lokinet (assq-ref %binaries 'lokinet))
(define tildefriends (assq-ref %binaries 'tildefriends))

;; daemons w/ their own user, home /var/lib/<name> (only that user can read it)
(define (system-account name)
  (list (user-group (name name) (system? #t))
        (user-account (name name)
                      (group name)
                      (system? #t)
                      (home-directory (string-append "/var/lib/" name))
                      (shell (file-append (specification->package "shadow") "/sbin/nologin")))))

(define (own-directory name)
  #~(let ((user (getpwnam #$name))
          (directory #$(string-append "/var/lib/" name)))
      (unless (file-exists? directory)
        (mkdir directory #o700))
      (chown directory (passwd:uid user) (passwd:gid user))))

;; site on lokinet: web + gopher (nftables lets those in on lokitun0). no exit = no strangers traffic.
;; the .loki address comes from snapp.key
(define %lokinet.ini
  (mixed-text-file "lokinet.ini"
                   "[router]\ndata-dir=/var/lib/lokinet\n"
                   "[network]\nifname=lokitun0\nkeyfile=/var/lib/lokinet/snapp.key\n"
                   "[bootstrap]\nadd-node=" lokinet "/share/lokinet/bootstrap.signed\n"))

;; the guix loader runs lokinet: the binary wants /lib64, which guix doesnt have
(define %lokinet-command
  (list (file-append glibc "/lib/ld-linux-x86-64.so.2")
        "--library-path"
        #~(string-append #$(gexp-input gcc "lib") "/lib:" #$glibc "/lib")
        (file-append lokinet "/bin/lokinet")
        %lokinet.ini))

(lambda (user protocol-port)
  (define home (string-append "/home/" user))
  ;; PATH = sh, coreutils + the daemons own package
  (define (user-environment . packages)
    (list (string-append "HOME=" home) (string-append "USER=" user) (string-append "LOGNAME=" user)
          (apply (assq-ref %store-path 'environment) "bash-minimal" "coreutils" packages)))

  ;; runs as me, w/ my config in ~
  (define* (user-daemon name documentation command #:key (packages '()) (auto-start? #t))
    (daemon (list name) documentation command
            #:user user #:group "users" #:directory home
            #:environment (apply user-environment packages)
            #:requirement '(networking user-processes user-homes)
            #:auto-start? auto-start?))

  ;; address = every one, nftables only lets yggdrasil in
  (define nostr.toml
    (mixed-text-file "nostr.toml"
                     "[info]\nname = \"dean\"\n"
                     "[network]\naddress = \"[::]\"\nport = " (number->string (protocol-port 'nostr)) "\n"))

  (list
   (simple-service 'network-accounts account-service-type
                   (append-map system-account '("i2pd" "tildefriends" "nostr" "arti" "nncp" "ipfs")))
   ;; fixed path: the address command (arti.toml) needs it
   (simple-service 'arti-config etc-service-type `(("arti.toml" ,(local-file "arti.toml"))))
   (simple-service
    'networks shepherd-root-service-type
    (list
     (daemon '(i2pd) "i2pd, see i2pd.conf + i2pd-tunnels.conf."
             (list (file-append (specification->package "i2pd") "/bin/i2pd")
                   "--datadir" "/var/lib/i2pd"
                   "--conf" (local-file "i2pd.conf")
                   "--tunconf" (local-file "i2pd-tunnels.conf")
                   ;; the guix package has no certificates, the source does
                   "--certsdir" (file-append (package-source (specification->package "i2pd"))
                                             "/contrib/certificates")
                   "--pidfile" "/var/lib/i2pd/i2pd.pid")
             #:user "i2pd" #:directory "/var/lib/i2pd" #:prepare (own-directory "i2pd"))
     (user-daemon 'nomadnet "nomadnet daemon, config in ~/.reticulum + ~/.nomadnetwork."
                  (list (file-append %nomadnet "/bin/nomadnet") "--daemon" "--console")
                  #:packages (list %nomadnet))
     ;; the binary is put there by apply.sh. the keys were in my home before arti had its own user:
     ;; copied once, else a new onion address. symlinks stay links (-P), not what they point at
     (daemon '(arti) "arti onion services, see arti.toml."
             (list "/var/lib/arti-bin/arti" "proxy" "-c" "/etc/arti.toml")
             #:user "arti" #:directory "/var/lib/arti"
             #:environment '("HOME=/var/lib/arti")
             #:prepare #~(let ((old #$(string-append home "/.local/share/arti"))
                               (new "/var/lib/arti/state"))
                           #$(own-directory "arti")
                           (when (and (file-exists? old) (not (file-exists? new)))
                             (system* #$(file-append coreutils "/bin/cp") "-R" "-P" "-p" old new)
                             (system* #$(file-append coreutils "/bin/chown") "-R" "-h" "arti:arti" new))))
     ;; gnunet-arm -s starts its services in the background and exits
     (shepherd-service
      (provision '(gnunet))
      (requirement '(networking user-processes user-homes))
      (one-shot? #t)
      (documentation "gnunet node, config ~/.config/gnunet.conf.")
      (start #~(make-forkexec-constructor
                (list #$(file-append (specification->package "gnunet") "/bin/gnunet-arm") "-s")
                #:user #$user #:group "users"
                #:directory #$home
                #:environment-variables (list #$@(user-environment "gnunet"))
                #:log-file "/var/log/gnunet.log")))
     ;; needs /var/lib/nncp/nncp.hjson = keys, made by hand ∴ not started at boot, as root:
     ;; nncp-cfgnew > /var/lib/nncp/nncp.hjson, add the neighbours, chown nncp:nncp it, herd start nncp
     (daemon '(nncp) "nncp-daemon (port in protocols.scm)."
             (list (file-append %nncp "/bin/nncp-daemon") "-cfg" "/var/lib/nncp/nncp.hjson")
             #:user "nncp" #:directory "/var/lib/nncp"
             #:environment '("HOME=/var/lib/nncp")
             #:prepare (own-directory "nncp")
             #:auto-start? #f)
     ;; off for now (ram). `server` profile, only outgoing (4001 is closed) ∴ a client behind the modem
     (daemon '(ipfs) "ipfs (kubo)."
             (list (assq-ref %store-path 'sh) "-c"
                   (let ((ipfs (file-append (specification->package "kubo") "/bin/ipfs")))
                     #~(string-append "[ -f \"$IPFS_PATH/config\" ] || " #$ipfs " init --profile server; exec "
                                      #$ipfs " daemon --enable-gc")))
             #:user "ipfs" #:directory "/var/lib/ipfs"
             #:environment (list "HOME=/var/lib/ipfs" "IPFS_PATH=/var/lib/ipfs"
                                 ((assq-ref %store-path 'environment) "bash-minimal" "coreutils"))
             #:prepare (own-directory "ipfs")
             #:auto-start? #f)
     ;; needs root for its tun device. started by hand, as root: herd start lokinet
     (daemon '(lokinet) "lokinet, the site on a .loki address." %lokinet-command
             #:auto-start? #f
             #:prepare #~(unless (file-exists? "/var/lib/lokinet")
                           (mkdir "/var/lib/lokinet" #o700)))
     ;; off for now (ram). web page only on 127.0.0.1 (the first account made there is the admin):
     ;; ssh -L 12345:127.0.0.1:12345, then http://127.0.0.1:12345
     (daemon '(ssb) "secure scuttlebutt (tilde friends)."
             (list (file-append tildefriends "/bin/tildefriends") "run"
                   "-d" "/var/lib/tildefriends/db.sqlite"
                   "-a" (string-append "ssb_port=" (number->string (protocol-port 'ssb))
                                       ",http_port=12345,http_local_only=true"
                                       ",broadcast=false,discovery=false"))
             #:user "tildefriends" #:directory "/var/lib/tildefriends"
             #:environment '("HOME=/var/lib/tildefriends")
             #:prepare (own-directory "tildefriends")
             #:auto-start? #f)
     ;; off for now (ram). the binary is put there by apply.sh
     (daemon '(nostr) "nostr relay (nostr-rs-relay)."
             (list "/var/lib/nostr-bin/nostr-rs-relay" "--config" nostr.toml "--db" "/var/lib/nostr")
             #:user "nostr" #:directory "/var/lib/nostr" #:prepare (own-directory "nostr")
             #:auto-start? #f)))))
