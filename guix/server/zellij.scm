;; system package (config.scm): the minecraft user needs it too
(use-modules (guix packages)
             (guix download)
             (guix build-system copy)
             ((guix licenses) #:prefix license:))

;; not in guix. official static musl build, no-web = without zellijs web server
(define zellij
  (package
    (name "zellij")
    (version "0.46.1")
    (source (origin
              (method url-fetch)
              (uri (string-append "https://github.com/zellij-org/zellij/releases/download/v"
                                  version "/zellij-no-web-x86_64-unknown-linux-musl.tar.gz"))
              (sha256
               (base32 "1gzhcmsrnmkxgmi21rlpyw9vwfmzd0ql3448qr39n4pxv139k0gk"))))
    (build-system copy-build-system)
    (arguments (list #:install-plan #~'(("zellij" "bin/"))))
    (supported-systems '("x86_64-linux"))
    (home-page "https://zellij.dev")
    (synopsis "Terminal workspace (multiplexer)")
    (description "Official static musl release binary of zellij, without the web server.")
    (license license:expat)))

zellij
