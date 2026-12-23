# paths of bases + canvases > their page records, unlisted: -v root=<dir/>
{
	record["page"] = slug(substr($0, length(root) + 1))
	record["title"] = $0
	sub(/.*\//, "", record["title"])
	sub(/\.[^.]*$/, "", record["title"])
	record["file"] = $0
	record["unlisted"] = 1
	print_page_record(record)
}
