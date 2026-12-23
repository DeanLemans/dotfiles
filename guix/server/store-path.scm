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

`((path . ,path) (environment . ,environment) (script . ,script) (sh . ,%sh))
