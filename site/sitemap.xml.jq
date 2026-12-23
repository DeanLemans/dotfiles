# pages.tsv > sitemap.xml
"<?xml version=\"1.0\" encoding=\"UTF-8\"?>
<urlset xmlns=\"http://www.sitemaps.org/schemas/sitemap/0.9\">",
($pages | split("\n")[] | select(. != "") | split("\t")
	| "<url><loc>\($base)/\(.[0]).html</loc>\(if .[7] != "" then "<lastmod>\(.[7])</lastmod>" else "" end)</url>"),
"</urlset>"
