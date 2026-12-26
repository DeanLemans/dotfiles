;; upstream binaries guix doesnt have, pinned by hash (`guix download <url>`)
(define-module (server binaries)
  #:use-module (gnu)
  #:use-module (guix base16)
  #:use-module (guix base32)
  #:use-module (guix packages)
  #:use-module (guix download)
  #:use-module (guix build-system copy)
  #:use-module (guix utils)
  #:use-module (ice-9 string-fun)
  #:use-module (gnu packages base)
  #:use-module (gnu packages elf)
  #:use-module ((guix licenses) #:prefix license:)
  #:export (lychee
            force-graph
            pele
            lazygit
            duf
            wtf
            navidrome
            lokinet
            tildefriends))

;; {version} in url = version
(define* (release-binary name version url hash install-plan home-page license
                         #:key file-name)
  (package
    (name name)
    (version version)
    (source (origin
              (method url-fetch)
              (uri (string-replace-substring url "{version}" version))
              (file-name file-name)
              (hash (content-hash hash sha256))))
    (build-system copy-build-system)
    (arguments
     (list #:install-plan #~'#$install-plan
           ;; binaries stay untouched
           #:phases #~(modify-phases %standard-phases
                        (delete 'strip)
                        (delete 'validate-runpath)
                        (add-after 'install 'executable
                          (lambda _
                            (for-each (lambda (file) (chmod file #o555))
                                      (find-files (string-append #$output "/bin"))))))))
    (supported-systems '("x86_64-linux"))
    (home-page home-page)
    (synopsis (string-append "Official release binary of " name))
    (description (string-append "The official release binary of " name ", unmodified."))
    (license license)))

;; for binaries that arent static: guix has no /lib64 ∴ kernel cant find their loader. no --set-rpath, wtf segfaults w/ it
(define (with-glibc binary)
  (package
    (inherit binary)
    (arguments
     (substitute-keyword-arguments (package-arguments binary)
       ((#:phases phases)
        #~(modify-phases #$phases
            (add-before 'executable 'use-guix-glibc
              (lambda _
                (for-each (lambda (file)
                            (make-file-writable file)
                            (invoke #$(file-append patchelf "/bin/patchelf")
                                    "--set-interpreter" #$(file-append glibc "/lib/ld-linux-x86-64.so.2")
                                    file))
                          (find-files (string-append #$output "/bin")))))))))
    (description (string-append "The official release binary of " (package-name binary)
                                ", only its loader points to guix."))))

(define (github repository tag file)
  (string-append "https://github.com/" repository "/releases/download/" tag "/" file))

;; for site/build.sh
(define lychee
  (release-binary "lychee" "0.24.2"
                  (github "lycheeverse/lychee" "lychee-v{version}" "lychee-x86_64-unknown-linux-musl.tar.gz")
                  (base16-string->bytevector "73657a111819a30c47c08352896796f23d64e4eb2b3ed39b6d32149241566fc5")
                  '(("lychee" "bin/")) "https://lychee.cli.rs" license:expat))

;; for site/theme/graph.js
(define force-graph
  (release-binary "force-graph" "1.52.1"
                  "https://registry.npmjs.org/force-graph/-/force-graph-{version}.tgz"
                  (base16-string->bytevector "04869b063254674e65726935548140b85d811c39a57882e6dbe2f00720468092")
                  '(("dist/force-graph.min.js" "lib/force-graph/") ("LICENSE" "lib/force-graph/"))
                  "https://github.com/vasturiano/force-graph" license:expat))

;; for site/mermaid.js
(define pele
  (release-binary "pele" "1.13.0"
                  "https://registry.npmjs.org/pele/-/pele-{version}.tgz"
                  (base16-string->bytevector "00f879d86c5a6ece897ef70e18fd228a9952bba338a0cb1293b373900d7414bd")
                  '(("dist/pele.global.js" "lib/pele/") ("LICENSE" "lib/pele/"))
                  "https://pele.run" license:expat))

(define lazygit
  (release-binary "lazygit" "0.68.0"
                  (github "jesseduffield/lazygit" "v{version}" "lazygit_{version}_linux_x86_64.tar.gz")
                  (nix-base32-string->bytevector "192qgk6naa0axffhjf0afibjx11qkl036zwxsqfabxckw6qv5n56")
                  '(("lazygit" "bin/")) "https://github.com/jesseduffield/lazygit" license:expat))

(define duf
  (release-binary "duf" "0.9.1"
                  (github "muesli/duf" "v{version}" "duf_{version}_linux_x86_64.tar.gz")
                  (nix-base32-string->bytevector "1rrdhd9z2l8xyfpr15180qnzl52dbrq69dmb75lybib2f0g8bpas")
                  '(("duf" "bin/")) "https://github.com/muesli/duf" license:expat))

;; for dashboard, server-status starts it
(define wtf
  (with-glibc
   (release-binary "wtf" "0.51.1"
                   (github "wtfutil/wtf" "v{version}" "wtf_{version}_linux_amd64.tar.gz")
                   (base16-string->bytevector "f03eadc5b3db8036aa62163339e938a765fcbb5b035c6e52b52b1c4f6d187d32")
                   '(("wtfutil" "bin/")) "https://wtfutil.com" license:mpl2.0)))

(define navidrome
  (release-binary "navidrome" "0.66.0"
                  (github "navidrome/navidrome" "v{version}" "navidrome_{version}_linux_amd64.tar.gz")
                  (base16-string->bytevector "97e01f314a3539e3a9d6d5872180a41a51aa1de027aa9ba336fb7bedd0a9d916")
                  '(("navidrome" "bin/")) "https://www.navidrome.org" license:gpl3))

(define lokinet
  (release-binary "lokinet" "0.9.14"
                  (github "oxen-io/lokinet" "v{version}" "lokinet-linux-amd64-v{version}.tar.xz")
                  (base16-string->bytevector "4097f96779a007abf35f37a46394eb5af39debd27244c190ce6867caf7a5115d")
                  '(("lokinet" "bin/") ("bootstrap.signed" "share/lokinet/"))
                  "https://lokinet.org/" license:gpl3+))

(define tildefriends
  (release-binary "tildefriends" "0.2026.11"
                  "https://dev.tildefriends.net/cory/tildefriends/releases/download/v{version}/tildefriends-linux-x86_64-{version}"
                  (base16-string->bytevector "2f5db768de97526f01e062585948fc8f9632e1582e5bad7942c0f9e0d9449937")
                  '(("tildefriends" "bin/")) "https://www.tildefriends.net/" license:expat
                  #:file-name "tildefriends"))
