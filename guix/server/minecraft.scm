;; minecraft as its own user w/ its own shepherd, + the 9p server for its files.
;; a procedure: (shared name) > the services
(use-modules (gnu)
             (guix base16)
             (guix download)
             (guix packages)
             (guix utils)
             (ice-9 match)
             (ice-9 rdelim)
             (srfi srfi-1))
(use-service-modules shepherd)

(define %store-path (load "store-path.scm"))
(define %sh (assq-ref %store-path 'sh))

;; "sha512 path url" > (path download)
(define %downloads
  (call-with-input-file (string-append (current-source-directory) "/minecraft-files.txt")
    (lambda (port)
      (let loop ((entries '()))
        (let ((line (read-line port)))
          (cond ((eof-object? line) (reverse entries))
                ((or (string-null? line) (string-prefix? "#" line)) (loop entries))
                (else
                 (match (string-tokenize line)
                   ((sha512-hex path url)
                    (loop (cons (list path
                                      (origin
                                        (method url-fetch)
                                        (uri url)
                                        (file-name (basename path))
                                        (hash (content-hash (base16-string->bytevector sha512-hex) sha512))))
                                entries)))
                   (_ (error "bad line in minecraft-files.txt:" line))))))))))

;; also keeps the downloads from guix gc
(define %download-lines
  (apply mixed-text-file "minecraft-downloads"
         (append-map (match-lambda ((path download) (list download " " path "\n")))
                     %downloads)))

;; vane + totem-shield + matcha as one pack: vane sends its pack w/ replace ∴ the client keeps only one.
;; only pack.mcmeta + pack.png are in more than one, matcha's win. smolnet.sh serves it on the status port
(define %resource-pack
  (let ((download (lambda (path) (second (assoc path %downloads)))))
    (computed-file
     "minecraft-resourcepack"
     (with-imported-modules '((guix build utils))
       #~(begin
           (use-modules (guix build utils) (ice-9 popen) (ice-9 rdelim))
           (let ((unzip #$(file-append (specification->package "unzip") "/bin/unzip")))
             (mkdir "pack")
             (invoke unzip "-q" #$(download "resourcepack/vane.zip") "-d" "pack")
             (invoke unzip "-q" "-o" #$(download "resourcepack/totem-shield.zip") "-d" "pack")
             (invoke unzip "-q" "-o" #$(download "resourcepack/matcha.zip") "-d" "pack")
             (mkdir #$output)
             (with-directory-excursion "pack"
               (invoke #$(file-append (specification->package "zip") "/bin/zip")
                       "-q" "-X" "-r" (string-append #$output "/resourcepack.zip") "."))
             (let* ((pipe (open-pipe* OPEN_READ #$(file-append (specification->package "coreutils") "/bin/sha1sum")
                                      (string-append #$output "/resourcepack.zip")))
                    (sum (car (string-split (read-line pipe) #\space))))
               (close-pipe pipe)
               (call-with-output-file (string-append #$output "/sha1")
                 (lambda (port) (display sum port))))))))))

;; ports filled in. secrets stay placeholders: the store is world readable.
;; substitutions: (placeholder . string or gexp), a gexp runs in the build
(define (configs-with-ports substitutions)
  (computed-file
   "minecraft-configs"
   (with-imported-modules '((guix build utils))
     #~(begin
         (use-modules (guix build utils) (ice-9 textual-ports) (ice-9 string-fun) (srfi srfi-1))
         (copy-recursively #$(local-file "minecraft" "minecraft" #:recursive? #t) #$output)
         (for-each (lambda (file)
                     (let* ((text (call-with-input-file file get-string-all #:encoding "UTF-8"))
                            (filled (fold (lambda (pair text)
                                            (string-replace-substring text (car pair) (cdr pair)))
                                          text
                                          (list #$@(map (match-lambda ((placeholder . value)
                                                                       #~(cons #$placeholder #$value)))
                                                        substitutions)))))
                       (unless (string=? text filled)
                         (make-file-writable file)
                         (call-with-output-file file
                           (lambda (port) (put-string port filled))
                           #:encoding "UTF-8"))))
                   (find-files #$output))))))

;; for the minecraft shepherd + all it starts, mc sources it too. test box has 7.7G ∴ 4.5G.
;; MC_DATA_DIR = everything a backup needs (servers, plugin data, world), one subvolume ∴ one snapshot.
;; the home only has the shepherd socket + shepherd logs
(define %shepherd (specification->package "shepherd"))
(define %socket "/home/minecraft/.local/run/shepherd/socket")
(define %environment-variables
  (list "HOME=/home/minecraft" "USER=minecraft" "LOGNAME=minecraft"
        #~(string-append "SHELL=" #$%sh)
        "PURPUR_RAM=4096M" "MC_DATA_DIR=/srv/minecraft"
        "PURPUR_DIR=/srv/minecraft/purpur-server" "VELOCITY_DIR=/srv/minecraft/velocity"
        (string-append "MC_SHEPHERD_SOCKET=" %socket)
        "SSL_CERT_DIR=/etc/ssl/certs" "SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt"
        #~(string-append "MC_OPENSSL_LIB=" #$(specification->package "openssl") "/lib")
        ((assq-ref %store-path 'environment)
         "bash-minimal" "coreutils" "grep" "sed" "gawk" "findutils" "diffutils" "jq" "yq" "curl"
         "openjdk@25" %shepherd)))

(define %environment
  (computed-file "minecraft-env"
                 #~(call-with-output-file #$output
                     (lambda (port)
                       (for-each (lambda (variable) (format port "export ~a\n" variable))
                                 (list #$@%environment-variables))))))

;; paths under /etc/minecraft ∴ the next start runs the new scripts. a change in here = `herd restart
;; minecraft` as root (kicks everyone) or reboot. sigterm = world saved
(define %minecraft-shepherd
  (scheme-file
   "minecraft-shepherd.scm"
   #~(begin
       (use-modules (shepherd service))
       (define (server name requirement grace-period)
         (service (list name)
                  #:requirement requirement
                  #:documentation "mc-run.sh: the files of the applied system, then java."
                  #:start (make-forkexec-constructor
                           (list #$%sh "/etc/minecraft/mc-run.sh" (symbol->string name))
                           #:directory "/home/minecraft"
                           #:log-file (string-append "/home/minecraft/.local/state/" (symbol->string name) ".log"))
                  #:stop (make-kill-destructor SIGTERM #:grace-period grace-period)
                  #:respawn? #t
                  #:respawn-delay 5
                  ;; 3 crashes in 5 min = failing, not a silent loop (mc status shows it)
                  #:respawn-limit (quote (3 . 300))))
       (register-services
        (list (server 'purpur '() 180)
              (server 'velocity '(purpur) 30)
              (service '(mc-watch)
                       #:documentation "Answers !status + !backup in minecraft chat."
                       #:start (make-forkexec-constructor
                                (list #$%sh "/etc/minecraft/mc-watch.sh")
                                #:directory "/home/minecraft"
                                #:log-file "/home/minecraft/.local/state/mc-watch.log")
                       #:stop (make-kill-destructor)
                       #:respawn? #t
                       #:respawn-delay 5)))
       (start-in-the-background '(purpur velocity mc-watch)))))

;; a new subvolume belongs to root. shepherd wants its socket folder 700 + owned. /srv/minecraft 750:
;; plugin data (login db) + secrets are in there, my user reads it through the group
(define %directories
  #~(begin
      (use-modules (guix build utils))
      (let ((user (getpwnam "minecraft")))
        (for-each (lambda (directory mode)
                    (mkdir-p directory)
                    (chown directory (passwd:uid user) (passwd:gid user))
                    (chmod directory mode))
                  '("/home/minecraft" "/srv/minecraft" "/home/minecraft/.local"
                    "/home/minecraft/.local/run" "/home/minecraft/.local/run/shepherd" "/home/minecraft/.local/state")
                  '(#o750 #o750 #o700 #o700 #o700 #o700)))))

;; diod: no auth, unencrypted ∴ nftables only lets the main pc in
(lambda (shared)
  (list (simple-service 'minecraft-scripts etc-service-type
                        `(("minecraft"
                           ,(file-union "minecraft"
                                        `(("env" ,%environment)
                                          ("shepherd.scm" ,%minecraft-shepherd)
                                          ("mc" ,(local-file "../../home/dot_local/bin/executable_mc" "mc"))
                                          ("mc-run.sh" ,(local-file "mc-run.sh"))
                                          ("mc-deploy.sh" ,(local-file "mc-deploy.sh"))
                                          ("mc-watch.sh" ,(local-file "mc-watch.sh"))
                                          ("mc-files.sh" ,(local-file "mc-files.sh"))
                                          ("files" ,(local-file "minecraft-files.txt"))
                                          ("downloads" ,%download-lines)
                                          ("resourcepack.zip" ,(file-append %resource-pack "/resourcepack.zip"))
                                          ("configs"
                                           ,(configs-with-ports
                                             (list (cons "@MINECRAFT_PORT@" (shared "minecraftPort"))
                                                   (cons "@PURPUR_PORT@" (shared "purpurPort"))
                                                   (cons "@BEDROCK_PORT@" (shared "bedrockPort"))
                                                   (cons "@RESOURCE_PACK_URL@"
                                                         (format #f "http://~a:~a/resourcepack.zip" (shared "publicName")
                                                                 (first (assq-ref (load "protocols.scm") 'status))))
                                                   (cons "@RESOURCE_PACK_SHA1@"
                                                         #~(call-with-input-file #$(file-append %resource-pack "/sha1")
                                                             get-string-all))))))))))
        (simple-service 'minecraft-directories activation-service-type %directories)
        (simple-service 'diod shepherd-root-service-type
                        (list (shepherd-service
                               (provision '(diod))
                               (requirement '(networking user-processes user-homes))
                               (documentation "9p file server (diod).")
                               (start #~(make-forkexec-constructor
                                         (list #$(file-append (specification->package "diod") "/sbin/diod")
                                               "--foreground" "--no-auth" "--no-hostname-lookup"
                                               "--allsquash" "--squashuser" "minecraft"
                                               "--listen" "[::]:564"
                                               "--export" "/srv/minecraft")
                                         #:log-file "/var/log/diod.log"))
                               (stop #~(make-kill-destructor)))))
        ;; stop = velocity, then purpur
        (simple-service 'minecraft shepherd-root-service-type
                        (list (shepherd-service
                               (provision '(minecraft))
                               (requirement '(networking user-processes user-homes sops-secrets))
                               (documentation "The minecraft users shepherd: purpur, velocity, mc-watch (mc).")
                               (start #~(make-forkexec-constructor
                                         (list #$(file-append %shepherd "/bin/shepherd")
                                               "--socket" #$%socket
                                               "--config" "/etc/minecraft/shepherd.scm"
                                               "--logfile" "/home/minecraft/.local/state/shepherd.log")
                                         #:user "minecraft" #:group "minecraft"
                                         #:directory "/home/minecraft"
                                         #:environment-variables (list #$@%environment-variables)))
                               (stop #~(make-kill-destructor SIGTERM #:grace-period 240)))))))
