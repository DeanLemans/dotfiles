;; server users packages + nnn, rest of user config stays in chezmoi
(define-module (server home)
  #:use-module (server binaries)
  #:use-module (server networks nncp)
  #:use-module (server networks reticulum)
  #:use-module (server site wak)
  #:use-module (gnu)
  #:use-module (gnu home)
  #:use-module (gnu home services)
  #:use-module (gnu packages admin)
  #:use-module (gnu packages base)
  #:use-module (gnu packages compression)
  #:use-module (guix packages)
  #:export (%home))

(define %home-packages
  (cons* lazygit duf wtf nomadnet nncp-tools
         ;; for site-update (quickjs + vips too)
         lychee force-graph pele wak
        (specifications->packages
         '("nnn" "fzf" "zoxide" "bat" "eza" "emacs-no-x" "chezmoi"
           "bombadillo" "w3m" "lynx"
           ;; kittys terminfo for ssh from kitty, ncurses sets TERMINFO_DIRS
           "kitty:terminfo" "ncurses"
           ;; fish login loads /etc/profile + ~/.profile w/ it
           "fish-foreign-env"
           ;; dashboard top + its traffic row, daemon is in config.scm
           "btop" "vnstat"
           "fastfetch" "gnunet" "lowdown" "quickjs" "vips"
           ;; text on share images of site
           "font-dejavu" "kubo"))))

;; from same tarball as nnn ∴ versions match
(define (nnn-source-dir name path)
  (computed-file name
                 (with-imported-modules '((guix build utils))
                   #~(begin
                       (use-modules (guix build utils))
                       (setenv "PATH" (string-append #$tar "/bin:" #$gzip "/bin"))
                       (mkdir #$output)
                       (invoke "tar" "xzf" #$(package-source nnn)
                               "--strip-components=2" "-C" #$output
                               (string-append "nnn-" #$(package-version nnn) "/" #$path))))))

(define %nnn-plugins (nnn-source-dir "nnn-plugins" "plugins"))
(define %nnn-quitcd (nnn-source-dir "nnn-quitcd" "misc/quitcd"))

(define %home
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
                             ;; terminal palette ∴ follows theme
                             ("NNN_COLORS" . "4236")
                             ("NNN_FCOLORS" . "0b0e04020005060801030d09"))))
     %base-home-services))))
