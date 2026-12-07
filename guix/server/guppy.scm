;; the guppy protocol (udp 6775) reference server, one c file. not in guix. loaded by config.scm,
;; last expression = the package. upstream only chroots into the served dir and keeps root ∴ drop to
;; nobody (65534) right after the chroot, at build time (the source itself stays as it is).
;; also upstream dates a session w/ the time of the last activity ∴ the first request after 20s
;; of quiet times out right away
(use-modules (gnu)
             (guix packages)
             (guix git-download)
             (guix build-system gnu))

(package
  (name "guppys")
  (version "0.4.4")
  (source (origin
            (method git-fetch)
            (uri (git-reference
                  (url "https://github.com/dimkr/guppy-protocol")
                  (commit "cc6c74a0a835334241ec2a136f0eaf8af50c62b4")))
            (file-name (git-file-name name version))
            (sha256
             (base32 "16kbsp48yj584irkc4q8pmfmx2nyc92bdx6mr907grl00nfijfvn"))))
  (build-system gnu-build-system)
  (arguments
   (list #:tests? #f
         #:phases
         #~(modify-phases %standard-phases
             (delete 'configure)
             (add-after 'unpack 'drop-privileges
               (lambda _
                 (substitute* "guppys.c"
                   (("if \\(chroot\\(\"\\.\"\\) < 0\\)")
                    "if (chroot(\".\") < 0 || setgroups(0, NULL) < 0 || setgid(65534) < 0 || setuid(65534) < 0)")
                   ;; setgroups: drops roots extra groups too
                   (("#include <unistd.h>")
                    "#include <unistd.h>\n#include <grp.h>"))))
             (add-after 'unpack 'date-new-sessions
               (lambda _
                 (substitute* "guppys.c"
                   (("server\\.sessions\\[slot\\]\\.started = now;")
                    "clock_gettime(CLOCK_MONOTONIC, &server.sessions[slot].started);"))))
             (replace 'build
               (lambda _ (invoke "gcc" "-O2" "-o" "guppys" "guppys.c")))
             (replace 'install
               (lambda* (#:key outputs #:allow-other-keys)
                 (install-file "guppys" (string-append (assoc-ref outputs "out") "/bin")))))))
  (home-page "https://github.com/dimkr/guppy-protocol")
  (synopsis "Guppy protocol server")
  (description "Reference server of the guppy protocol, a small UDP based protocol.")
  (license #f))
