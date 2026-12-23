;; purpur gets cpu first
(use-modules (gnu))
(list (file-append (specification->package "coreutils") "/bin/nice") "-n" "10")
