;; reticulum + nomadnet, not in guix. from `guix import pypi`. loaded by home.scm
;; (nomadnet tui) and config.scm (nomadnet daemon), last expression = nomadnet
(use-modules (gnu)
             (guix packages)
             (guix download)
             (guix git-download)
             (guix build-system pyproject)
             ((guix licenses) #:prefix license:))

(define python-rns
  (package
    (name "python-rns")
    (version "1.6.2")
    (source (origin
              (method url-fetch)
              (uri (pypi-uri "rns" version))
              (sha256
               (base32 "0w2zirz8syalxj3080f82mf64qs0wfl5fqw53ni9fjwk3x94z32r"))))
    (build-system pyproject-build-system)
    ;; sanity-check imports every script, rnodeconf touches $HOME at import = fails in the build
    (arguments (list #:tests? #f
                     #:phases #~(modify-phases %standard-phases
                                  (delete 'sanity-check))))
    (propagated-inputs (map specification->package '("python-cryptography" "python-pyserial")))
    (native-inputs (list (specification->package "python-setuptools")))
    (home-page "https://reticulum.network/")
    (synopsis "Encrypted mesh networking stack")
    (description "Reticulum, a self-configuring encrypted mesh networking stack.")
    (license (license:non-copyleft "https://github.com/markqvist/Reticulum/blob/master/LICENSE"))))

(define python-lxmf
  (package
    (name "python-lxmf")
    (version "1.3.2")
    (source (origin
              (method git-fetch)
              (uri (git-reference
                    (url "https://github.com/markqvist/lxmf")
                    (commit version)))
              (file-name (git-file-name name version))
              (sha256
               (base32 "1bc9a6yg0s00sfrxd4bvxk0yjryfmxa78sbwwnqmkpsxbsiy1a5b"))))
    (build-system pyproject-build-system)
    ;; sanity-check imports every script, rnodeconf touches $HOME at import = fails in the build
    (arguments (list #:tests? #f
                     #:phases #~(modify-phases %standard-phases
                                  (delete 'sanity-check))))
    (propagated-inputs (list python-rns))
    (native-inputs (list (specification->package "python-setuptools")))
    (home-page "https://github.com/markqvist/lxmf")
    (synopsis "Lightweight Extensible Message Format for Reticulum")
    (description "Lightweight Extensible Message Format for Reticulum.")
    (license (license:non-copyleft "https://github.com/markqvist/LXMF/blob/master/LICENSE"))))

(define python-nomadnet
  (package
    (name "python-nomadnet")
    (version "1.5.2")
    (source (origin
              (method git-fetch)
              (uri (git-reference
                    (url "https://github.com/markqvist/nomadnet")
                    (commit version)))
              (file-name (git-file-name name version))
              (sha256
               (base32 "00yq83x0j6qvahmflq2a2bki52m2xdc6k0nx86y725dv0fi7ybcf"))))
    (build-system pyproject-build-system)
    ;; sanity-check imports every script, rnodeconf touches $HOME at import = fails in the build
    (arguments (list #:tests? #f
                     #:phases #~(modify-phases %standard-phases
                                  (delete 'sanity-check))))
    (propagated-inputs (cons python-lxmf
                             (map specification->package '("python-qrcode" "python-urwid"))))
    (native-inputs (list (specification->package "python-setuptools")))
    (home-page "https://github.com/markqvist/nomadnet")
    (synopsis "Terminal client and node for Reticulum")
    (description "Nomad Network, a TUI messenger and page node on Reticulum.")
    (license license:expat)))

python-nomadnet
