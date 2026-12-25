;; programs come from store, never /run/current-system ∴ missing package fails reconfigure, not script
(use-modules (gnu)
             (srfi srfi-1))

(define %sh (file-append (specification->package "bash-minimal") "/bin/sh"))

;; packages (names/packages) > bin + sbin of each
(define (path . packages)
  (cdr (append-map (lambda (package)
                     (let ((package (if (string? package) (specification->package package) package)))
                       (list ":" (file-append package "/bin") ":" (file-append package "/sbin"))))
                   packages)))

(define (environment . packages)
  #~(string-append "PATH=" #$@(apply path packages)))

;; file w/ only these packages on PATH. executable ∴ also for socat EXEC
(define (script name file . packages)
  (computed-file name
                 #~(begin
                     (call-with-output-file #$output
                       (lambda (port)
                         (display (string-append "#!" #$%sh "\nexport PATH=" #$@(apply path packages)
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

`((path . ,path) (environment . ,environment) (script . ,script) (sh . ,%sh)
  (with-substitutions . ,with-substitutions))
