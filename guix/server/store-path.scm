;; scripts + services find their programs in the store, never in the system profile (/run/current-system):
;; that one changes w/ every reconfigure, a package missing there only shows when the script runs.
;; this way guix knows every dependency ∴ a wrong or missing one fails the reconfigure.
;; last expression = an alist: path, environment, script, sh
(use-modules (gnu)
             (srfi srfi-1))

(define %sh (file-append (specification->package "bash-minimal") "/bin/sh"))

;; packages (names or packages) > bin + sbin of each, ":" between. parts for mixed-text-file / string-append
(define (path . packages)
  (cdr (append-map (lambda (package)
                     (let ((package (if (string? package) (specification->package package) package)))
                       (list ":" (file-append package "/bin") ":" (file-append package "/sbin"))))
                   packages)))

;; "PATH=..." for #:environment-variables
(define (environment . packages)
  #~(string-append "PATH=" #$@(apply path packages)))

;; file run w/ only these packages on PATH, arguments passed on. executable ∴ also for socat EXEC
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
