;; the server users home: user packages, nnn, zellij. deployed by config.scm (guix-home-service-type)
;; rest of the user config (fish ETC) stays in chezmoi
(use-modules (gnu)
             (gnu home)
             (gnu home services)
             (gnu packages admin)
             (gnu packages base)
             (gnu packages compression)
             (guix packages)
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

;; not in guix. official static go builds
(define lazygit
  (package
    (name "lazygit")
    (version "0.67.0")
    (source (origin
              (method url-fetch)
              (uri (string-append "https://github.com/jesseduffield/lazygit/releases/download/v"
                                  version "/lazygit_" version "_linux_x86_64.tar.gz"))
              (sha256
               (base32 "11rzk91arl1lzqzihqrnlpy62hbs4501mnz62bs6gl6crrcb0iq3"))))
    (build-system copy-build-system)
    (arguments (list #:install-plan #~'(("lazygit" "bin/"))))
    (supported-systems '("x86_64-linux"))
    (home-page "https://github.com/jesseduffield/lazygit")
    (synopsis "Terminal UI for git")
    (description "Official static release binary of lazygit.")
    (license license:expat)))

(define duf
  (package
    (name "duf")
    (version "0.9.1")
    (source (origin
              (method url-fetch)
              (uri (string-append "https://github.com/muesli/duf/releases/download/v"
                                  version "/duf_" version "_linux_x86_64.tar.gz"))
              (sha256
               (base32 "1rrdhd9z2l8xyfpr15180qnzl52dbrq69dmb75lybib2f0g8bpas"))))
    (build-system copy-build-system)
    (arguments (list #:install-plan #~'(("duf" "bin/"))))
    (supported-systems '("x86_64-linux"))
    (home-page "https://github.com/muesli/duf")
    (synopsis "Disk usage utility")
    (description "Official static release binary of duf.")
    (license license:expat)))

;; the user side of the networks: nomadnet tui (reticulum), nncp commands, gnunet cli. daemons in config.scm
(define %nomadnet (load "reticulum.scm"))
(define %nncp (load "nncp.scm"))

(define %home-packages
  (cons* zellij lazygit duf %nomadnet %nncp
        (specifications->packages
         '("nnn" "fzf" "zoxide" "bat" "eza" "emacs-no-x" "chezmoi"
           "bombadillo" "w3m" "lynx"
           ;; kittys terminfo for ssh from kitty, ncurses sets TERMINFO_DIRS
           "kitty:terminfo" "ncurses"
           ;; fenv: fish login loads /etc/profile + ~/.profile (guix home) w/ it
           "fish-foreign-env"
           "fastfetch" "gnunet" "lowdown" "kubo" "jq" "unzip"))))

;; plugins + quitcd from the same tarball nnn is built from ∴ versions always match
(define (nnn-source-dir name path)
  (computed-file name
                 #~(begin
                     (setenv "PATH" (string-append #$tar "/bin:" #$gzip "/bin"))
                     (mkdir #$output)
                     (system* "tar" "xzf" #$(package-source nnn)
                              "--strip-components=2" "-C" #$output
                              (string-append "nnn-" #$(package-version nnn) "/" #$path)))))

(define %nnn-plugins (nnn-source-dir "nnn-plugins" "plugins"))
(define %nnn-quitcd (nnn-source-dir "nnn-quitcd" "misc/quitcd"))

(home-environment
 (packages %home-packages)
 (services
  (append
   (list (simple-service 'velocity-libcrypto
                         home-files-service-type
                         `((".local/lib/openssl" ,(file-append (specification->package "openssl") "/lib"))))
         (simple-service 'nnn-files
                         home-xdg-configuration-files-service-type
                         `(("nnn/plugins" ,%nnn-plugins)
                           ("fish/functions/n.fish" ,(file-append %nnn-quitcd "/quitcd.fish"))))
         (simple-service 'nnn-env
                         home-environment-variables-service-type
                         `(("EDITOR" . "emacs")
                           ;; detail mode, hidden files, text in $EDITOR, cp/mv progress
                           ("NNN_OPTS" . "deHr")
                           ("NNN_BMS" . "d:$HOME/.local/share/chezmoi;m:/srv/minecraft;h:$HOME")
                           ("NNN_PLUG" . ,(literal-string "j:autojump;f:fzcd;o:fzopen;p:preview-tui;g:gitroot;c:chksum;x:!chmod +x \"$nnn\""))
                           ;; terminal palette (0-f) instead of fixed 256 colors ∴ follows the theme
                           ("NNN_COLORS" . "4236")
                           ("NNN_FCOLORS" . "0b0e04020005060801030d09")))
         ;; read by purpur-server/start.sh. test box has 7.7G ∴ 4.5G, not the default 6G.
         ;; worlds in the btrfs world subvolume (snapshots)
         (simple-service 'minecraft-env
                         home-environment-variables-service-type
                         '(("PURPUR_RAM" . "4608M")
                           ("ZELLIJ_SOCKET_DIR" . "$HOME/.cache/zellij-run")
                           ("MC_WORLD_DIR" . "/srv/minecraft"))))
   %base-home-services)))
