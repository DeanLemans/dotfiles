# all pages > <meta> tags + json-ld of note $page. dcterms = dublin core, zotero reads it
include "lib";
def meta($attribute; $name): select(. != "") | "<meta \($attribute)=\"\($name)\" content=\"\(@html)\">";
def without_empty: with_entries(select(.value != "" and .value != []));
def items($separator): split($separator) | map(select(. != ""));
INDEX($all | page_records[]; .page) as $at
| $at[$page] as $note
| "\($base)/\($page).html" as $url
| ($note.tags | items(",")) as $tags
| ($lang | items(",")) as $languages
| (if $note.source == "" then $author else $note.author end) as $writer
| {"@type": "Person", name: $author, url: "\($base)/index.html"} as $me
| ($page | split("/")) as $folder
| [range(1; $folder | length) | $folder[:.] + ["index"] | join("/") | select(. != $page) | $at[.] // empty] as $above
| ($note.description | meta("name"; "description")),
	"<link rel=\"schema.dcterms\" href=\"http://purl.org/dc/terms/\">",
	($note.title | meta("name"; "dcterms.title")),
	($writer | items(", ")[] | meta("name"; "dcterms.creator")),
	# saved one: day i saved it ≠ day it came out
	(select($note.source == "") | $note.created | meta("name"; "dcterms.issued")),
	($note.modified | meta("name"; "dcterms.modified")),
	($note.description | meta("name"; "dcterms.description")),
	($tags[] | meta("name"; "dcterms.subject")),
	($languages[] | meta("name"; "dcterms.language")),
	($note.source | meta("name"; "dcterms.source")),
	# w/o type its a website
	(select($page != "index") | "article" | meta("property"; "og:type")),
	($note.description | meta("property"; "og:description")),
	"<script type=\"application/ld+json\">",
	({"@context": "https://schema.org", "@graph":
		(if $page == "index" then [
			{"@type": "WebSite", name: $sitename, url: $url, author: $me},
			({"@type": "ProfilePage", url: $url, dateCreated: $note.created, dateModified: $note.modified, inLanguage: $languages,
				mainEntity: ($me + {image: "\($base)\($photo)", description: $bio, sameAs: ($profiles | items(" "))})} | without_empty)
		] else [
			# saved one: no datePublished, like dcterms.issued
			({"@type": "Article", headline: $note.title, url: $url, datePublished: (if $note.source == "" then $note.created else "" end), dateModified: $note.modified,
				description: $note.description, keywords: $tags, inLanguage: $languages, isBasedOn: $note.source,
				author: (if $note.source == "" then $me else [$writer | items(", ")[] | {"@type": "Person", name: .}] end)} | without_empty),
			(select($above != []) | {"@type": "BreadcrumbList", itemListElement: ($above + [$note] | to_entries
				| map({"@type": "ListItem", position: (.key + 1), name: .value.title, item: "\($base)/\(.value.page).html"}))})
		] end)}
		# title w/ </script> in it cant end script
		| tojson | gsub("<"; "\\u003c")),
	"</script>"
