# same notes as index.xml, as json feed 1.1
include "lib";
{version: "https://jsonfeed.org/version/1.1",
	title: $sitename,
	home_page_url: "\($base)/index.html",
	feed_url: "\($base)/feed.json",
	favicon: "\($base)/icon.png",
	authors: [{name: $author, url: "\($base)/index.html", avatar: "\($base)\($photo)"}],
	items: [newest_notes($pages; $base; $items; $notes_html; $email)[]
		| {id, url, title, date_published: "\(.created)T00:00:00Z"}
			+ (if .description != "" then {summary: .description} else {} end)
			# has to have one of them
			+ (if .html != "" then {content_html: .html} else {content_text: .title} end)
			+ (if .modified != "" then {date_modified: "\(.modified)T00:00:00Z"} else {} end)
			+ (if .tags != [] then {tags} else {} end)]}
