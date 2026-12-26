;; root, every 5 min: services that failed/keep crashing > /run/service-problems, server-status problems shows them
;; monit only sees processes + ports ≠ one-shots, disabled services + crash loops
;; raw reply of shepherd ≠ text of herd ∵ text doesnt say if failed one-shot worked later
(use-modules (ice-9 match)
             (srfi srfi-1))

(define %out "/run/service-problems")
(define %crash-seconds (* 15 60))
;; shepherd of system + the one of minecraft (minecraft.scm)
(define %shepherds
  '(("/var/run/shepherd/socket" . "herd")
    ("/home/minecraft/.local/run/shepherd/socket" . "herd -s /home/minecraft/.local/run/shepherd/socket")))

;; times are newest first
(define (problem service herd)
  (define (field name)
    (match (assq name (cddr service))
      ((_ value) value)))
  (define name (car (field 'provides)))
  (match (list (field 'startup-failures) (field 'status-changes) (field 'last-respawns))
    ((_ _ _)
     (=> next)
     (if (field 'enabled?)
         (next)
         (format #f "service ~a is off (crashed too often?), as root: ~a enable ~a, ~a start ~a" name herd name herd name)))
    ;; stopped at the same moment = that was its last try
    (((failed . _) (('stopped . stopped) . _) _)
     (=> next)
     (if (<= (abs (- stopped failed)) 1)
         (format #f "service ~a failed to start, as root: ~a status ~a" name herd name)
         (next)))
    ((_ _ (respawned . _))
     (=> next)
     (if (< (- (current-time) respawned) %crash-seconds)
         (format #f "service ~a crashed + got restarted, as root: ~a status ~a" name herd name)
         (next)))
    (_ #f)))

(define (problems path herd)
  (define shepherd (socket PF_UNIX SOCK_STREAM 0))
  (connect shepherd AF_UNIX path)
  (write '(shepherd-command (version 0) (action status) (service root) (arguments ()) (directory "/")) shepherd)
  (force-output shepherd)
  (match (read shepherd)
    (('reply ('version 0 _ ...) ('result (services)) ('error #f) _ ...)
     (filter-map (lambda (service) (problem service herd)) services))))

;; 1 that doesnt answer is a problem itself, not a reason to skip the other
(define (problems-or-silence path herd)
  (catch #t
    (lambda () (problems path herd))
    (lambda (key . arguments)
      (format (current-error-port) "~a: ~a ~s~%" path key arguments)
      (list (format #f "shepherd at ~a doesnt answer, as root: herd status service-check" path)))))

(let ((new (string-append %out ".new")))
  (call-with-output-file new
    (lambda (port)
      (for-each (match-lambda
                  ((path . herd)
                   (for-each (lambda (line) (display line port) (newline port))
                             (problems-or-silence path herd))))
                %shepherds)))
  (chmod new #o644)
  (rename-file new %out))
