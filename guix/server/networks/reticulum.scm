;; reticulum + nomadnet, not in guix (`guix import pypi`)
(define-module (server networks reticulum)
  #:use-module (gnu)
  #:use-module (guix packages)
  #:use-module (guix download)
  #:use-module (guix git-download)
  #:use-module (guix build-system pyproject)
  #:use-module ((guix licenses) #:prefix license:)
  #:export (nomadnet))

(define (markqvist-git repository hash)
  (lambda (name version)
    (origin
      (method git-fetch)
      (uri (git-reference
            (url (string-append "https://github.com/markqvist/" repository))
            (commit version)))
      (file-name (git-file-name name version))
      (sha256 (base32 hash)))))

;; source = (name version) > origin
(define (reticulum-package name version source inputs home-page license synopsis description)
  (package
    (name name)
    (version version)
    (source (source name version))
    (build-system pyproject-build-system)
    ;; sanity-check imports rnodeconf, which touches $HOME = fails in build
    (arguments (list #:tests? #f
                     #:phases #~(modify-phases %standard-phases
                                  (delete 'sanity-check))))
    (propagated-inputs inputs)
    (native-inputs (list (specification->package "python-setuptools")))
    (home-page home-page)
    (synopsis synopsis)
    (description description)
    (license license)))

(define python-rns
  (reticulum-package "python-rns" "1.6.2"
                     (lambda (name version)
                       (origin
                         (method url-fetch)
                         (uri (pypi-uri "rns" version))
                         (sha256 (base32 "0w2zirz8syalxj3080f82mf64qs0wfl5fqw53ni9fjwk3x94z32r"))))
                     (map specification->package '("python-cryptography" "python-pyserial"))
                     "https://reticulum.network/"
                     (license:non-copyleft "https://github.com/markqvist/Reticulum/blob/master/LICENSE")
                     "Encrypted mesh networking stack"
                     "Reticulum, a self-configuring encrypted mesh networking stack."))

(define python-lxmf
  (reticulum-package "python-lxmf" "1.3.2"
                     (markqvist-git "lxmf" "1bc9a6yg0s00sfrxd4bvxk0yjryfmxa78sbwwnqmkpsxbsiy1a5b")
                     (list python-rns)
                     "https://github.com/markqvist/lxmf"
                     (license:non-copyleft "https://github.com/markqvist/LXMF/blob/master/LICENSE")
                     "Lightweight Extensible Message Format for Reticulum"
                     "Lightweight Extensible Message Format for Reticulum."))

(define nomadnet
  (reticulum-package "python-nomadnet" "1.5.2"
                     (markqvist-git "nomadnet" "00yq83x0j6qvahmflq2a2bki52m2xdc6k0nx86y725dv0fi7ybcf")
                     (cons python-lxmf (map specification->package '("python-qrcode" "python-urwid")))
                     "https://github.com/markqvist/nomadnet"
                     license:expat
                     "Terminal client and node for Reticulum"
                     "Nomad Network, a TUI messenger and page node on Reticulum."))
