;; nncp acts as tool it is called by, but guix ships no links
(define-module (server networks nncp)
  #:use-module (gnu)
  #:use-module (guix packages)
  #:use-module (guix build-system trivial)
  #:use-module (gnu packages uucp)
  #:export (nncp-tools))

(define nncp-tools
  (package
    (name "nncp-tools")
    (version (package-version nncp))
    (source #f)
    (build-system trivial-build-system)
    (arguments
     (list #:modules '((guix build utils))
           #:builder
           #~(begin
               (use-modules (guix build utils))
               (mkdir-p (string-append #$output "/bin"))
               (for-each (lambda (tool)
                           (symlink (string-append #$nncp "/bin/nncp")
                                    (string-append #$output "/bin/" tool)))
                         '("nncp" "nncp-ack" "nncp-bundle" "nncp-call" "nncp-caller" "nncp-cfgdir"
                           "nncp-cfgenc" "nncp-cfgmin" "nncp-cfgnew" "nncp-check" "nncp-cronexpr"
                           "nncp-daemon" "nncp-exec" "nncp-file" "nncp-freq" "nncp-hash" "nncp-log-rotate"
                           "nncp-pkt" "nncp-reass" "nncp-rm" "nncp-stat" "nncp-toss" "nncp-trns"
                           "nncp-xfer")))))
    (home-page "https://nncpgo.org/")
    (synopsis "NNCP tools as links to the nncp binary")
    (description "Links named after every NNCP tool, pointing at the single nncp binary of guix.")
    (license (package-license nncp))))
