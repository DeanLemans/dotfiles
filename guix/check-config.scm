;; builds nothing: loads config like `guix system` does + puts services together
;; ∴ finds unbound names, wrong fields, unknown packages, missing + double services
(use-modules (gnu services)
             (gnu system)
             (guix ui))

(define config
  (load* (string-append (dirname (current-filename)) "/server/config.scm")
         '((gnu system))))

(fold-services (operating-system-services config)
               #:target-type system-service-type)
