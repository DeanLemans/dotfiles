;; the server users home: user packages, nnn. deployed by config.scm (guix-home-service-type)
;; rest of the user config (fish ETC) stays in chezmoi
(use-modules (gnu)
             (gnu home)
             (gnu home services)
             (gnu packages admin)
             (gnu packages base)
             (gnu packages compression)
             (guix packages))

(define %binaries (load "binaries.scm"))

;; the user side of the networks: nomadnet tui (reticulum), nncp commands, gnunet cli. daemons in config.scm
(define %nomadnet (load "reticulum.scm"))
(define %nncp (load "nncp.scm"))

(define %home-packages
  (cons* (assq-ref %binaries 'lazygit) (assq-ref %binaries 'duf) %nomadnet %nncp
         ;; site-update: link check + graph view (graphviz below draws mermaid)
         (assq-ref %binaries 'lychee) (assq-ref %binaries 'force-graph)
        (specifications->packages
         '("nnn" "fzf" "zoxide" "bat" "eza" "emacs-no-x" "chezmoi"
           "bombadillo" "w3m" "lynx"
           ;; kittys terminfo for ssh from kitty, ncurses sets TERMINFO_DIRS
           "kitty:terminfo" "ncurses"
           ;; fenv: fish login loads /etc/profile + ~/.profile (guix home) w/ it
           "fish-foreign-env"
           "fastfetch" "gnunet" "lowdown" "graphviz" "kubo"))))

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
   (list (simple-service 'nnn-files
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
                           ("NNN_FCOLORS" . "0b0e04020005060801030d09"))))
   %base-home-services)))
