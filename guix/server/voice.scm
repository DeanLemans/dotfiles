;; browser voice chat for players w/o a voice mod: the voice web bridge plugin (minecraft-files.txt,
;; config in minecraft/purpur-server/plugins/voice-web-bridge) sends each player a link, nginx serves
;; that page on https voicePort + passes /voice-ws to the plugin on localhost. browsers only give
;; a page the mic on https ∴ a lets encrypt cert for publicNameBackup (voice-cert.sh).
;; a procedure: (shared name) > the services
(use-modules (gnu)
             (guix base16)
             (guix download)
             (guix packages))
(use-service-modules shepherd web)

(define script (assq-ref (load "store-path.scm") 'script))

;; the page from the plugins source, same version as its jar in minecraft-files.txt
(define %page
  (let ((source (origin
                  (method url-fetch)
                  (uri "https://github.com/NezuShin/voice-web-bridge/archive/refs/tags/V2.0.0.tar.gz")
                  (file-name "voice-web-bridge-2.0.0.tar.gz")
                  (hash (content-hash (base16-string->bytevector
                                       "a44ffd090b34487b8fbf0683e1d922e871ce300947d7506e5aeb564450df450a")
                                      sha256)))))
    (computed-file "voice-web-page"
                   (with-imported-modules '((guix build utils))
                     #~(begin
                         (use-modules (guix build utils))
                         (setenv "PATH" #$(file-append (specification->package "gzip") "/bin"))
                         (mkdir-p #$output)
                         (invoke #$(file-append (specification->package "tar") "/bin/tar")
                                 "xzf" #$source "-C" #$output "--strip-components=2"
                                 "voice-web-bridge-2.0.0/webpage"))))))

(lambda (shared)
  (define domain (shared "publicNameBackup"))
  (define port (shared "voicePort"))
  (define cert (script "voice-cert" (local-file "voice-cert.sh")
                       "coreutils" "curl" "grep" "openssl" "certbot"))

  (list
   (simple-service
    'voice-cert shepherd-root-service-type
    ;; at boot: a placeholder cert so nginx starts, then the real one. always #t, nginx w/ the
    ;; placeholder beats no nginx
    (list (shepherd-service
           (provision '(voice-cert))
           (requirement '(networking user-processes sops-secrets))
           (one-shot? #t)
           (documentation "Cert for the voice chat page, see voice-cert.sh.")
           (start #~(lambda _
                      (system* #$cert #$domain)
                      #t)))
          (shepherd-timer '(voice-cert-renew) "22 0,12 * * *"
                          #~(#$cert #$domain)
                          #:requirement '(networking user-processes sops-secrets))))
   (service nginx-service-type
            (nginx-configuration
             (shepherd-requirement '(voice-cert))
             (server-blocks
              (list (nginx-server-configuration
                     (listen (list (string-append port " ssl") (string-append "[::]:" port " ssl")))
                     (server-name (list domain))
                     (root %page)
                     (index '("voicechat.html"))
                     (ssl-certificate "/etc/certs/voice/fullchain.pem")
                     (ssl-certificate-key "/etc/certs/voice/privkey.pem")
                     (locations
                      (list (nginx-location-configuration
                             (uri "/voice-ws")
                             (body (list (string-append "proxy_pass http://127.0.0.1:"
                                                        (shared "voiceBridgePort") ";")
                                         "proxy_http_version 1.1;"
                                         "proxy_set_header Upgrade $http_upgrade;"
                                         "proxy_set_header Connection \"upgrade\";"
                                         "proxy_set_header Host $host;"
                                         ;; voice connections stay open for the whole session
                                         "proxy_read_timeout 3600s;"
                                         "proxy_send_timeout 3600s;"))))))))))))
