;; guix's nncp is one binary that behaves as the tool it is called by (argv[0]) but ships no links ∴
;; links for every tool. loaded by config.scm (the daemon) + home.scm (the commands), last expression
;; = the package
(use-modules (gnu)
             (guix packages)
             (guix build-system trivial)
             (gnu packages uucp))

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
  (license (package-license nncp)))
