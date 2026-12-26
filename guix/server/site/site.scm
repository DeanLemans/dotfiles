;; site on every protocol
;; server user needs to own /srv/site, as root: chown -R <user>:users /srv/site
(define-module (server site site)
  #:use-module (server helpers)
  #:use-module (server protocols)
  #:use-module (server site guppy)
  #:use-module (gnu)
  #:use-module (guix packages)
  #:use-module (srfi srfi-1)
  #:export (%services-site))
(use-service-modules shepherd)

(define %smolnet (script "smolnet" (local-file "smolnet.sh") "coreutils"))

;; w/ its own curve code socat only does P-256, w/o it openssl picks ∴ post-quantum
(define %socat
  (package
    (inherit (specification->package "socat"))
    (arguments
     (list #:tests? #f
           #:phases
           #~(modify-phases %standard-phases
               (add-after 'unpack 'let-openssl-pick-curve
                 (lambda _
                   (substitute* "xio-openssl.c"
                     (("^#if HAVE_TYPE_EC_KEY") "#if 0"))
                   ;; substitute* is silent when nothing matches
                   (invoke "grep" "-q" "^#if 0.*Openindiana" "xio-openssl.c"))))))))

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

(define (port-string name) (number->string (protocol-port name)))

;; w/o timeout dead connections stay forever + at 100 shepherd closes every new one
;; 10 min ∵ resource pack on slow internet
(define (smolnet name)
  (list (file-append (specification->package "coreutils") "/bin/timeout") "600"
        %smolnet (symbol->string name)))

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
               #:user "smolnet" #:group "smolnet"))
     (stop #~(make-inetd-destructor)))))

;; socat does tls, target = what it connects client to
(define (tls-service name target)
  (let ((port (protocol-port name)))
    (daemon (list name) (format #f "~a on tls ~a (socat)" name port)
            (list (file-append %socat "/bin/socat") "-T" "600"
                  (format #f "OPENSSL-LISTEN:~a,pf=ip6,reuseaddr,keepalive,fork,max-children=100,cert=/var/lib/smolnet-tls/cert.pem,key=/var/lib/smolnet-tls/key.pem,verify=0" port)
                  target)
            #:user "smolnet" #:group "smolnet"
            #:requirement '(networking user-processes smolnet-tls))))

(define (script-address name)
  #~(string-append "EXEC:" (string-join (list #$@(smolnet name)))))

;; relative paths (pid, temp files) are in -p
(define nginx.conf
  (mixed-text-file "nginx.conf" "daemon off;
user nginx nginx;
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
	# no nginx version in headers + error pages
	server_tokens off;
	# w/o host in redirects ∵ site has many addresses
	absolute_redirect off;
	server {
		listen [::]:" (port-string 'http) " ipv6only=off;
		root /srv/site/http;
		error_page 404 /404.html;
	}
}
"))

(define %services-site
  (list
   ;; own user each ∴ hole in 1 cant kill/read others
   (simple-service 'site-accounts account-service-type
                   (append-map (lambda (name) (system-account name "/var/empty"))
                               '("nginx" "geomyidae" "guppy" "smolnet")))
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
                   "-u" "geomyidae" "-g" "geomyidae")
             #:log "geomyidae")
     (daemon '(guppy) "guppy (udp), chroots into /srv/site/gemini + drops to user guppy."
             (list (file-append guppys "/bin/guppys"))
             #:directory "/srv/site/gemini")))
   (simple-service
    'smolnet shepherd-root-service-type
    (list (shepherd-service
           (provision '(smolnet-tls))
           (requirement '(user-processes))
           (one-shot? #t)
           (documentation "Self signed cert for the tls protocols, key readable by group smolnet.")
           (start #~(lambda _
                      #$(self-signed-cert "/var/lib/smolnet-tls")
                      ;; folder first + root owned ∵ chown follows symlinks, it wasnt always root owned
                      (chown "/var/lib/smolnet-tls" 0 0)
                      (chown "/var/lib/smolnet-tls/cert.pem" 0 0)
                      (chown "/var/lib/smolnet-tls/key.pem" 0 (passwd:gid (getpwnam "smolnet")))
                      (chmod "/var/lib/smolnet-tls/key.pem" #o640)
                      #t)))
          (inetd-service 'finger)
          (inetd-service 'status)
          (inetd-service 'nex)
          (inetd-service 'spartan)
          (inetd-service 'mercury)
          (inetd-service 'text)
          (inetd-service 'scorpion)
          (tls-service 'gemini (script-address 'gemini))
          (tls-service 'scroll (script-address 'scroll))
          (tls-service 'molerat (script-address 'molerat))
          (tls-service 'gophers (format #f "TCP:127.0.0.1:~a" (protocol-port 'gopher)))))))
