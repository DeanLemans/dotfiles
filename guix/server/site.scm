;; the site on every protocol, ports from protocols.scm. a procedure: (protocol-port name) > the services
;; site-update writes /srv/site/<protocol>, the server user needs to own it: sudo chown -R <user>:users /srv/site
(use-modules (gnu)
             (guix packages))
(use-service-modules networking shepherd)

(define %guppys (load "guppy.scm"))
(define %low-priority (load "low-priority.scm"))
(define %smolnet-lib (local-file "smolnet-lib.sh"))

(lambda (protocol-port)
  (define (port-string name) (number->string (protocol-port name)))

  (define (inetd-service name command)
    (let ((port (protocol-port name)))
      (shepherd-service
       (provision (list name))
       (requirement '(networking user-processes))
       (documentation (format #f "~a on tcp ~a" name port))
       (start #~(make-inetd-constructor
                 (list #$@%low-priority #$@command)
                 (list (endpoint (make-socket-address AF_INET INADDR_ANY #$port))
                       (endpoint (make-socket-address AF_INET6 IN6ADDR_ANY #$port)))
                 #:user "nobody" #:group "nogroup"))
       (stop #~(make-inetd-destructor)))))

  (define (tls-service name target)
    (let ((port (protocol-port name)))
      (shepherd-service
       (provision (list name))
       (requirement '(networking user-processes smolnet-tls))
       (documentation (format #f "~a on tls ~a (socat)" name port))
       (respawn-delay 5)
       (start #~(make-forkexec-constructor
                 (list #$@%low-priority #$(file-append (specification->package "socat") "/bin/socat")
                       #$(format #f "OPENSSL-LISTEN:~a,pf=ip6,reuseaddr,fork,cert=/var/lib/smolnet-tls/cert.pem,key=/var/lib/smolnet-tls/key.pem,verify=0" port)
                       #$target)
                 #:user "nobody" #:group "nogroup"
                 #:log-file #$(format #f "/var/log/~a.log" name)))
       (stop #~(make-kill-destructor)))))

  (define (script-address script)
    #~(string-append "EXEC:/bin/sh " #$script " " #$%smolnet-lib))

  (list
   (simple-service 'site-dirs activation-service-type
                   #~(begin
                       (use-modules (guix build utils))
                       (for-each mkdir-p '("/srv/site/http" "/srv/site/gemini"
                                           "/srv/site/gopher" "/srv/site/finger"))))
   (simple-service
    'site-servers shepherd-root-service-type
    (list (shepherd-service
           (provision '(http quark))
           (requirement '(networking user-processes))
           (documentation "http (quark), no tls.")
           (respawn-delay 5)
           (start #~(make-forkexec-constructor
                     (list #$@%low-priority #$(file-append (specification->package "quark") "/bin/quark")
                           "-p" #$(port-string 'http) "-h" "::" "-u" "nobody" "-g" "nogroup"
                           "-d" "/srv/site/http")
                     #:log-file "/var/log/quark.log"))
           (stop #~(make-kill-destructor)))
          (shepherd-service
           (provision '(gopher geomyidae))
           (requirement '(networking user-processes))
           (documentation "gopher (geomyidae).")
           (respawn-delay 5)
           (start #~(make-forkexec-constructor
                     (list #$@%low-priority #$(file-append (specification->package "geomyidae") "/bin/geomyidae")
                           "-d" "-e" "-b" "/srv/site/gopher"
                           "-p" #$(port-string 'gopher) "-o" #$(port-string 'gopher)
                           "-u" "nobody" "-g" "nogroup")
                     #:log-file "/var/log/geomyidae.log"))
           (stop #~(make-kill-destructor)))
          (shepherd-service
           (provision '(gemini gmid))
           (requirement '(networking user-processes))
           (documentation "gemini (gmid), self signed cert in /var/lib/gmid.")
           (respawn-delay 5)
           (start #~(lambda _
                      (unless (file-exists? "/var/lib/gmid/cert.pem")
                        (unless (file-exists? "/var/lib/gmid")
                          (mkdir "/var/lib/gmid"))
                        (system* #$(file-append (specification->package "openssl") "/bin/openssl")
                                 "req" "-x509" "-newkey" "rsa:2048" "-nodes" "-days" "3650"
                                 "-subj" "/CN=localhost"
                                 "-keyout" "/var/lib/gmid/key.pem"
                                 "-out" "/var/lib/gmid/cert.pem"))
                      ((make-forkexec-constructor
                        (list #$@%low-priority #$(file-append (specification->package "gmid") "/bin/gmid")
                              "-f" "-c" #$(plain-file "gmid.conf"
                                                      (format #f "# chroot defaults to the home of user = /nonexistent for nobody. paths are relative to it, cert + key not
user \"nobody\"
chroot \"/srv/site/gemini\"
server \"*\" {
	listen on * port ~a
	root \"/\"
	cert \"/var/lib/gmid/cert.pem\"
	key \"/var/lib/gmid/key.pem\"
	auto index on
}
" (protocol-port 'gemini))))
                        #:log-file "/var/log/gmid.log"))))
           (stop #~(make-kill-destructor)))))
   (simple-service
    'smolnet shepherd-root-service-type
    (list (shepherd-service
           (provision '(smolnet-tls))
           (requirement '(user-processes))
           (one-shot? #t)
           (documentation "Self signed cert for the tls protocols, owned by nobody.")
           (start #~(lambda _
                      (unless (file-exists? "/var/lib/smolnet-tls/cert.pem")
                        (unless (file-exists? "/var/lib/smolnet-tls")
                          (mkdir "/var/lib/smolnet-tls"))
                        (system* #$(file-append (specification->package "openssl") "/bin/openssl")
                                 "req" "-x509" "-newkey" "rsa:2048" "-nodes" "-days" "3650"
                                 "-subj" "/CN=localhost"
                                 "-keyout" "/var/lib/smolnet-tls/key.pem"
                                 "-out" "/var/lib/smolnet-tls/cert.pem"))
                      (let ((pw (getpwnam "nobody")))
                        (for-each (lambda (file) (chown file (passwd:uid pw) (passwd:gid pw)))
                                  '("/var/lib/smolnet-tls"
                                    "/var/lib/smolnet-tls/cert.pem"
                                    "/var/lib/smolnet-tls/key.pem")))
                      #t)))
          (inetd-service 'finger (list "/run/current-system/profile/bin/cat" "/srv/site/finger/plan"))
          (inetd-service 'nex (list "/bin/sh" (local-file "nex.sh") %smolnet-lib))
          (inetd-service 'spartan (list "/bin/sh" (local-file "spartan.sh") %smolnet-lib))
          (inetd-service 'mercury (list "/run/current-system/profile/bin/cat" (local-file "mercury.txt")))
          (inetd-service 'text (list "/bin/sh" (local-file "text.sh") %smolnet-lib))
          (inetd-service 'scorpion (list "/bin/sh" (local-file "scorpion.sh") %smolnet-lib))
          (tls-service 'scroll (script-address (local-file "scroll.sh")))
          (tls-service 'molerat (script-address (local-file "molerat.sh")))
          (tls-service 'gophers (format #f "TCP:127.0.0.1:~a" (protocol-port 'gopher)))
          (shepherd-service
           (provision '(guppy))
           (requirement '(networking user-processes))
           (documentation "guppy (udp), chroots into /srv/site/gemini + drops to nobody.")
           (respawn-delay 5)
           (start #~(make-forkexec-constructor
                     (list #$@%low-priority #$(file-append %guppys "/bin/guppys"))
                     #:directory "/srv/site/gemini"
                     #:log-file "/var/log/guppy.log"))
           (stop #~(make-kill-destructor)))))))
