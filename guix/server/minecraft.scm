;; minecraft as its own user (config.scm: no sudo, no login) + the 9p server for its files.
;; jars + datapacks (minecraft-files.txt), configs (minecraft/) + secrets get put in place by
;; mc-deploy.sh. a procedure: (shared name) > the services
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

;; lines "sha512 path url" > (path download), downloaded + checked by the reconfigure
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

;; "store_file path" lines. also keeps the downloads from guix gc
(define %download-lines
  (apply mixed-text-file "minecraft-downloads"
         (append-map (match-lambda ((path download) (list download " " path "\n")))
                     %downloads)))

;; minecraft/ w/ the ports filled in. secrets stay placeholders: the store is readable by everyone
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
                                          '#$substitutions)))
                       (unless (string=? text filled)
                         (make-file-writable file)
                         (call-with-output-file file
                           (lambda (port) (put-string port filled))
                           #:encoding "UTF-8"))))
                   (find-files #$output))))))

;; sourced by mc, mc-watch + mc-deploy, PATH = what they + start.sh run. test box has 7.7G ∴ 4.5G,
;; not the default 6G. worlds in the btrfs world subvolume (snapshots). openssl: guix has no system
;; libcrypto, geysers bedrock library wants one (velocity/start.sh)
(define %environment
  (apply mixed-text-file "minecraft-env"
         "export HOME=/home/minecraft USER=minecraft LOGNAME=minecraft SHELL=" %sh "\n"
         "export PURPUR_RAM=4608M MC_WORLD_DIR=/srv/minecraft\n"
         "export ZELLIJ_SOCKET_DIR=/home/minecraft/.cache/zellij-run\n"
         ;; curl (mc status) also when run w/o my env, e.g. status-snapshot.sh
         "export SSL_CERT_DIR=/etc/ssl/certs SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt\n"
         "export MC_OPENSSL_LIB=" (specification->package "openssl") "/lib\n"
         "export PATH="
         (append ((assq-ref %store-path 'path)
                  "bash-minimal" "coreutils" "grep" "sed" "findutils" "diffutils" "gzip" "procps"
                  "unzip" "jq" "curl" "openjdk@25" (assq-ref (load "binaries.scm") 'zellij))
                 '("\n"))))

(define (as-minecraft log script . arguments)
  #~(make-forkexec-constructor
     (list #$%sh #$script #$@arguments)
     #:user "minecraft" #:group "minecraft"
     #:directory "/home/minecraft"
     #:log-file #$(string-append "/var/log/" log ".log")
     ;; the rest of PATH comes from /etc/minecraft/env, mc needs id before it sources that
     #:environment-variables (list #$((assq-ref %store-path 'environment) "coreutils"))))

;; /srv/minecraft is its own subvolume, a new one belongs to root
(define %directories
  #~(begin
      (use-modules (guix build utils))
      (let ((user (getpwnam "minecraft")))
        (for-each (lambda (directory mode)
                    (mkdir-p directory)
                    (chown directory (passwd:uid user) (passwd:gid user))
                    (chmod directory mode))
                  '("/home/minecraft" "/srv/minecraft")
                  '(#o750 #o755)))))

;; diod: no auth + unencrypted ∴ nftables only lets the main pc in, over yggdrasil
;; no stop on minecraft: java gets sigterm at shutdown = clean save, `mc stop` before reboots is nicer
(lambda (shared)
  (list (simple-service 'minecraft-scripts etc-service-type
                        `(("minecraft"
                           ,(file-union "minecraft"
                                        `(("env" ,%environment)
                                          ("mc" ,(local-file "../../home/dot_local/bin/executable_mc" "mc"))
                                          ("deploy" ,(local-file "mc-deploy.sh"))
                                          ("downloads" ,%download-lines)
                                          ("configs"
                                           ,(configs-with-ports
                                             (list (cons "@MINECRAFT_PORT@" (shared "minecraftPort"))
                                                   (cons "@PURPUR_PORT@" (shared "purpurPort"))
                                                   (cons "@BEDROCK_PORT@" (shared "bedrockPort"))
                                                   (cons "@VOICE_PORT@" (shared "voicePort"))
                                                   (cons "@VOICE_BRIDGE_PORT@" (shared "voiceBridgePort"))
                                                   (cons "@VOICE_NAME@" (shared "publicNameBackup"))))))))))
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
                                               "--export" "/srv/minecraft"
                                               "--export" "/home/minecraft/purpur-server"
                                               "--export" "/home/minecraft/velocity")
                                         #:log-file "/var/log/diod.log"))
                               (stop #~(make-kill-destructor)))))
        (simple-service 'minecraft shepherd-root-service-type
                        (list (shepherd-service
                               (provision '(minecraft))
                               (requirement '(networking user-processes user-homes))
                               (one-shot? #t)
                               (documentation "Start purpur + velocity (mc start) at boot.")
                               (start (as-minecraft "minecraft" "/etc/minecraft/mc" "start")))
                              (shepherd-service
                               (provision '(mc-watch))
                               (requirement '(user-processes user-homes))
                               (respawn-delay 5)
                               (documentation "Answers !status + !backup in minecraft chat.")
                               (start (as-minecraft "mc-watch" (local-file "mc-watch.sh")))
                               (stop #~(make-kill-destructor)))))))
