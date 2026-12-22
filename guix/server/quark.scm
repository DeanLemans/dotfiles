;; quark (http) from a newer commit than guix has. the guix one never frees a connection that closes
;; w/o a request (what the monit port check does every 30s) ∴ full after a few hours, port 80 hangs.
;; fixed upstream in f1892c4 + 35e3b69. loaded by site.scm, last expression = the package.
;; guix updated its quark past those: delete this file
(use-modules (gnu)
             (guix packages)
             (guix git-download))

(let ((quark (specification->package "quark"))
      (commit "f45ca668af3d615e9215db49f190ea2833cecc18"))
  (package
    (inherit quark)
    (version (git-version "0.0.0" "1" commit))
    (source (origin
              (inherit (package-source quark))
              (uri (git-reference
                    (url "https://git.suckless.org/quark/")
                    (commit commit)))
              (file-name (git-file-name "quark" version))
              (sha256
               (base32 "0fkzxs4f3m47ci5l3hx0gzc9bpr7v952si61mxgyxz31iy7vgfyr"))))))
