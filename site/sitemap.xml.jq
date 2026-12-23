# pages.tsv > sitemap.xml, w/o notes someone else wrote (noindex)
include "lib";
"<?xml version=\"1.0\" encoding=\"UTF-8\"?>
<urlset xmlns=\"http://www.sitemaps.org/schemas/sitemap/0.9\">",
($pages | page_records[] | select(.source == "")
	| "<url><loc>\($base)/\(.page).html</loc>\(if .modified != "" then "<lastmod>\(.modified)</lastmod>" else "" end)</url>"),
"</urlset>"
