#!/bin/sh
# site/build.sh <content dir> <out dir>
# obsidian vault > one tree per protocol, only notes with `publish: true` (also "true", same as
# quartz explicit-publish). links to anything else become plain text, images only when used.
#   out/http    html: lowdown + page.html (microformats + ARIA, json-ld) + simple.css, the explorer tree
#               (explorer.awk) + footer.html. graph view on /graph.html + under linked notes
#               (graph.js + force-graph, the only js). the whole graph goes into the note graph.md
#   out/gemini  gemtext (lowdown, link texts from gmi.awk), also served by nex + spartan
#   out/gopher  geomyidae menus (.gph) made from the gemtext (gph.awk)
# note, base (bases.awk) + canvas (canvas.jq) embeds are rendered into the page, a base or canvas a
# note uses also gets its own page. mermaid flowcharts > svg w/ graphviz (mermaid.awk, html only)
# `unlisted: true` notes are not in the tree, graph or bases, links to them still work
# built in a hidden dir of <out dir> + copied over the live trees only when everything worked,
# lychee checks the links first
# needs lowdown, awk, jq, lychee, rsync, force-graph ($FORCE_GRAPH = path of force-graph.min.js)
# + graphviz for mermaid
# paths are lowercased, spaces become - (slug in lib.awk)
set -eu
# any failing step of a pipeline fails the build, not just the last one
set -o pipefail
content=$1
out=$2
here=$(cd "$(dirname "$0")" && pwd)
sitename="Dean's amazing site"
force_graph=${FORCE_GRAPH:-$HOME/.guix-home/profile/lib/force-graph/force-graph.min.js}

# vault files, w/o the same ignorePatterns as quartz.config.yaml: vault internals are not content
vault_files() { # more find expression
	find "$content" -type f ! -path '*/.*' ! -path '*/private/*' ! -path '*/templates/*' \
		! -path '*/Plugin data/*' ! -path '*/@Plugin sync data*' "$@"
}

esc() { printf '%s' "$1" | sed 's/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g; s/"/\&quot;/g'; }

# "a,b," as <span class="p-category">
tags_html() {
	[ -n "$1" ] || return 0
	printf '<p>Tags:'
	printf '%s' "$1" | tr ',' '\n' | while IFS= read -r tag; do
		printf ' <span class="p-category">%s</span>' "$(esc "$tag")"
	done
	printf '</p>\n'
}

# lowdown's body > html that is valid + accessible: task list checkboxes are read only, th scope,
# lazy images (they go over tor), tables scroll in their own box, no <ul> inside <p>
fix_body() {
	sed -e 's|<input type="checkbox"|<input type="checkbox" disabled|g' \
		-e 's|<th>|<th scope="col">|g' \
		-e 's|<img |<img loading="lazy" decoding="async" |g' \
		-e 's|<table>|<div class="scroll"><table>|g' \
		-e 's|</table>|</table></div>|g' \
		-e 's|</ul></p>|</ul>|g' \
		-e 's|</ol></p>|</ol>|g'
}

# a graph box + its links, nothing when there are none. data-graph = the page, empty = everything
graph_html() { # slug heading
	awk -v current="$1" -f "$here/lib.awk" -f "$here/graph-list.awk" "$pages" "$work/edges" > "$work/graph-list.html"
	[ -s "$work/graph-list.html" ] || return 0
	printf '<nav class="graph" aria-labelledby="graph-title">\n<h2 id="graph-title">%s</h2>\n' "$2"
	printf '<div data-graph="%s"></div>\n' "$1"
	cat "$work/graph-list.html"
	printf '</nav>\n<script src="/force-graph.js" defer></script>\n<script src="/graph.js" defer></script>\n'
}

# the source file of a /page, + the title of a note
source_of() {
	awk -F"$tab" -v page="$1" '$1 == page { print $2; exit }' "$work/sources"
}
title_of() {
	awk -F"$tab" -v page="$1" '$1 == page { print $3; exit }' "$work/sources"
}

addresses() { # root
	awk -v root="$1" -f "$here/lib.awk" -f "$here/addresses.awk"
}

markdown() { # html|gmi
	if [ "$1" = html ]; then
		lowdown --parse-no-metadata --parse-hilite --parse-no-intraemph -Thtml --html-no-skiphtml --html-no-escapehtml | fix_body
	else
		lowdown --parse-no-metadata --parse-hilite --parse-no-intraemph -Tgemini --gemini-link-noref
	fi
}

# obsidian markdown file > <dir>/body, html or gemtext. more arguments go to prepare.awk
convert_markdown() { # html|gmi file dir-in-the-vault dir [-v name=value...]
	input=$2 srcdir=$3 scratch=$4 format=$1
	shift 4
	: > "$scratch/labels"
	awk -v ext="$format" -v srcdir="$srcdir" -v published="$published" -v assets="$work/assets" \
		-v labels="$scratch/labels" "$@" -f "$here/lib.awk" -f "$here/prepare.awk" "$input" |
		markdown "$format" > "$scratch/body"
	if [ "$format" = gmi ]; then
		awk -v labels="$scratch/labels" -f "$here/gmi.awk" "$scratch/body" > "$scratch/labelled"
		mv "$scratch/labelled" "$scratch/body"
	fi
}

# note > html or gemtext w/ its embeds. a subshell: it calls itself for embedded notes,
# stack = the notes we are inside of
render_note() ( # html|gmi /page stack
	ext=$1 page=$2 stack=$3
	file=$(source_of "$page")
	dir=$(mktemp -d "$work/note.XXXXXX")
	: > "$dir/embeds"
	rel=${file#"$content"/}
	SITE_TITLE=$(title_of "$page")
	export SITE_TITLE
	convert_markdown "$ext" "$file" "$(dirname "$rel")" "$dir" -v refs="$work/refs" -v embeds="$dir/embeds"
	while IFS=$tab read -r number key <&3; do
		render_embed "$ext" "$key" "$page" "$stack" "embed$number" > "$dir/embed$number"
	done 3< "$dir/embeds"
	awk -v dir="$dir" -f "$here/include.awk" "$dir/body"
)

render_embed() ( # html|gmi /page-of-the-embed /page stack unique
	ext=$1 key=$2 page=$3 stack=$4
	case $key in
		*.base) render_base "$ext" "$key" "$page" ;;
		*.canvas) render_canvas "$ext" "$key" "$5" ;;
		*)
			case " $stack " in
				# embeds itself: a link ends it
				*" $key "*)
					if [ "$ext" = html ]; then
						printf '<p><a href="%s.html">%s</a></p>\n' "$key" "$(esc "${key##*/}")"
					else
						printf '=> %s.gmi %s\n' "$key" "${key##*/}"
					fi
					;;
				*)
					[ "$ext" != html ] || echo '<div class="embed">'
					render_note "$ext" "$key" "$stack $key"
					[ "$ext" != html ] || echo '</div>'
					;;
			esac
			;;
	esac
)

render_base() { # html|gmi /base /page-that-shows-it
	awk -v ext="$1" -v this="$3" -f "$here/lib.awk" -f "$here/bases.awk" "$(source_of "$2")" "$pages" "$work/links"
}

render_canvas() ( # html|gmi /canvas unique
	ext=$1 file=$(source_of "$2")
	dir=$(mktemp -d "$work/canvas.XXXXXX")
	: > "$dir/texts"
	rel=${file#"$content"/}
	jq -r '.nodes[]? | select(.type == "text") | .id' "$file" > "$dir/ids"
	# a card has no title of its own
	export SITE_TITLE=
	while IFS= read -r id <&3; do
		jq -r --arg id "$id" '.nodes[] | select(.id == $id) | .text' "$file" > "$dir/card.md"
		convert_markdown "$ext" "$dir/card.md" "$(dirname "$rel")" "$dir" -v card=1
		jq -n --arg id "$id" --rawfile text "$dir/body" '{($id): $text}' >> "$dir/texts"
	done 3< "$dir/ids"
	jq -r '.nodes[]? | select(.type == "file") | .file' "$file" | addresses "" | cut -f 1 |
		awk '/\.(png|jpe?g|webp|gif|svg|avif)$/' >> "$work/assets"
	jq -r --arg ext "$ext" --arg id "arrow-$3" --rawfile published "$published" --rawfile pages "$pages" \
		--slurpfile texts "$dir/texts" -f "$here/canvas.jq" "$file"
)

# schema.org data. uses: title created modified description lang page
json_ld() {
	printf '<script type="application/ld+json">\n'
	jq -n --arg title "$title" --arg created "$created" --arg modified "$modified" \
		--arg description "$description" --arg lang "$lang" --arg url "/$page.html" '
		{"@context": "https://schema.org", "@type": "Article", headline: $title, url: $url,
		 datePublished: $created, dateModified: $modified, description: $description, inLanguage: $lang,
		 author: {"@type": "Person", name: "Dean Lemans", url: "/index.html"}}
		| with_entries(select(.value != ""))' |
		sed 's/</\\u003c/g'
	printf '</script>\n'
}

# the inside of <main> for a note. uses: title created modified description page tags + $work/body.html
note_html() {
	e_title=$(esc "$title")
	byline='By <a class="p-author h-card" href="/index.html">Dean Lemans</a>'
	[ -z "$created" ] || byline="$byline, <time class=\"dt-published\" datetime=\"$created\">$created</time>"
	[ -z "$modified" ] || byline="$byline, updated <time class=\"dt-updated\" datetime=\"$modified\">$modified</time>"
	cat << HTML
<article class="h-entry">
<h1 class="p-name"><a class="u-url" href="/$page.html">$e_title</a></h1>
<p>$byline</p>
$(tags_html "$tags")
$([ -z "$description" ] || echo "<p class=\"p-summary\">$(esc "$description")</p>")
<div class="e-content">
$(cat "$work/body.html")
</div>
</article>
$(if [ "$page" = graph ]; then graph_html "" "All links"; else graph_html "$page" "Linked notes"; fi)
HTML
}

# page.html w/ $parts/{description,jsonld,main}.html. uses: title lang
write_page() { # page
	mkdir -p "$stage/http/$(dirname "$1")"
	awk -v current="$1" -f "$here/lib.awk" -f "$here/explorer.awk" "$pages" > "$parts/explorer.html"
	PAGE_LANG=$lang PAGE_TITLE=$(esc "$title") SITE_NAME=$sitename \
		awk -v dir="$parts" -v template=1 -f "$here/include.awk" "$here/page.html" > "$stage/http/$1.html"
}

# the gemini page + the gopher menu made from it
write_gemini() { # page title body-file
	mkdir -p "$stage/gemini/$(dirname "$1")" "$stage/gopher/$(dirname "$1")"
	{
		printf '# %s\n\n' "$2"
		cat "$3"
	} > "$stage/gemini/$1.gmi"
	awk -f "$here/gph.awk" "$stage/gemini/$1.gmi" > "$stage/gopher/$1.gph"
}

# a build starts empty so deleted notes disappear
mkdir -p "$out"
stage=$(mktemp -d "$out/.build.XXXXXX")
work=$(mktemp -d)
trap 'rm -rf "$stage" "$work"' EXIT
mkdir "$stage/http" "$stage/gemini" "$stage/gopher"
parts=$work/parts
mkdir "$parts"
cp "$here/footer.html" "$parts/footer.html"
tab=$(printf '\t')

# pass 1: every published note, read once (frontmatter.awk says what is in these)
published=$work/published
pages=$work/pages
sep=$(printf '\037')
: > "$work/notes"
: > "$published"
: > "$pages"
: > "$work/sources"
vault_files -name '*.md' -exec awk -v content="$content" -v sep="$sep" -v notes="$work/notes" \
	-v published="$published" -v sources="$work/sources" -v pages="$pages" \
	-f "$here/lib.awk" -f "$here/frontmatter.awk" {} +

[ -s "$published" ] || {
	echo "no note w/ publish: true in $content, site left as it was" >&2
	exit 1
}

# bases + canvases: no frontmatter, they get a page when a published note uses them
vault_files \( -name '*.base' -o -name '*.canvas' \) | addresses "$content/" > "$work/documents"
cut -f 1 "$work/documents" >> "$published"
cat "$work/documents" >> "$work/sources"

twice=$(sort "$published" | uniq -d)
[ -z "$twice" ] || {
	echo "two files w/ the same page address: $twice" >&2
	exit 1
}
sort -f -t "$tab" -k2 -o "$pages" "$pages"

# who links where, before pass 2: the graph + bases need it for every page
: > "$work/links"
while IFS=$sep read -r file page rel title _ <&3; do
	SITE_TITLE=$title awk -v ext=html -v srcdir="$(dirname "$rel")" -v published="$published" \
		-v assets=/dev/null -v links="$work/links" -v from="/$page" -v embeds=/dev/null \
		-f "$here/lib.awk" -f "$here/prepare.awk" "$file" > /dev/null
done 3< "$work/notes"
awk -f "$here/graph-edges.awk" "$pages" "$work/links" > "$work/edges"
jq -n --rawfile pages "$pages" --rawfile edges "$work/edges" '
	def rows: split("\n") | map(select(. != "") | split("\t"));
	{nodes: [$pages | rows[] | {id: .[0], title: .[1]}],
	 links: [$edges | rows[] | {source: .[0], target: .[1]}]}' > "$stage/http/graph.json"
# a file of its own, so browsers keep it. -p: its date only changes w/ the file
cp -p "$here/simple.css" "$stage/http/simple.css"
cp "$here/graph.js" "$stage/http/graph.js"
cp "$force_graph" "$stage/http/force-graph.js"

# mermaid code blocks in $work/body.html > svg
draw_mermaid() { # page
	grep -q 'class="language-mermaid"' "$work/body.html" || return 0
	awk -v dir="$work" -v page="$1" -f "$here/lib.awk" -f "$here/mermaid.awk" "$work/body.html" > "$work/drawn.html"
	mv "$work/drawn.html" "$work/body.html"
}

# pass 2: convert
: > "$work/assets"
: > "$work/refs"
while IFS=$sep read -r file page rel title _ _ tags created modified description _ lang _ <&3; do
	[ -n "$title" ] || title=${rel##*/}
	render_note html "/$page" "/$page" > "$work/body.html"
	draw_mermaid "$page"
	: > "$parts/description.html"
	[ -z "$description" ] || printf '<meta name="description" content="%s">\n' "$(esc "$description")" > "$parts/description.html"
	json_ld > "$parts/jsonld.html"
	note_html > "$parts/main.html"
	write_page "$page"

	render_note gmi "/$page" "/$page" > "$work/body.gmi"
	write_gemini "$page" "$title" "$work/body.gmi"
done 3< "$work/notes"

# the bases + canvases the notes use: no description or json-ld
rm "$parts/description.html" "$parts/jsonld.html"
lang=en
sort -u "$work/refs" | while IFS= read -r key; do
	page=${key#/}
	file=$(source_of "$key")
	title=${file##*/}
	title=${title%.*}
	for ext in html gmi; do
		case $key in
			*.base) render_base "$ext" "$key" "$key" > "$work/document.$ext" ;;
			*.canvas) render_canvas "$ext" "$key" page > "$work/document.$ext" ;;
		esac
	done
	{
		printf '<h1>%s</h1>\n' "$(esc "$title")"
		cat "$work/document.html"
	} > "$parts/main.html"
	write_page "$page"
	write_gemini "$page" "$title" "$work/document.gmi"
done

# the vault has graph.md (title Constellation) for the whole graph, w/o it a page is made
if ! grep -qx /graph "$published"; then
	title="Graph view"
	{
		echo '<h1>Graph view</h1>'
		graph_html "" "All links"
	} > "$parts/main.html"
	write_page graph
fi

# pass 3: the images the notes use. one copy, hard linked into every tree (each server is
# chroot'd in its own). an image that is not in the vault, or 2 w/ the same address, is an error
vault_files \( -iname '*.png' -o -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.webp' \
	-o -iname '*.gif' -o -iname '*.svg' -o -iname '*.avif' \) | addresses "$content/" > "$work/images.map"
sort -u "$work/assets" |
	awk -F"$tab" '
		FILENAME == ARGV[1] { if ($1 in source) twice[$1] = 1; source[$1] = $2; next }
		$0 in twice { print "two images w/ the same address " $0 > "/dev/stderr"; failed = 1; next }
		$0 in source { print $0 "\t" source[$0]; next }
		{ print "missing image " $0 > "/dev/stderr"; failed = 1 }
		END { exit failed }' "$work/images.map" - > "$work/images.used"
while IFS=$tab read -r key file; do
	for tree in http gemini gopher; do
		mkdir -p "$stage/$tree$(dirname "$key")"
	done
	# -p: keeps the date ∴ rsync skips images that did not change
	cp -p "$file" "$stage/http$key"
	ln -f "$stage/http$key" "$stage/gemini$key"
	ln -f "$stage/http$key" "$stage/gopher$key"
done < "$work/images.used"

# every internal link + #anchor of the html, a broken one stops the build
lychee --offline --include-fragments --no-progress --root-dir "$stage/http" "$stage/http"

# live. the three dirs themselves stay (servers chroot into them), old files go after the new are in
rsync -aH --delete-delay --delay-updates "$stage/http" "$stage/gemini" "$stage/gopher" "$out/"
