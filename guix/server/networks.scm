;; every network daemon besides yggdrasil. none of arti, nostr are in guix: server-apply compiles
;; them, till then those fail. a procedure: user + (protocol-port name) > the services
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

;; daemons w/ their own user, home /var/lib/<name>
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
        (mkdir directory))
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
                   (append-map system-account '("i2pd" "tildefriends" "nostr")))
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
     (user-daemon 'arti "arti onion services, config ~/.config/arti/arti.toml."
                  (list (string-append home "/.local/bin/arti") "proxy"
                        "-c" (string-append home "/.config/arti/arti.toml")))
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
     ;; needs ~/.config/nncp.hjson = keys, made by hand ∴ not started at boot:
     ;; nncp-cfgnew > ~/.config/nncp.hjson, add the neighbours, sudo herd start nncp
     (user-daemon 'nncp "nncp-daemon (port in protocols.scm)."
                  (list (file-append %nncp "/bin/nncp-daemon") "-cfg" (string-append home "/.config/nncp.hjson"))
                  #:packages (list %nncp)
                  #:auto-start? #f)
     ;; off for now (ram). `server` profile, only outgoing (4001 is closed) ∴ a client behind the modem
     (user-daemon 'ipfs "ipfs (kubo)."
                  (list (assq-ref %store-path 'sh) "-c"
                        (let ((ipfs (file-append (specification->package "kubo") "/bin/ipfs")))
                          #~(string-append "[ -d \"$HOME/.ipfs\" ] || " #$ipfs " init --profile server; exec "
                                           #$ipfs " daemon --enable-gc")))
                  #:auto-start? #f)
     ;; needs root for its tun device. started by hand: sudo herd start lokinet
     (daemon '(lokinet) "lokinet, the site on a .loki address." %lokinet-command
             #:auto-start? #f
             #:prepare #~(unless (file-exists? "/var/lib/lokinet")
                           (mkdir "/var/lib/lokinet" #o700)))
     ;; web page only on 127.0.0.1 (the first account made there is the admin):
     ;; ssh -L 12345:127.0.0.1:12345, then http://127.0.0.1:12345
     (daemon '(ssb) "secure scuttlebutt (tilde friends)."
             (list (file-append tildefriends "/bin/tildefriends") "run"
                   "-d" "/var/lib/tildefriends/db.sqlite"
                   "-a" (string-append "ssb_port=" (number->string (protocol-port 'ssb))
                                       ",http_port=12345,http_local_only=true"
                                       ",broadcast=false,discovery=false"))
             #:user "tildefriends" #:directory "/var/lib/tildefriends"
             #:environment '("HOME=/var/lib/tildefriends")
             #:prepare (own-directory "tildefriends"))
     ;; the binary is put there by server-apply
     (daemon '(nostr) "nostr relay (nostr-rs-relay)."
             (list "/var/lib/nostr-bin/nostr-rs-relay" "--config" nostr.toml "--db" "/var/lib/nostr")
             #:user "nostr" #:directory "/var/lib/nostr" #:prepare (own-directory "nostr"))))))
