#!/bin/sh
# site/build.sh [--simple] <content dir> <out dir>
# --simple = no link check + serves html on http://localhost:8000 (python3)
# obsidian vault > out/http, out/gemini (also nex + spartan), out/gopher. only notes w/ `publish: true`
# /note: frontmatter.awk > prepare.awk > lowdown > include.awk (embeds) > page_html > publish
# needs lowdown, wak, jq, lychee, rsync, graphviz, force-graph ($FORCE_GRAPH = path of its min.js)
set -eu
set -o pipefail
here=$(cd "$(dirname "$0")" && pwd)

sitename="Dean's amazing site"
author="Dean Lemans"
# feeds need 1 full address, site has many. onion ∵ tor is all visitor needs
onion=$(sed -n 's/^onionAddress *= *"\([^"]*\)".*/\1/p' "$here/../home/.chezmoidata.toml")
base_url=http://$onion
rss_items=25
force_graph=${FORCE_GRAPH:-$HOME/.guix-home/profile/lib/force-graph/force-graph.min.js}
# same ignorePatterns as quartz.config.yaml
vault_files() { # more find expression
	find "$content" -type f ! -path '*/.*' ! -path '*/private/*' ! -path '*/templates/*' \
		! -path '*/Plugin data/*' ! -path '*/@Plugin sync data*' "$@"
}

fail() {
	echo "$1" >&2
	exit 1
}

[ -n "$onion" ] || fail "no onionAddress in .chezmoidata.toml"
simple=
if [ "${1:-}" = --simple ]; then
	simple=1
	shift
fi
content=$1
out=$2
tab=$(printf '\t')

# copied over live trees at end ∴ failed build changes ∅ + deleted notes disappear
mkdir -p "$out"
stage=$(mktemp -d "$out/.build.XXXXXX")
work=$(mktemp -d)
trap 'rm -rf "$stage" "$work"' EXIT
mkdir "$stage/http" "$stage/gemini" "$stage/gopher"
# fill @marks@ of theme/page.html
parts=$work/parts
# fields: see frontmatter.awk. all = every page, pages = listed ones
all=$work/all
pages=$work/pages.tsv
# links = from TAB to
: > "$work/links"
: > "$work/assets"
: > "$work/refs"

### helpers

run() { # script [awk arguments]
	script=$1
	shift
	wak -f "$here/lib.awk" -f "$here/$script.awk" "$@"
}

esc() { printf '%s' "$1" | sed 's/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g; s/"/\&quot;/g'; }

field() { # /page number-of-the-field
	wak -F"$tab" -v page="${1#/}" -v number="$2" '$1 == page { print $number; exit }' "$all"
}

tree() { # explorer|folder|breadcrumbs page [html|gmi]
	run tree -v show="$1" -v current="$2" -v ext="${3:-html}" "$pages"
}

prepare() { # html|gmi file title [awk arguments]
	ext=$1 input=$2 SITE_TITLE=$3
	export SITE_TITLE
	shift 3
	run prepare -v ext="$ext" -v published="$all" "$@" "$input"
}

### markdown, bases + canvases > html or gemtext

convert() ( # html|gmi file title vault-dir scratch-dir [awk arguments]
	format=$1 file=$2 name=$3 srcdir=$4 scratch=$5
	shift 5
	: > "$scratch/labels"
	prepare "$format" "$file" "$name" -v srcdir="$srcdir" -v assets="$work/assets" -v labels="$scratch/labels" "$@" \
		> "$scratch/prepared"
	set -- --parse-no-metadata --parse-hilite --parse-no-intraemph "$scratch/prepared"
	if [ "$format" = html ]; then
		lowdown -Thtml --html-no-skiphtml --html-no-escapehtml "$@" | sed -f "$here/html.sed"
	else
		lowdown -Tgemini --gemini-link-noref "$@" | run gmi -v labels="$scratch/labels"
	fi
)

# subshell ∵ calls itself for embeds. stack = notes we are inside of
render_note() ( # html|gmi /page stack
	ext=$1 page=$2 stack=$3
	file=$(field "$page" 13)
	[ -n "$file" ] || fail "embed of $page, a made folder page: publish its index.md"
	dir=$(mktemp -d "$work/note.XXXXXX")
	: > "$dir/embeds"
	convert "$ext" "$file" "$(field "$page" 2)" "$(dirname "${file#"$content"/}")" "$dir" \
		-v refs="$work/refs" -v embeds="$dir/embeds" > "$dir/body"
	while IFS=$tab read -r number key <&3; do
		render_embed "$ext" "$key" "$page" "$stack" "embed$number" > "$dir/embed$number"
	done 3< "$dir/embeds"
	run include -v dir="$dir" "$dir/body"
)

render_embed() ( # html|gmi /page-of-the-embed /page stack unique
	ext=$1 key=$2 page=$3 stack=$4
	case $key in
		*.base) run bases -v ext="$ext" -v this="$page" "$(field "$key" 13)" "$pages" "$work/links" ;;
		*.canvas) render_canvas "$ext" "$key" "$5" ;;
		*)
			case "$ext $stack " in
				# embeds itself: link ends it
				"html "*" $key "*) printf '<p><a href="%s.html">%s</a></p>\n' "$key" "$(esc "${key##*/}")" ;;
				"gmi "*" $key "*) printf '=> %s.gmi %s\n' "$key" "${key##*/}" ;;
				html*)
					echo '<div class="embed">'
					render_note html "$key" "$stack $key"
					echo '</div>'
					;;
				*) render_note gmi "$key" "$stack $key" ;;
			esac
			;;
	esac
)

render_canvas() ( # html|gmi /canvas unique
	ext=$1 file=$(field "$2" 13)
	dir=$(mktemp -d "$work/canvas.XXXXXX")
	: > "$dir/texts"
	jq -r '.nodes[]? | select(.type == "text") | .id' "$file" > "$dir/ids"
	while IFS= read -r id <&3; do
		jq -r --arg id "$id" '.nodes[] | select(.id == $id) | .text' "$file" > "$dir/card.md"
		# card has no title
		convert "$ext" "$dir/card.md" "" "$(dirname "${file#"$content"/}")" "$dir" -v card=1 > "$dir/body"
		jq -n --arg id "$id" --rawfile text "$dir/body" '{($id): $text}' >> "$dir/texts"
	done 3< "$dir/ids"
	jq -r '.nodes[]? | select(.type == "file") | .file' "$file" | run addresses | cut -f 1 |
		wak '/\.(png|jpe?g|webp|gif|svg|avif)$/' >> "$work/assets"
	jq -r --arg ext "$ext" --arg id "arrow-$3" --rawfile published "$all" --rawfile pages "$pages" \
		--slurpfile texts "$dir/texts" -f "$here/canvas.jq" "$file"
)

# html > html, over whole page. order matters
page_html() {
	run callouts |
		run mermaid -v dir="$work" -v page="$page" |
		run footnotes |
		run zoom
}

### the parts of a page. these use the fields of the page the loop below is at

# https://www.site.org/page > site.org, book title stays as is
source_name() { printf '%s\n' "$source" | sed 's|^https\{0,1\}://\(www\.\)\{0,1\}\([^/?#]*\).*|\2|'; }

tags_html() {
	[ -n "$tags" ] || return 0
	printf '<p>Tags:'
	printf '%s' "$tags" | tr ',' '\n' | while IFS= read -r tag; do
		printf ' <span class="p-category">%s</span>' "$(esc "$tag")"
	done
	printf '</p>\n'
}

# source = someone else wrote it
byline() {
	case $source in
		'') printf 'By <a class="p-author h-card" href="/index.html">%s</a>' "$author" ;;
		http://* | https://*) printf 'From <cite><a class="u-repost-of" href="%s">%s</a></cite>' "$(esc "$source")" "$(esc "$(source_name)")" ;;
		*) printf 'From <cite>%s</cite>' "$(esc "$source")" ;;
	esac
	[ -z "$created" ] || printf ', <time class="dt-published" datetime="%s">%s</time>' "$created" "$created"
	[ -z "$modified" ] || printf ', updated <time class="dt-updated" datetime="%s">%s</time>' "$modified" "$modified"
}

json_ld() {
	printf '<script type="application/ld+json">\n'
	jq -n --arg title "$title" --arg created "$created" --arg modified "$modified" \
		--arg description "$description" --arg lang "$lang" --arg url "$base_url/$page.html" --arg home "$base_url/index.html" \
		--arg source "$source" --arg author "$author" '
		{"@context": "https://schema.org", "@type": "Article", headline: $title, url: $url,
		 datePublished: $created, dateModified: $modified, description: $description, inLanguage: $lang,
		 isBasedOn: $source,
		 author: (if $source == "" then {"@type": "Person", name: $author, url: $home} else "" end)}
		| with_entries(select(.value != ""))' |
		sed 's/</\\u003c/g'
	printf '</script>\n'
}

# data-graph: page, empty = everything
graph_html() { # page heading
	list=$(run graph-list -v current="$1" "$pages" "$work/edges")
	[ -n "$list" ] || return 0
	cat << HTML
<nav class="graph" aria-labelledby="graph-title">
<h2 id="graph-title">$2</h2>
<div data-graph="$1"></div>
$list
</nav>
<script src="/graph.js" defer></script>
HTML
}

side_html() { # contents
	graph=$(graph_html "$page" "Linked notes")
	[ -n "$1$graph" ] || return 0
	echo '<div class="side">'
	[ -z "$1" ] || printf '<nav class="toc-side" aria-label="Table of contents">\n<h2>Table of contents</h2>\n%s\n</nav>\n' "$1"
	printf '%s\n</div>\n' "$graph"
}

### the kinds of pages: each writes $work/page.html (the inside of <main>), $work/page.gmi + its $parts

note_page() {
	render_note html "/$page" "/$page" | page_html > "$work/body.html"
	toc=$(run toc "$work/body.html")
	cat > "$work/page.html" << HTML
<article class="h-entry">
$(tree breadcrumbs "$page")
<h1 class="p-name"><a class="u-url" href="/$page.html">$(esc "$title")</a></h1>
<p>$(byline)</p>
$(tags_html)
$([ -z "$description" ] || echo "<p class=\"p-summary\">$(esc "$description")</p>")
$([ -z "$toc" ] || printf '<nav class="toc-top" aria-label="Table of contents"><details><summary>Table of contents</summary>\n%s\n</details></nav>\n' "$toc")
<div class="e-content">
$(cat "$work/body.html")
</div>
</article>
$(tree folder "$page")
$(if [ "$page" = graph ]; then graph_html "" "All links"; else side_html "$toc"; fi)
HTML
	[ -z "$description" ] || printf '<meta name="description" content="%s">\n' "$(esc "$description")" > "$parts/description.html"
	json_ld > "$parts/jsonld.html"
	# not mine ∴ cant license it
	[ -z "$source" ] || grep -v 'rel="license"' "$here/theme/footer.html" > "$parts/footer.html"
	{
		case $source in
			'') ;;
			http://* | https://*) printf '=> %s From %s\n\n' "$source" "$(source_name)" ;;
			*) printf 'From %s\n\n' "$source" ;;
		esac
		render_note gmi "/$page" "/$page"
		tree folder "$page" gmi
	} > "$work/page.gmi"
}

# html on stdin
plain_page() {
	tree breadcrumbs "$page"
	printf '<h1>%s</h1>\n' "$(esc "$title")"
	cat
}

folder_page() {
	tree folder "$page" | plain_page > "$work/page.html"
	tree folder "$page" gmi > "$work/page.gmi"
}

document_page() {
	render_embed html "/$page" "/$page" "" page | page_html | plain_page > "$work/page.html"
	render_embed gmi "/$page" "/$page" "" page > "$work/page.gmi"
}

publish() {
	mkdir -p "$stage/http/$(dirname "$page")" "$stage/gemini/$(dirname "$page")" "$stage/gopher/$(dirname "$page")"
	mv "$work/page.html" "$parts/main.html"
	tree explorer "$page" > "$parts/explorer.html"
	PAGE_LANG=$lang PAGE_TITLE=$(esc "$title") SITE_NAME=$sitename PAGE_URL=$base_url/$page.html \
		run include -v dir="$parts" -v template=1 "$here/theme/page.html" > "$stage/http/$page.html"
	[ -e "$work/page.gmi" ] || return 0
	{
		printf '# %s\n\n' "$title"
		cat "$work/page.gmi"
	} > "$stage/gemini/$page.gmi"
	run gph "$stage/gemini/$page.gmi" > "$stage/gopher/$page.gph"
}

### 1. the lists of pages

vault_files -name '*.md' -exec wak -v content="$content" -f "$here/lib.awk" -f "$here/frontmatter.awk" {} + > "$all"
[ -s "$all" ] || fail "no note w/ publish: true in $content, site left as it was"
wak -F"$tab" '!$14' "$all" | cut -f 1-10 > "$pages"
run folders "$all" "$pages" > "$work/folders"
cat "$work/folders" >> "$pages"
cat "$work/folders" >> "$all"
vault_files \( -name '*.base' -o -name '*.canvas' \) | run addresses -v root="$content/" |
	wak -F"$tab" '{ title = $2; sub(/.*\//, "", title); sub(/\.[^.]*$/, "", title)
		printf "%s\t%s\t\t\t\t\t\t\t\t\t\t\t%s\t1\n", substr($1, 2), title, $2 }' >> "$all"
twice=$(cut -f 1 "$all" | sort | uniq -d)
[ -z "$twice" ] || fail "two files w/ the same page address: $twice"
sort -f -t "$tab" -k2 -o "$pages" "$pages"
# read joins empty fields split by tabs
sep=$(printf '\037')
tr '\t' "$sep" < "$all" > "$work/loop"

### 2. who links where, before the pages: graph + bases need it for every page

while IFS=$sep read -r page title path _ _ _ _ _ _ _ _ _ file _ <&3; do
	case $file in *.md) ;; *) continue ;; esac
	prepare html "$file" "$title" -v srcdir="$(dirname "$path")" -v assets=/dev/null \
		-v links="$work/links" -v from="/$page" -v embeds=/dev/null > /dev/null
done 3< "$work/loop"
# once /pair, only listed pages
wak -F"$tab" 'FILENAME == ARGV[1] { listed["/" $1] = 1; next }
	$1 != $2 && ($1 in listed) && ($2 in listed) && !seen[$1, $2]++ { print substr($1, 2) "\t" substr($2, 2) }' \
	"$pages" "$work/links" > "$work/edges"

### 3. the pages. notes come before the bases + canvases they use

while IFS=$sep read -r page title path _ _ tags created modified description _ lang source file _ <&3; do
	lang=${lang:-en}
	rm -rf "$parts" "$work/page.gmi"
	mkdir "$parts"
	cp "$here/theme/footer.html" "$parts/footer.html"
	case $file in
		*.md) note_page ;;
		'') folder_page ;;
		*)
			grep -qxF "/$page" "$work/refs" || continue
			document_page
			;;
	esac
	publish
done 3< "$work/loop"

# quark sends it for every missing page (quark-404.patch). 404.md in vault replaces it
if [ -z "$(field 404 1)" ]; then
	page=404 title="Page not found" lang=en
	rm -rf "$parts" "$work/page.gmi"
	mkdir "$parts"
	cp "$here/theme/footer.html" "$parts/footer.html"
	echo '<p>nothing at this address. try the file explorer or the <a href="/index.html">front page</a></p>' |
		plain_page > "$work/page.html"
	publish
fi

### 4. everything that is not a page

for file in index.xml sitemap.xml graph.json; do
	# C ∵ rss wants english day + month names
	LC_ALL=C jq -nr --rawfile pages "$pages" --rawfile edges "$work/edges" --arg base "$base_url" \
		--arg sitename "$sitename" --argjson items "$rss_items" -f "$here/$file.jq" > "$stage/http/$file"
done
printf 'User-agent: *\nAllow: /\nSitemap: %s/sitemap.xml\n' "$base_url" > "$stage/http/robots.txt"
cp "$here/theme/simple.css" "$here/theme/site.css" "$here/theme/icon.png" "$here/theme/graph.js" "$stage/http/"
cp "$force_graph" "$stage/http/force-graph.js"

# hard linked ∵ each server is chrooted in own tree
vault_files | run addresses -v root="$content/" > "$work/files"
sort -u "$work/assets" |
	wak -F"$tab" '
		FILENAME == ARGV[1] { if ($1 in source) twice[$1] = 1; source[$1] = $2; next }
		$0 in twice { print "two images w/ the same address " $0 > "/dev/stderr"; failed = 1; next }
		$0 in source { print $0 "\t" source[$0]; next }
		{ print "missing image " $0 > "/dev/stderr"; failed = 1 }
		END { exit failed }' "$work/files" - > "$work/images"
while IFS=$tab read -r key file; do
	for tree in http gemini gopher; do
		mkdir -p "$stage/$tree$(dirname "$key")"
	done
	cp "$file" "$stage/http$key"
	ln -f "$stage/http$key" "$stage/gemini$key"
	ln -f "$stage/http$key" "$stage/gopher$key"
done < "$work/images"

### 5. check + go live

[ -n "$simple" ] || lychee --offline --include-fragments --no-progress --root-dir "$stage/http" "$stage/http"

# servers chroot into the 3 dirs ∴ they stay. --checksum + no times ∴ unchanged files stay cached in browsers
rsync -aH --no-times --checksum --delete-delay --delay-updates "$stage/http" "$stage/gemini" "$stage/gopher" "$out/"

[ -n "$simple" ] || exit 0
# exec skips trap
rm -rf "$stage" "$work"
exec python3 -m http.server --bind 127.0.0.1 --directory "$out/http" 8000
