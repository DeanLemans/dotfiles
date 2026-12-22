;; the site on every protocol, ports from protocols.scm. a procedure:
;; (protocol-port name) + the yggdrasil address > the services
;; site-update writes /srv/site/<protocol>, the server user needs to own it, as root: chown -R <user>:users /srv/site
(use-modules (gnu)
             (guix packages))
(use-service-modules networking shepherd)

(define daemon (load "daemon.scm"))
(define %low-priority (load "low-priority.scm"))
(define %guppys (load "guppy.scm"))
(define %quark (load "quark.scm"))
(define %smolnet ((assq-ref (load "store-path.scm") 'script) "smolnet" (local-file "smolnet.sh") "coreutils"))

;; key.pem + cert.pem in directory, made once
(define (self-signed-cert directory)
  (let ((key (string-append directory "/key.pem"))
        (cert (string-append directory "/cert.pem")))
    #~(unless (file-exists? #$cert)
        (unless (file-exists? #$directory)
          (mkdir #$directory))
        (system* #$(file-append (specification->package "openssl") "/bin/openssl")
                 "req" "-x509" "-newkey" "rsa:2048" "-nodes" "-days" "3650"
                 "-subj" "/CN=localhost"
                 "-keyout" #$key
                 "-out" #$cert))))

(lambda (protocol-port address)
  (define (port-string name) (number->string (protocol-port name)))

  (define (smolnet name)
    (list %smolnet (symbol->string name)))

  ;; started per connection by shepherd
  (define (inetd-service name)
    (let ((port (protocol-port name)))
      (shepherd-service
       (provision (list name))
       (requirement '(networking user-processes))
       (documentation (format #f "~a on tcp ~a" name port))
       (start #~(make-inetd-constructor
                 (list #$@%low-priority #$@(smolnet name))
                 (list (endpoint (make-socket-address AF_INET INADDR_ANY #$port))
                       (endpoint (make-socket-address AF_INET6 IN6ADDR_ANY #$port)))
                 #:service-name-stem #$(symbol->string name)
                 #:user "nobody" #:group "nogroup"))
       (stop #~(make-inetd-destructor)))))

  ;; socat does the tls, target = what it connects each client to
  (define (tls-service name target)
    (let ((port (protocol-port name)))
      (daemon (list name) (format #f "~a on tls ~a (socat)" name port)
              (list (file-append (specification->package "socat") "/bin/socat")
                    (format #f "OPENSSL-LISTEN:~a,pf=ip6,reuseaddr,fork,cert=/var/lib/smolnet-tls/cert.pem,key=/var/lib/smolnet-tls/key.pem,verify=0" port)
                    target)
              #:user "nobody" #:group "nogroup"
              #:requirement '(networking user-processes smolnet-tls))))

  (define (script-address name)
    #~(string-append "EXEC:" #$%smolnet " " #$(symbol->string name)))

  (define gmid.conf
    (plain-file "gmid.conf"
                (format #f "# chroot defaults to the home of user = /nonexistent for nobody. paths are relative to it, cert + key not
user \"nobody\"
chroot \"/srv/site/gemini\"
server \"*\" {
	# not * : w/o a host name (visitors use the bare address) gmid compares the request w/ the listen
	# address. 127.0.0.1 = monit + tor
	listen on \"127.0.0.1\" port ~a
	listen on \"~a\" port ~a
	root \"/\"
	cert \"/var/lib/gmid/cert.pem\"
	key \"/var/lib/gmid/key.pem\"
	auto index on
}
" (protocol-port 'gemini) address (protocol-port 'gemini))))

  (list
   (simple-service 'site-dirs activation-service-type
                   #~(begin
                       (use-modules (guix build utils))
                       (for-each mkdir-p '("/srv/site/http" "/srv/site/gemini" "/srv/site/gopher"))))
   (simple-service
    'site-servers shepherd-root-service-type
    (list
     (daemon '(http quark) "http (quark), no tls."
             (list (file-append %quark "/bin/quark")
                   "-p" (port-string 'http) "-h" "::" "-u" "nobody" "-g" "nogroup"
                   "-d" "/srv/site/http")
             #:log "quark")
     (daemon '(gopher geomyidae) "gopher (geomyidae)."
             (list (file-append (specification->package "geomyidae") "/bin/geomyidae")
                   "-d" "-e" "-b" "/srv/site/gopher"
                   "-p" (port-string 'gopher) "-o" (port-string 'gopher)
                   "-u" "nobody" "-g" "nogroup")
             #:log "geomyidae")
     (daemon '(gemini gmid) "gemini (gmid), self signed cert in /var/lib/gmid."
             (list (file-append (specification->package "gmid") "/bin/gmid") "-f" "-c" gmid.conf)
             #:requirement '(networking user-processes yggdrasil)
             #:prepare (self-signed-cert "/var/lib/gmid")
             #:log "gmid")
     (daemon '(guppy) "guppy (udp), chroots into /srv/site/gemini + drops to nobody."
             (list (file-append %guppys "/bin/guppys"))
             #:directory "/srv/site/gemini")))
   (simple-service
    'smolnet shepherd-root-service-type
    (list (shepherd-service
           (provision '(smolnet-tls))
           (requirement '(user-processes))
           (one-shot? #t)
           (documentation "Self signed cert for the tls protocols, owned by nobody.")
           (start #~(lambda _
                      #$(self-signed-cert "/var/lib/smolnet-tls")
                      (let ((pw (getpwnam "nobody")))
                        (for-each (lambda (file) (chown file (passwd:uid pw) (passwd:gid pw)))
                                  '("/var/lib/smolnet-tls"
                                    "/var/lib/smolnet-tls/cert.pem"
                                    "/var/lib/smolnet-tls/key.pem")))
                      #t)))
          (inetd-service 'finger)
          (inetd-service 'status)
          (inetd-service 'nex)
          (inetd-service 'spartan)
          (inetd-service 'mercury)
          (inetd-service 'text)
          (inetd-service 'scorpion)
          (tls-service 'scroll (script-address 'scroll))
          (tls-service 'molerat (script-address 'molerat))
          (tls-service 'gophers (format #f "TCP:127.0.0.1:~a" (protocol-port 'gopher)))))))
