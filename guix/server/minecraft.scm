;; minecraft as own user w/ own shepherd + 9p server: (shared name) > services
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

;; jdk output = the one w/ javac + jar
(define (jdk tool)
  #~(string-append (ungexp (specification->package "openjdk@25") "jdk") "/bin/" #$tool))

;; no config/datapack for it, see patch-jar.java
(define (patched-jar path download)
  (computed-file (basename path)
                 (with-imported-modules '((guix build utils))
                   #~(begin
                       (use-modules (guix build utils))
                       (invoke #$(jdk "java") #$(local-file "patch-jar.java") #$download #$output)))))

;; tries the backup name when the resource pack doesnt download
(define %pack-fallback
  (computed-file "pack-fallback.jar"
                 (with-imported-modules '((guix build utils))
                   #~(begin
                       (use-modules (guix build utils))
                       (let ((source #$(local-file "pack-fallback" "pack-fallback" #:recursive? #t)))
                         (invoke #$(jdk "javac") "-proc:none" "-d" "classes"
                                 "-cp" #$(second (assoc "velocity/velocity.jar" %downloads))
                                 (string-append source "/PackFallback.java"))
                         (invoke #$(jdk "jar") "--create" "--file" #$output "--date=1980-01-01T00:00:02Z"
                                 "-C" "classes" "." "-C" source "velocity-plugin.json"))))))

(define %deployed
  (cons (list "velocity/plugins/pack-fallback.jar" %pack-fallback)
        (map (match-lambda
               ((path download)
                (list path
                      (if (member path '("purpur-server/plugins/Veinminer.jar"
                                         "purpur-server/plugins/vane-enchantments.jar"
                                         "velocity/plugins/HyperZoneLogin.jar"
                                         "world/datapacks/mob-heads.zip"
                                         "world/datapacks/universal-cutter.zip"))
                          (patched-jar path download)
                          download))))
             %downloads)))

;; also keeps downloads from guix gc
(define %download-lines
  (apply mixed-text-file "minecraft-downloads"
         (append-map (match-lambda ((path download) (list download " " path "\n")))
                     %deployed)))

;; vane sends pack w/ replace ∴ client keeps only 1 ∴ all merged. on same files matcha wins. served by smolnet.sh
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
             ;; matcha hides xp ∵ it gives everyone 10000 levels, here levels count ∴ orbs, bar + texts back to vanilla
             (invoke unzip "-q" "-o" #$(download "resourcepack/matcha.zip") "-d" "pack"
                     "-x" "assets/minecraft/textures/entity/experience/experience_orb.png"
                     "assets/minecraft/textures/gui/sprites/hud/experience_bar_progress.png")
             (apply invoke #$(file-append (specification->package "sed") "/bin/sed") "-i"
                    "-e" "s/\\(\"gui.experience.level\": *\\)\"\"/\\1\"%s\"/"
                    "-e" "s/\\(\"container.repair.cost\": *\\)\"\"/\\1\"Enchantment Cost: %1$s\"/"
                    (find-files "pack/assets/minecraft/lang"))
             ;; [overpowered]/[strong] behind vanes names, made by mc-server-pack.sh
             (apply invoke #$(file-append (specification->package "sed") "/bin/sed") "-i"
                    "-f" #$(local-file "vane-names.sed")
                    (find-files "pack/assets/vane_enchantments/lang"))
             ;; dialogs cant show pictures, only text ∴ john pork is a letter in his own font, see dialog/pork.json
             (mkdir-p "pack/assets/welcome/font")
             (mkdir-p "pack/assets/welcome/textures")
             (copy-file #$(local-file "minecraft/velocity/server-icon.png") "pack/assets/welcome/textures/pork.png")
             (call-with-output-file "pack/assets/welcome/font/pork.json"
               (lambda (port)
                 (display "{\"providers\":[{\"type\":\"bitmap\",\"file\":\"welcome:pork.png\",\"height\":128,\"ascent\":7,\"chars\":[\"p\"]}]}" port)))
             (mkdir #$output)
             ;; fixed dates + order ∴ same content = same sha1, copy on mc-packs.net stays valid
             (with-directory-excursion "pack"
               (let ((files (find-files ".")))
                 (for-each (lambda (file) (utime file 316224000 316224000)) files)
                 (apply invoke #$(file-append (specification->package "zip") "/bin/zip")
                        "-q" "-X" (string-append #$output "/resourcepack.zip") files)))
             (let* ((pipe (open-pipe* OPEN_READ #$(file-append (specification->package "coreutils") "/bin/sha1sum")
                                      (string-append #$output "/resourcepack.zip")))
                    (sum (car (string-split (read-line pipe) #\space))))
               (close-pipe pipe)
               (call-with-output-file (string-append #$output "/sha1")
                 (lambda (port) (display sum port))))))))))

;; secrets stay placeholders ∵ store is world readable
;; substitutions: (placeholder . string/gexp)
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

;; mc sources it too. test box has 7.7G ∴ 4G
;; MC_DATA_DIR = all a backup needs, 1 subvolume ∴ 1 snapshot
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
         "bash-minimal" "coreutils" "grep" "sed" "gawk" "findutils" "diffutils" "gzip" "jq" "yq" "curl"
         "openjdk@25" %shepherd)))

(define %environment
  (computed-file "minecraft-env"
                 #~(call-with-output-file #$output
                     (lambda (port)
                       (for-each (lambda (variable) (format port "export ~a\n" variable))
                                 (list #$@%environment-variables))))))

;; paths under /etc/minecraft ∴ next start runs new scripts
;; ⚠ change in here = `herd restart minecraft` as root (kicks everyone)/reboot
(define %minecraft-shepherd
  (scheme-file
   "minecraft-shepherd.scm"
   #~(begin
       (use-modules (shepherd service) (shepherd service log-rotation))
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
                  ;; 3 crashes in 5 min = failing, no silent loop
                  #:respawn-limit (quote (3 . 300))))
       (register-services
        (list (server 'purpur '() 180)
              (server 'velocity '(purpur) 30)
              (service '(mc-watch)
                       #:documentation "Answers !status, !backup + !help in minecraft chat."
                       #:start (make-forkexec-constructor
                                (list #$%sh "/etc/minecraft/mc-watch.sh")
                                #:directory "/home/minecraft"
                                #:log-file "/home/minecraft/.local/state/mc-watch.log")
                       #:stop (make-kill-destructor)
                       #:respawn? #t
                       #:respawn-delay 5)
              ;; weekly, console logs above grow forever
              (log-rotation-service)))
       (start-in-the-background '(purpur velocity mc-watch log-rotation)))))

;; new subvolume belongs to root. shepherd wants socket folder 700
;; 750 ∵ login db + secrets are in there, my user reads through group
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

;; vane sends the first, pack-fallback has all
(define (resource-pack-url name)
  (format #f "http://~a:~a/resourcepack.zip" name (first (assq-ref (load "protocols.scm") 'status))))

;; diod: no auth, unencrypted ∴ nftables only lets main pc in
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
                                                   (cons "@RESOURCE_PACK_URL@" (resource-pack-url (shared "publicName")))
                                                   (cons "@RESOURCE_PACK_URL_BACKUP@"
                                                         (resource-pack-url (shared "publicNameBackup")))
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
        ;; stops velocity first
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
