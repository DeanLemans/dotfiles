# shared by jq scripts here, needs jq -L site. lib.awk has the same slug, image types + columns
def slug: ascii_downcase | gsub(" "; "-") | gsub("[^a-z0-9._/-]"; "");
def is_image: ascii_downcase | test("\\.(png|jpe?g|webp|gif|svg|avif)$");
def rows: split("\n") | map(select(. != "") | split("\t"));
def page_records:
	("page title path type category tags created modified description id lang source file unlisted author" | split(" ")) as $names
	| rows | map(. as $row | reduce range($names | length) as $i ({}; .[$names[$i]] = ($row[$i] // "")));
# mine only. made folder pages have no date ∴ not in it
def newest_notes($pages; $base; $amount):
	[$pages | page_records[]
		| select(.source == "" and .created != "")
		| {url: "\($base)/\(.page).html", title, created, modified, description, tags: (.tags | split(",") | map(select(. != "")))}]
	| sort_by(.created) | reverse | .[:$amount];
