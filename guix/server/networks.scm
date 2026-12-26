;; every network daemon besides yggdrasil: user + (protocol-port name) > services
;; nostr fails till build.sh has compiled it. nomadnet + gnunet run as me, rest has own user
(use-modules (gnu)
             (gnu packages base)
             (gnu packages gcc)
             (guix packages)
             (srfi srfi-1))
(use-service-modules shepherd)

(define daemon (load "daemon.scm"))
(define system-account (load "system-account.scm"))
(define %binaries (load "binaries.scm"))
(define %arti (load "arti.scm"))
(define %nomadnet (load "reticulum.scm"))
(define %nncp (load "nncp.scm"))
(define %store-path (load "store-path.scm"))

(define lokinet (assq-ref %binaries 'lokinet))
(define navidrome (assq-ref %binaries 'navidrome))
(define tildefriends (assq-ref %binaries 'tildefriends))

(define (own-directory name)
  #~(let ((user (getpwnam #$name))
          (directory #$(string-append "/var/lib/" name)))
      (unless (file-exists? directory)
        (mkdir directory #o700))
      (chown directory (passwd:uid user) (passwd:gid user))))

;; no exit ∴ no strangers traffic. .loki address comes from snapp.key
(define %lokinet.ini
  (mixed-text-file "lokinet.ini"
                   "[router]\ndata-dir=/var/lib/lokinet\n"
                   "[network]\nifname=lokitun0\nkeyfile=/var/lib/lokinet/snapp.key\n"
                   "[bootstrap]\nadd-node=" lokinet "/share/lokinet/bootstrap.signed\n"))

;; binary wants /lib64, guix has none ∴ run by its loader
(define %lokinet-command
  (list (file-append glibc "/lib/ld-linux-x86-64.so.2")
        "--library-path"
        #~(string-append #$gcc:lib "/lib:" #$glibc "/lib")
        (file-append lokinet "/bin/lokinet")
        %lokinet.ini))

(lambda (user protocol-port)
  (define home (string-append "/home/" user))
  (define (user-environment . packages)
    (list (string-append "HOME=" home) (string-append "USER=" user) (string-append "LOGNAME=" user)
          (apply (assq-ref %store-path 'environment) "bash-minimal" "coreutils" packages)))

  ;; runs as me, config in ~
  (define* (user-daemon name documentation command #:key (packages '()) (auto-start? #t))
    (daemon (list name) documentation command
            #:user user #:group "users" #:directory home
            #:environment (apply user-environment packages)
            #:requirement '(networking user-processes user-homes)
            #:auto-start? auto-start?))

  ;; nftables only lets yggdrasil in
  (define nostr.toml
    (mixed-text-file "nostr.toml"
                     "[info]\nname = \"dean\"\n"
                     "[network]\naddress = \"[::]\"\nport = " (number->string (protocol-port 'nostr)) "\n"))

  (list
   (simple-service 'network-accounts account-service-type
                   (append-map system-account '("i2pd" "tildefriends" "nostr" "arti" "nncp" "ipfs" "git" "navidrome")))
   ;; arti.toml needs fixed path
   (simple-service 'arti-config etc-service-type `(("arti.toml" ,(local-file "arti.toml"))))
   ;; mine ∴ rsync works w/o root. navidrome + 9p only read it
   (simple-service 'music-directory activation-service-type
                   #~(begin
                       (use-modules (gnu build activation))
                       (mkdir-p/perms "/srv/music" (getpwnam #$user) #o755)))
   (simple-service
    'networks shepherd-root-service-type
    (list
     (daemon '(i2pd) "i2pd, see i2pd.conf + i2pd-tunnels.conf."
             (list (file-append (specification->package "i2pd") "/bin/i2pd")
                   "--datadir" "/var/lib/i2pd"
                   "--conf" (local-file "i2pd.conf")
                   "--tunconf" (local-file "i2pd-tunnels.conf")
                   ;; guix package has no certificates, source does
                   "--certsdir" (file-append (package-source (specification->package "i2pd"))
                                             "/contrib/certificates")
                   "--pidfile" "/var/lib/i2pd/i2pd.pid")
             #:user "i2pd" #:directory "/var/lib/i2pd" #:prepare (own-directory "i2pd"))
     (user-daemon 'nomadnet "nomadnet daemon, config in ~/.reticulum + ~/.nomadnetwork."
                  (list (file-append %nomadnet "/bin/nomadnet") "--daemon" "--console")
                  #:packages (list %nomadnet))
     ;; ⚠ keys = onion address. copied once from my home, -P keeps symlinks as links
     (daemon '(arti) "arti onion services, see arti.toml."
             (list (file-append %arti "/bin/arti") "proxy" "-c" "/etc/arti.toml")
             #:user "arti" #:directory "/var/lib/arti"
             #:environment '("HOME=/var/lib/arti")
             #:prepare #~(let ((old #$(string-append home "/.local/share/arti"))
                               (new "/var/lib/arti/state"))
                           #$(own-directory "arti")
                           ;; rename last ∴ half copy never counts as keys
                           (when (and (file-exists? old) (not (file-exists? new)))
                             (let ((copy (string-append new ".new")))
                               (unless (and (zero? (system* #$(file-append coreutils "/bin/rm") "-rf" copy))
                                            (zero? (system* #$(file-append coreutils "/bin/cp") "-R" "-P" "-p" old copy))
                                            (zero? (system* #$(file-append coreutils "/bin/chown") "-R" "-h" "arti:arti" copy)))
                                 (error "couldnt copy arti keys from" old))
                               (rename-file copy new)))))
     ;; packing a big repo eats ram ∴ max 4 at once
     (daemon '(git) "git daemon, read only copies of git-mirror.sh."
             (list (file-append (specification->package "git") "/bin/git") "daemon"
                   "--export-all" "--base-path=/var/lib/git"
                   (string-append "--port=" (number->string (protocol-port 'git)))
                   "--max-connections=4" "--init-timeout=10" "--timeout=600")
             #:user "git" #:directory "/var/lib/git"
             #:environment '("HOME=/var/lib/git")
             #:prepare (own-directory "git"))
     ;; ⚠ first visitor makes the admin account. no ffmpeg ∴ always sends original file, phone has to play flac
     (daemon '(navidrome) "navidrome, plays /srv/music, see navidrome.toml."
             (list (file-append navidrome "/bin/navidrome")
                   "--configfile" (local-file "navidrome.toml"))
             #:user "navidrome" #:directory "/var/lib/navidrome"
             ;; 60 MB idle, first scan 250
             #:environment '("HOME=/var/lib/navidrome" "GOMEMLIMIT=100MiB")
             #:prepare (own-directory "navidrome"))
     ;; starts its services in background + exits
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
     ;; nncp.hjson = keys, made by hand ∴ not started at boot. as root:
     ;; nncp-cfgnew > /var/lib/nncp/nncp.hjson, add neighbours, chown nncp:nncp it, herd start nncp
     (daemon '(nncp) "nncp-daemon (port in protocols.scm)."
             (list (file-append %nncp "/bin/nncp-daemon") "-cfg" "/var/lib/nncp/nncp.hjson")
             #:user "nncp" #:directory "/var/lib/nncp"
             #:environment '("HOME=/var/lib/nncp")
             #:prepare (own-directory "nncp")
             #:auto-start? #f)
     ;; off (ram). only outgoing (4001 is closed) ∴ client behind modem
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
     ;; needs root for tun device. by hand: herd start lokinet
     (daemon '(lokinet) "lokinet, the site on a .loki address." %lokinet-command
             #:auto-start? #f
             #:prepare #~(unless (file-exists? "/var/lib/lokinet")
                           (mkdir "/var/lib/lokinet" #o700)))
     ;; off (ram). ⚠ first account made on web page = admin: ssh -L 12345:127.0.0.1:12345, http://127.0.0.1:12345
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
     ;; off (ram)
     (daemon '(nostr) "nostr relay (nostr-rs-relay)."
             (list "/var/lib/nostr-bin/nostr-rs-relay" "--config" nostr.toml "--db" "/var/lib/nostr")
             #:user "nostr" #:directory "/var/lib/nostr" #:prepare (own-directory "nostr")
             #:auto-start? #f)))))
