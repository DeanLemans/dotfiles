;; guppy protocol (udp 6775), not in guix. 2 fixes at build time:
;; - it keeps root after chroot ∴ drop to user guppy (site.scm)
;; - it dates new session w/ last activity ∴ first request after 20s of quiet times out
(define-module (server site guppy)
  #:use-module (gnu)
  #:use-module (guix packages)
  #:use-module (guix git-download)
  #:use-module (guix build-system gnu)
  #:export (guppys))

(define guppys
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
                   ;; before chroot ∵ no /etc in there. drops roots extra groups too
                   (substitute* "guppys.c"
                     (("if \\(chroot\\(\"\\.\"\\) < 0\\)")
                      (string-append "struct passwd *user = getpwnam(\"guppy\");\n"
                                     "\tif (!user || chroot(\".\") < 0 || setgroups(0, NULL) < 0 ||\n"
                                     "\t    setgid(user->pw_gid) < 0 || setuid(user->pw_uid) < 0)"))
                     (("#include <unistd.h>")
                      "#include <unistd.h>\n#include <grp.h>\n#include <pwd.h>"))
                   ;; substitute* is silent when nothing matches ∴ new version would run as root
                   (invoke "grep" "-q" "setuid(user->pw_uid)" "guppys.c")))
               (add-after 'unpack 'date-new-sessions
                 (lambda _
                   (substitute* "guppys.c"
                     (("server\\.sessions\\[slot\\]\\.started = now;")
                      "clock_gettime(CLOCK_MONOTONIC, &server.sessions[slot].started);"))
                   (invoke "grep" "-q" "&server.sessions\\[slot\\].started" "guppys.c")))
               (replace 'build
                 (lambda _ (invoke "gcc" "-O2" "-o" "guppys" "guppys.c")))
               (replace 'install
                 (lambda* (#:key outputs #:allow-other-keys)
                   (install-file "guppys" (string-append (assoc-ref outputs "out") "/bin")))))))
    (home-page "https://github.com/dimkr/guppy-protocol")
    (synopsis "Guppy protocol server")
    (description "Reference server of the guppy protocol, a small UDP based protocol.")
    (license #f)))
