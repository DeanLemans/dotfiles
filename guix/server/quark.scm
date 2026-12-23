;; quark cant send own 404 page or compressed files, calls pdf smth browsers dont know ∴ patches. commit pinned: older ones never free connections w/o request ∴ port 80 hangs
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
               (base32 "0fkzxs4f3m47ci5l3hx0gzc9bpr7v952si61mxgyxz31iy7vgfyr"))
              (patches (list (local-file "quark-404.patch")
                             (local-file "quark-gzip.patch")
                             (local-file "quark-pdf.patch")))))))
