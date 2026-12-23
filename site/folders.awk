# folders w/o published index note > their lines for pages.tsv: <all pages> pages.tsv
BEGIN { FS = "\t" }
FILENAME == ARGV[1] { made[$1] = 1; next }
{
	n = split($1, seg, "/")
	split($3, rawseg, "/")
	page = path = ""
	for (i = 1; i < n; i++) {
		page = page seg[i] "/"
		path = path rawseg[i] "/"
		if ((page "index") in made) continue
		made[page "index"] = 1
		print page "index\t" rawseg[i] "\t" path "index\t\t\t\t\t\t\t"
	}
}
