# pages.tsv > atom feed of my newest notes: https://www.rfc-editor.org/rfc/rfc4287
include "lib";
def time: "\(.)T00:00:00Z";
# has to be there
def updated: if .modified != "" then .modified else .created end;
[newest_notes($pages; $base; $items; $notes_html; $email)[]] as $notes
| "<?xml version=\"1.0\" encoding=\"UTF-8\"?>
<feed xmlns=\"http://www.w3.org/2005/Atom\">
<title>\($sitename | @html)</title>
<id>\($base)/index.xml</id>
<link rel=\"self\" type=\"application/atom+xml\" href=\"\($base)/index.xml\"/>
<link rel=\"alternate\" type=\"text/html\" href=\"\($base)/index.html\"/>
<updated>\([$notes[] | updated] | max | time)</updated>
<author><name>\($author | @html)</name><uri>\($base)/index.html</uri></author>
<icon>\($base)/icon.png</icon>",
# websub, off: see new_page in build.sh
# "<link rel=\"hub\" href=\"https://pubsubhubbub.superfeedr.com/\"/>",
($notes[] | "<entry>
<title>\(.title | @html)</title>
<id>\(.id)</id>
<link rel=\"alternate\" type=\"text/html\" href=\"\(.url)\"/>
<published>\(.created | time)</published>
<updated>\(updated | time)</updated>",
	(select(.description != "") | "<summary>\(.description | @html)</summary>"),
	(select(.html != "") | "<content type=\"html\">\(.html | @html)</content>"),
	(.tags[] | "<category term=\"\(@html)\"/>"),
	"</entry>"),
"</feed>"
