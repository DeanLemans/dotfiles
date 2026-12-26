;; awk for site/build.sh, not in guix. hash: `guix hash -x --serializer=nar <clone>`
(define-module (server site wak)
  #:use-module (gnu)
  #:use-module (guix packages)
  #:use-module (guix git-download)
  #:use-module (guix build-system gnu)
  #:use-module ((guix licenses) #:prefix license:)
  #:export (wak))

(define wak
  (let ((commit "4ae0092ba4fe7eb5dced5da31e65649d0e706ada"))
    (package
      (name "wak")
      ;; last tag is from 2024, this is what it prints
      (version (git-version "26.12" "0" commit))
      (source (origin
                (method git-fetch)
                (uri (git-reference
                      (url "https://github.com/raygard/wak")
                      (commit commit)))
                (file-name (git-file-name name version))
                (sha256
                 (base32 "0cnkv4f0n2vx770lcdmqhv3rnhw3dbw9fk6ldq192gqga7v37z75"))))
      (build-system gnu-build-system)
      (arguments
       (list #:make-flags #~(list "CC=gcc" (string-append "prefix=" #$output))
             ;; `make test` never fails
             #:tests? #f
             ;; only rewrites same makefile
             #:phases #~(modify-phases %standard-phases
                          (delete 'configure))))
      (home-page "https://github.com/raygard/wak")
      (synopsis "Compact awk implementation")
      (description "A small implementation of the awk language, mostly compatible with POSIX awk.")
      (license license:bsd-0))))
