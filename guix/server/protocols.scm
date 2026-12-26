;; every site port, config.scm makes services, firewall + checks from it. open to yggdrasil only
;; (name port transport monit), monit: #t = port check, "pattern" = process, #f = not started at boot ∴ no check + server-apply leaves it alone
;; not done: titan, terse, fsp
'((gopher 70 tcp #t)
  (finger 79 tcp #t)
  ;; server status, open to everyone like finger
  (status 8079 tcp #t)
  (http 80 tcp #t)
  (spartan 300 tcp #t)
  (scorpion 1517 tcp #t)
  (nex 1900 tcp #t)
  (mercury 1958 tcp #t)
  (text 1961 tcp #t)
  (gemini 1965 tcp #t)
  (molerat 2693 tcp #t)
  (nncp 5400 tcp #f)
  (scroll 5699 tcp #t)
  (guppy 6775 udp "guppys")
  (gophers 7070 tcp #t)
  ;; networks.scm
  (git 9418 tcp #t)
  (nostr 7777 tcp #f)
  (ssb 8008 tcp #f))
