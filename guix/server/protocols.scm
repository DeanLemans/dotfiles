;; every site port, services, firewall + checks are made from it. open to yggdrasil only
(define-module (server protocols)
  #:use-module (srfi srfi-1)
  #:export (%protocols
            protocol-port
            protocol-ports))

;; (name port transport monit), monit: #t = port check, "pattern" = process, #f = not started at boot ∴ no check + server-apply leaves it alone
;; not done: titan, terse, fsp
(define %protocols
  '((gopher 70 tcp #t)
    (finger 79 tcp #t)
    ;; server status, open to everyone like finger
    (status 8079 tcp #t)
    (http 80 tcp #t)
    (spartan 300 tcp #t)
    (scorpion 1517 tcp #t)
    (nex 1900 tcp #t)
    (mercury 1958 tcp #t)
    (text 1961 tcp #t)
    (gemini 1965 tcp #t)
    (molerat 2693 tcp #t)
    (nncp 5400 tcp #f)
    (scroll 5699 tcp #t)
    (guppy 6775 udp "guppys")
    (gophers 7070 tcp #t)
    ;; networks.scm
    (git 9418 tcp #t)
    (nostr 7777 tcp #f)
    (ssb 8008 tcp #f)))

;; same port twice = error
(for-each (lambda (entry)
            (when (> (count (lambda (other)
                              (and (= (cadr entry) (cadr other))
                                   (eq? (caddr entry) (caddr other))))
                            %protocols)
                     1)
              (error "port used twice in protocols.scm:" entry)))
          %protocols)

(define (protocol-port name)
  (let ((entry (assq name %protocols)))
    (unless entry
      (error "not in protocols.scm:" name))
    (cadr entry)))

(define (protocol-ports transport)
  (string-join (map (lambda (entry) (number->string (cadr entry)))
                    (filter (lambda (entry) (eq? (caddr entry) transport)) %protocols))
               ", "))
