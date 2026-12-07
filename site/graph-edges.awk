# the links of the graph view, one `from TAB to` per pair
#   awk -f graph-edges.awk pages.tsv links
# pages.tsv: page TAB ... links (prepare.awk): /from TAB /to. pages not in pages.tsv are left out
BEGIN { FS = "\t" }
FILENAME == ARGV[1] { listed["/" $1] = 1; next }
$1 != $2 && ($1 in listed) && ($2 in listed) && !seen[$1, $2]++ { print substr($1, 2) "\t" substr($2, 2) }
