# paths > `/address TAB path`: -v root=<dir/>
{ print "/" slug(substr($0, length(root) + 1)) "\t" $0 }
