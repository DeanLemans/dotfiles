;; arti w/ onion services, not in guix. new version: change version + hash (`guix download`), arti-Cargo.lock = Cargo.lock out of that crate
(use-modules (gnu)
             (guix packages)
             (guix utils)
             (guix build-system cargo)
             (guix import crate)
             (gnu packages compression)
             (gnu packages pkg-config)
             (gnu packages sqlite)
             (gnu packages tls)
             ((guix licenses) #:prefix license:))

(package
  (name "arti")
  (version "2.9.0")
  (source (crate-source name version "0npxjs6wb82gk8wlfrpf9ijp7lvamhqqiskw0n3bx4f4dmqb0amq"))
  (build-system cargo-build-system)
  (arguments
   ;; onion-service-service isnt in default build
   (list #:features ''("onion-service-service")
         #:install-source? #f
         ;; would compile everything twice
         #:tests? #f))
  (native-inputs (list pkg-config))
  (inputs (cons* openssl sqlite `(,zstd "lib")
                 (cargo-inputs-from-lockfile
                  (string-append (current-source-directory) "/arti-Cargo.lock"))))
  (home-page "https://arti.torproject.org")
  (synopsis "Tor in Rust")
  (description "Tor client that can also host onion services, written in Rust.")
  (license (list license:expat license:asl2.0)))
