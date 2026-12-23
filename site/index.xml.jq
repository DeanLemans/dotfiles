# pages.tsv > rss of my newest notes
include "lib";
newest_notes($pages; $base; $items)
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
	(.tags[] | "<category>\(@html)</category>"),
	"</item>"),
"</channel>
</rss>"
