# paths on stdin > `/address TAB path`, the address = the path below root
#   awk -v root=<dir/> -f lib.awk -f addresses.awk
{ print "/" slug(substr($0, length(root) + 1)) "\t" $0 }
