;; site on every protocol: (protocol-port name) + yggdrasil address > services
;; server user needs to own /srv/site, as root: chown -R <user>:users /srv/site
(use-modules (gnu)
             (guix packages))
(use-service-modules networking shepherd)

(define daemon (load "daemon.scm"))
(define %low-priority (load "low-priority.scm"))
(define %guppys (load "guppy.scm"))
(define %smolnet ((assq-ref (load "store-path.scm") 'script) "smolnet" (local-file "smolnet.sh") "coreutils"))

;; made once
(define (self-signed-cert directory)
  (let ((key (string-append directory "/key.pem"))
        (cert (string-append directory "/cert.pem")))
    #~(unless (file-exists? #$cert)
        (unless (file-exists? #$directory)
          (mkdir #$directory))
        (unless (zero? (system* #$(file-append (specification->package "openssl") "/bin/openssl")
                                "req" "-x509" "-newkey" "rsa:2048" "-nodes" "-days" "3650"
                                "-subj" "/CN=localhost"
                                "-keyout" #$key
                                "-out" #$cert))
          (error "openssl couldnt make" #$cert)))))

(lambda (protocol-port address)
  (define (port-string name) (number->string (protocol-port name)))

  (define (smolnet name)
    (list %smolnet (symbol->string name)))

  ;; started /connection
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

  ;; socat does tls, target = what it connects client to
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

  ;; relative paths (pid, temp files) are in -p
  (define nginx.conf
    (mixed-text-file "nginx.conf" "daemon off;
user nobody nogroup;
pid nginx.pid;
events {}
http {
	include " (file-append (specification->package "nginx") "/share/nginx/conf/mime.types") ";
	# not in mime.types
	types {
		video/ogg ogv;
		audio/flac flac;
	}
	default_type application/octet-stream;
	charset utf-8;
	access_log /dev/stdout;
	sendfile on;
	# file.gz from site/build.sh
	gzip_static on;
	gzip_vary on;
	# w/o host in redirects ∵ site has many addresses
	absolute_redirect off;
	server {
		listen [::]:" (port-string 'http) " ipv6only=off;
		root /srv/site/http;
		error_page 404 /404.html;
	}
}
"))

  (list
   (simple-service 'site-dirs activation-service-type
                   #~(begin
                       (use-modules (guix build utils))
                       (for-each mkdir-p '("/srv/site/http" "/srv/site/gemini" "/srv/site/gopher" "/var/lib/nginx"))))
   (simple-service
    'site-servers shepherd-root-service-type
    (list
     (daemon '(http nginx) "http (nginx), no tls."
             (list (file-append (specification->package "nginx") "/sbin/nginx")
                   "-e" "stderr" "-p" "/var/lib/nginx" "-c" nginx.conf)
             #:log "nginx")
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
