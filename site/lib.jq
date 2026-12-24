# shared by jq scripts here, needs jq -L site. lib.awk has the same slug, image types + columns
def slug: ascii_downcase | gsub(" "; "-") | gsub("[^a-z0-9._/-]"; "");
def is_image: ascii_downcase | test("\\.(png|jpe?g|webp|gif|svg|avif)$");
def rows: split("\n") | map(select(. != "") | split("\t"));
def page_records:
	("page title path type category tags created modified description id lang source file unlisted author" | split(" ")) as $names
	| rows | map(. as $row | reduce range($names | length) as $i ({}; .[$names[$i]] = ($row[$i] // "")));
# own addresses in html > full ones ∵ feed readers show it elsewhere
def with_full_addresses($base; $url):
	gsub("<script[^>]*></script>\n?"; "")
	| gsub("(?<name> (src|href|poster)=\")/(?!/)"; "\(.name)\($base)/")
	| gsub(" href=\"#"; " href=\"\($url)#");
# also used by build.sh, for pages
def reply_address($email): "mailto:\($email)?subject=\("Re: " + .title | @uri)";
# mine only. made folder pages have no date ∴ not in it. $notes_html = [{"page.html": html}], html = "" when note is empty
def newest_notes($pages; $base; $amount; $notes_html; $email):
	($notes_html | add) as $html |
	[$pages | page_records[]
		| select(.source == "" and .created != "")
		| "\($base)/\(.page).html" as $url
		# /id/ address stays when note gets renamed ∴ readers dont show it as new
		| {page, $url, id: (if .id != "" then "\($base)/id/\(.id).html" else $url end), title, created, modified, description, tags: (.tags | split(",") | map(select(. != "")))}]
	| sort_by(.created) | reverse | .[:$amount]
	| map(.url as $url | .html = ($html[.page + ".html"] // "" | with_full_addresses($base; $url))
		| if .html != "" then .html += "<p><a href=\"\(reply_address($email))\">reply by email</a></p>\n" else . end);
