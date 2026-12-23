# same notes as index.xml, as json feed 1.1
include "lib";
{version: "https://jsonfeed.org/version/1.1",
	title: $sitename,
	home_page_url: "\($base)/index.html",
	feed_url: "\($base)/feed.json",
	favicon: "\($base)/icon.png",
	authors: [{name: $author, url: "\($base)/index.html", avatar: "\($base)\($photo)"}],
	items: [newest_notes($pages; $base; $items)[]
		| {id: .url, url, title,
			# has to have text
			content_text: (if .description != "" then .description else .title end),
			date_published: "\(.created)T00:00:00Z"}
			+ (if .modified != "" then {date_modified: "\(.modified)T00:00:00Z"} else {} end)
			+ (if .tags != [] then {tags} else {} end)]}
