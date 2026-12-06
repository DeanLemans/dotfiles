;; command prefix for the background daemons: purpur gets the cpu when they compete
(use-modules (gnu))
(list (file-append (specification->package "coreutils") "/bin/nice") "-n" "10")
