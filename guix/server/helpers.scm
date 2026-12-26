;; what the other files share
;; programs come from store, never /run/current-system ∴ missing package fails reconfigure, not script
(define-module (server helpers)
  #:use-module (gnu)
  #:use-module (srfi srfi-1)
  #:use-module (guix utils)
  #:use-module (ice-9 rdelim)
  #:use-module (ice-9 regex)
  #:export (shared
            %sh
            path-variable
            script
            with-substitutions
            system-account
            %low-priority
            daemon))
(use-service-modules shepherd)

;; shared w/ chezmoi
(define %shared
  (call-with-input-file (string-append (current-source-directory) "/../../home/.chezmoidata.toml")
    (lambda (port)
      (let loop ((entries '()))
        (let ((line (read-line port)))
          (if (eof-object? line)
              entries
              (let ((found (string-match "^([A-Za-z]+) *= *\"?([^\"# ]+)" line)))
                (loop (if found
                          (acons (match:substring found 1) (match:substring found 2) entries)
                          entries)))))))))

(define (shared name)
  (or (assoc-ref %shared name)
      (error "not in home/.chezmoidata.toml:" name)))

(define %sh (file-append (specification->package "bash-minimal") "/bin/sh"))

;; packages (names/packages) > bin + sbin of each
(define (packages-path . packages)
  (cdr (append-map (lambda (package)
                     (let ((package (if (string? package) (specification->package package) package)))
                       (list ":" (file-append package "/bin") ":" (file-append package "/sbin"))))
                   packages)))

(define (path-variable . packages)
  #~(string-append "PATH=" #$@(apply packages-path packages)))

;; file w/ only these packages on PATH. executable ∴ also for socat EXEC
(define (script name file . packages)
  (computed-file name
                 #~(begin
                     (call-with-output-file #$output
                       (lambda (port)
                         (display (string-append "#!" #$%sh "\nexport PATH=" #$@(apply packages-path packages)
                                                 "\nexec " #$%sh " " #$file " \"$@\"\n")
                                  port)))
                     (chmod #$output #o555))))

;; copy of file/folder w/ placeholders filled in: (placeholder . string/gexp/store file)
(define (with-substitutions name source substitutions)
  (computed-file name
                 (with-imported-modules '((guix build utils))
                   #~(begin
                       (use-modules (guix build utils) (ice-9 textual-ports) (ice-9 string-fun) (srfi srfi-1))
                       (copy-recursively #$source #$output)
                       (for-each (lambda (file)
                                   (let* ((text (call-with-input-file file get-string-all #:encoding "UTF-8"))
                                          (filled (fold (lambda (pair text)
                                                          (string-replace-substring text (car pair) (cdr pair)))
                                                        text
                                                        (list #$@(map (lambda (pair) #~(cons #$(car pair) #$(cdr pair)))
                                                                      substitutions)))))
                                     (unless (string=? text filled)
                                       (make-file-writable file)
                                       (call-with-output-file file
                                         (lambda (port) (put-string port filled))
                                         #:encoding "UTF-8"))))
                                 (find-files #$output))))))

;; group + user of 1 daemon, cant log in. home /var/lib/<name>, only that user can read it
;; w/ "/var/empty" as home it owns nothing
(define* (system-account name #:optional (home (string-append "/var/lib/" name)))
  (list (user-group (name name) (system? #t))
        (user-account (name name)
                      (group name)
                      (system? #t)
                      (home-directory home)
                      (shell (file-append (specification->package "shadow") "/sbin/nologin")))))

;; purpur gets cpu first
(define %low-priority
  (list (file-append (specification->package "coreutils") "/bin/nice") "-n" "10"))

;; service of every long running daemon: lower priority than purpur, restarted when it dies, logs in /var/log
(define* (daemon names documentation command
                 #:key user (group user) directory environment (prepare #~#t)
                 (requirement '(networking user-processes))
                 (auto-start? #t) (log (symbol->string (car names))))
  (shepherd-service
   (provision names)
   (documentation documentation)
   (requirement requirement)
   (auto-start? auto-start?)
   (respawn-delay 5)
   ;; prepare = gexp, runs as root before each start
   (start #~(lambda _
              #$prepare
              ((make-forkexec-constructor
                (list #$@%low-priority #$@command)
                #:user #$user
                #:group #$group
                #:directory #$(or directory "/")
                #:environment-variables #$(if environment
                                              #~(list #$@environment)
                                              #~(default-environment-variables))
                #:log-file #$(string-append "/var/log/" log ".log")))))
   (stop #~(make-kill-destructor))))
