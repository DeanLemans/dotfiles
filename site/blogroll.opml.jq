# blogroll note > opml, to import in feed readers: http://opml.org/spec2.opml
# only lines like - [name](site) ([feed](address)), nothing to subscribe to in others. ∅ w/o any
[$note | split("\n")[]
	| capture("^[-*] \\[(?<name>.*?)\\]\\((?<site>[^)]+)\\) \\(\\[feed\\]\\((?<feed>[^)]+)\\)\\)")
	# \| in tables
	| .name |= gsub("\\\\(?<sign>.)"; .sign)]
| select(. != [])
| "<?xml version=\"1.0\" encoding=\"UTF-8\"?>
<opml version=\"2.0\">
<head><title>blogroll of \($author | @html)</title></head>
<body>",
(.[] | "<outline type=\"rss\" text=\"\(.name | @html)\" title=\"\(.name | @html)\" xmlUrl=\"\(.feed | @html)\" htmlUrl=\"\(.site | @html)\"/>"),
"</body>
</opml>"
