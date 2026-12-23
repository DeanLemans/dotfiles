# pages.tsv + texts of my notes (text.awk) > {"/page.html": tags, description + text} for theme/search.js
# w/o saved ones ∵ they are 2/3 of all text
include "lib";
def unescape: {lt: "<", gt: ">", quot: "\"", amp: "&"} as $named
	| gsub("&(?<name>#[0-9]+|lt|gt|quot|amp);"; $named[.name] // ([.name[1:] | tonumber] | implode));
($texts | rows | map({(first): last}) | add) as $text
| [$pages | page_records[] | "/\(.page).html" as $address | select($text[$address])
	| {($address): "\(.tags | gsub(","; " "))\(.description) \($text[$address] | unescape)"}]
| add
