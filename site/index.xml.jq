# pages.tsv > rss of newest notes. made folder pages have no date ∴ not in it
[$pages | split("\n")[] | select(. != "") | split("\t")
	| {url: "\($base)/\(.[0]).html", title: .[1], created: .[6], description: .[8]}
	| select(.created != "")]
| sort_by(.created) | reverse | .[:$items]
| "<?xml version=\"1.0\" encoding=\"UTF-8\"?>
<rss version=\"2.0\" xmlns:atom=\"http://www.w3.org/2005/Atom\">
<channel>
<title>\($sitename | @html)</title>
<link>\($base)/index.html</link>
<atom:link rel=\"self\" type=\"application/rss+xml\" href=\"\($base)/index.xml\"/>
<description>newest notes on \($sitename | @html)</description>",
(.[] | "<item>
<title>\(.title | @html)</title>
<link>\(.url)</link>
<guid>\(.url)</guid>
<pubDate>\(.created | strptime("%Y-%m-%d") | mktime | strftime("%a, %d %b %Y 00:00:00 +0000"))</pubDate>",
	(select(.description != "") | "<description>\(.description | @html)</description>"),
	"</item>"),
"</channel>
</rss>"
