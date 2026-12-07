;; every site port. config.scm builds the services, firewall + monit checks from it
;;   (name port transport monit), monit: #t = port check (group protocols), networks = port check in
;;   that group, "pattern" = process check, #f = none
;; all open to yggdrasil only (200::/7). not done: titan, terse, fsp
'((gopher 70 tcp #t)
  (finger 79 tcp #t)
  ;; http, only the server checks (smolnet.sh status). open to everyone like finger (nftables.conf)
  (status 8079 tcp #t)
  (http 80 tcp #t)
  (spartan 300 tcp #t)
  (scorpion 1517 tcp #t)
  (nex 1900 tcp #t)
  (mercury 1958 tcp #t)
  (text 1961 tcp #t)
  (gemini 1965 tcp #t)
  (molerat 2693 tcp #t)
  ;; nncp-daemon, own keys, not started at boot ∴ no check
  (nncp 5400 tcp #f)
  (scroll 5699 tcp #t)
  (guppy 6775 udp "guppys")
  (gophers 7070 tcp #t)
  ;; networks.scm
  (nostr 7777 tcp networks)
  (ssb 8008 tcp networks))
