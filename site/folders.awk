# folders w/o published index note > their page records: <all pages> pages.tsv
BEGIN { FS = "\t" }
FILENAME == ARGV[1] { made[$page_column["page"]] = 1; next }
{
	n = split($page_column["page"], seg, "/")
	split($page_column["path"], rawseg, "/")
	page = path = ""
	for (i = 1; i < n; i++) {
		page = page seg[i] "/"
		path = path rawseg[i] "/"
		if ((page "index") in made) continue
		made[page "index"] = 1
		record["page"] = page "index"
		record["title"] = rawseg[i]
		record["path"] = path "index"
		print_page_record(record)
	}
}
