# 1 field of 1 page: -v page=<page> -v column=<name> <all pages>
BEGIN {
	FS = "\t"
	if (!(column in page_column)) stop_build("no page column " column)
}
$page_column["page"] == page { print $page_column[column]; exit }
