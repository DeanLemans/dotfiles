# pages where column is empty/0: -v column=<name> <all pages>
BEGIN {
	FS = "\t"
	if (!(column in page_column)) stop_build("no page column " column)
}
!$page_column[column]
