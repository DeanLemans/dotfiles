#!/bin/sh
# site/build.sh [--simple] <content dir> <out dir>
# --simple = no link check + serves html on http://localhost:8000 (python3)
# obsidian vault > out/http, out/gemini (also nex + spartan), out/gopher. only notes w/ `publish: true`
# /note: frontmatter.awk > prepare.awk > lowdown > include.awk (embeds) > page_html > publish
# needs gzip, lowdown, wak, jq, lychee, rsync, quickjs, vips, force-graph ($FORCE_GRAPH = path of its min.js), pele ($PELE = path of its global.js)
set -eu
set -o pipefail
# 2.5, dutch system prints 2,5
export LC_NUMERIC=C
here=$(cd "$(dirname "$0")" && pwd)

sitename="Dean's amazing site"
author="Dean Lemans"
# who i am for other programs: h-card on front page, json-ld, json feed
bio="passionate about computers, plants, and open source"
photo=/static_files/deanpfp.jpg.webp
# same as in key.asc
email=deanlemans@mailbox.org
profiles="https://github.com/DeanLemans https://codeberg.org/DeanLemans"
# feeds need 1 full address, site has many. onion ∵ tor is all visitor needs
onion=$(sed -n 's/^onionAddress *= *"\([^"]*\)".*/\1/p' "$here/../home/.chezmoidata.toml")
base_url=http://$onion
feed_items=25
# on front page
latest_notes=5
# note w/ my blogroll, page.html links to it too
blogroll=02-digital_garden/personal_sites
# pages made at same time
jobs=$(nproc)
max_image_width=1600
# smaller images, named after what is in original ∴ only new ones are made
image_cache=${XDG_CACHE_HOME:-$HOME/.cache}/site-images
force_graph=${FORCE_GRAPH:-$HOME/.guix-home/profile/lib/force-graph/force-graph.min.js}
pele=${PELE:-$HOME/.guix-home/profile/lib/pele/pele.global.js}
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
mkdir -p "$image_cache"
# files of page being made, $job/parts fill @marks@ of theme/page.html. each parallel job has own
job=$work
# columns: see lib.awk. all = every page, pages = listed ones
all=$work/all
pages=$work/pages.tsv
sed "s|@onion@|$onion|" "$here/theme/footer.html" > "$work/footer.html"

### helpers

run_awk() { # script [awk arguments]
	script=$1
	shift
	wak -f "$here/lib.awk" -f "$here/$script.awk" "$@"
}

esc() {
	case $1 in
		*[\&\<\>\"]*) printf '%s' "$1" | sed 's/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g; s/"/\&quot;/g' ;;
		# most have none, sed for each is slow
		*) printf '%s' "$1" ;;
	esac
}

page_field() { # /page column
	run_awk page-field -v page="${1#/}" -v column="$2" "$all"
}

# separator is not a tab ∵ read joins empty fields split by tabs
sep=$(printf '\037')
# same order as lib.awk, _ = not used here
read_page_record() {
	IFS=$sep read -r page title path _ _ tags created modified description id lang source file _ note_author
}

tree() { # explorer|folder|breadcrumbs page [html|gmi]
	# only index of folder lists it
	case $1/$2 in folder/*/index) ;; folder/*) return ;; esac
	run_awk tree -v show="$1" -v current="$2" -v ext="${3:-html}" -v author="$author" "$pages"
}

prepare() { # html|gmi file title [awk arguments]
	ext=$1 input=$2 SITE_TITLE=$3
	export SITE_TITLE
	shift 3
	run_awk prepare -v ext="$ext" -v published="$all" "$@" "$input"
}

# paths on stdin
make_dirs() {
	sed 's|[^/]*$||' | sort -u | while IFS= read -r dir; do
		mkdir -p "$stage/http/$dir" "$stage/gemini/$dir" "$stage/gopher/$dir"
	done
}

in_parallel() { # function, does pages in $job/list
	pids= failed=
	for job in "$work"/job.*; do
		"$1" &
		pids="$pids $!"
	done
	job=$work
	for pid in $pids; do wait "$pid" || failed=1; done
	[ -z "$failed" ] || exit 1
}

### markdown, bases + canvases > html or gemtext

convert_markdown() ( # html|gmi file title vault-dir scratch-dir [awk arguments]
	format=$1 file=$2 name=$3 srcdir=$4 scratch=$5
	shift 5
	: > "$scratch/labels"
	prepare "$format" "$file" "$name" -v srcdir="$srcdir" -v assets="$job/assets" -v labels="$scratch/labels" "$@" \
		> "$scratch/prepared"
	set -- --parse-no-metadata --parse-hilite --parse-no-intraemph "$scratch/prepared"
	if [ "$format" = html ]; then
		lowdown -Thtml --html-no-skiphtml --html-no-escapehtml "$@" | sed -f "$here/html.sed"
	else
		lowdown -Tgemini --gemini-link-noref "$@" | run_awk gmi -v labels="$scratch/labels"
	fi
)

# subshell ∵ calls itself for embeds. stack = notes we are inside of
render_note() ( # html|gmi /page stack
	ext=$1 page=$2 stack=$3
	file=$(page_field "$page" file)
	[ -n "$file" ] || fail "embed of $page, a made folder page: publish its index.md"
	dir=$(mktemp -d "$work/note.XXXXXX")
	: > "$dir/embeds"
	convert_markdown "$ext" "$file" "$(page_field "$page" title)" "$(dirname "${file#"$content"/}")" "$dir" \
		-v embeds="$dir/embeds" > "$dir/body"
	while IFS=$tab read -r number key <&3; do
		render_embed "$ext" "$key" "$page" "$stack" "embed$number" > "$dir/embed$number"
	done 3< "$dir/embeds"
	run_awk include -v dir="$dir" "$dir/body"
)

render_embed() ( # html|gmi /page-of-the-embed /page stack unique
	ext=$1 key=$2 page=$3 stack=$4
	case $key in
		*.base) run_awk bases -v ext="$ext" -v this="$page" -v vault="$work/vault" -v assets="$job/assets" "$(page_field "$key" file)" "$work/notes" "$work/links" "$work/properties" ;;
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
	ext=$1 file=$(page_field "$2" file)
	dir=$(mktemp -d "$work/canvas.XXXXXX")
	: > "$dir/texts"
	jq -r '.nodes[]? | select(.type == "text") | .id' "$file" > "$dir/ids"
	while IFS= read -r id <&3; do
		jq -r --arg id "$id" '.nodes[] | select(.id == $id) | .text' "$file" > "$dir/card.md"
		# card has no title
		convert_markdown "$ext" "$dir/card.md" "" "$(dirname "${file#"$content"/}")" "$dir" -v card=1 > "$dir/body"
		jq -n --arg id "$id" --rawfile text "$dir/body" '{($id): $text}' >> "$dir/texts"
	done 3< "$dir/ids"
	jq -r -L "$here" 'include "lib"; .nodes[]? | select(.type == "file") | .file | select(is_image) | "/" + slug' "$file" >> "$job/assets"
	jq -r -L "$here" --arg ext "$ext" --arg id "arrow-$3" --rawfile published "$all" --rawfile pages "$pages" \
		--slurpfile texts "$dir/texts" -f "$here/canvas.jq" "$file"
	[ "$ext" = gmi ] || printf '<script src="/canvas.js?v=%s" defer></script>\n' "$version"
)

# html > html, over whole page. order matters
page_html() {
	feed_html | add_popups
}
# feed readers have no popups
feed_html() {
	run_awk callouts |
		qjs --std "$here/mermaid.js" "$pele" "$page" |
		run_awk code
}
add_popups() { run_awk footnotes | run_awk zoom; }

### parts of a page. use fields of page that loop below is at

# https://www.site.org/page > site.org, book title stays as is
source_name() { printf '%s\n' "$source" | sed 's|^https\{0,1\}://\(www\.\)\{0,1\}\([^/?#]*\).*|\2|'; }

# fold-out w/ frontmatter. own notes w/o description + author, both are right next to it
properties_html() {
	[ -n "$id$created$modified$tags$source$note_author" ] || return 0
	printf '<details class="properties"><summary>Properties</summary>\n<dl>\n'
	[ -z "$source" ] || property description "$(esc "$description")"
	property author "$(esc "$note_author")"
	property created "${created:+<time class=\"dt-published\">$created</time>}"
	property modified "${modified:+<time class=\"dt-updated\">$modified</time>}"
	property tags "$(run_awk tags -v show=links -v tags="$tags" "$work/tags")"
	case $source in
		http://* | https://*) property source "<a href=\"$(esc "$source")\">$(esc "$source")</a>" ;;
		*) property source "$(esc "$source")" ;;
	esac
	# copy.js shows buttons
	[ -z "$id" ] || property id "$(printf '<code>%s</code> <button type="button" class="copy" data-copy="/id/%s.html" hidden>copy UID</button>' "$(esc "$id")" "$(esc "$id")")"
	permalink=/$page.html
	[ -z "$id" ] || permalink=/id/$id.html
	property link "<a class=\"u-uid\" href=\"$permalink\">permalink</a> <button type=\"button\" class=\"copy\" data-copy=\"$permalink\" hidden>copy permalink</button>"
	printf '</dl>\n</details>\n'
}
property() { [ -z "$2" ] || printf '<div><dt>%s</dt><dd>%s</dd></div>\n' "$1" "$2"; }

# source = someone else wrote it
byline() {
	[ "$page" != index ] || {
		profile_html
		return
	}
	case $source in
		'') printf 'By <a class="p-author h-card" href="/index.html">%s</a>' "$author" ;;
		*)
			printf 'From <cite class="u-repost-of h-cite"><data class="p-name" value="%s"></data>' "$(esc "$title")"
			[ -z "$note_author" ] || printf '<data class="p-author" value="%s"></data>' "$(esc "$note_author")"
			case $source in
				http://* | https://*) printf '<a class="u-url p-publication" href="%s">%s</a></cite>' "$(esc "$source")" "$(esc "$(source_name)")" ;;
				*) printf '<span class="p-publication">%s</span></cite>' "$(esc "$source")" ;;
			esac
			;;
	esac
}

# only for other programs ∴ hidden, too much under title of front page
profile_html() {
	printf '<span class="p-author h-card">By <a class="p-name u-url u-uid" rel="me" href="/index.html">%s</a>, <span class="p-note">%s</span><data class="u-photo" value="%s"></data>' "$author" "$bio" "$photo"
	for profile in $profiles; do
		printf ' · <a class="u-url" rel="me" href="%s">%s</a>' "$profile" "${profile#https://}"
	done
	printf ' · <a class="u-email" rel="me" href="mailto:%s">%s</a>' "$email" "$email"
	printf ' · <a class="u-key" href="/key.asc">PGP key</a></span>'
}

# picture other sites show w/ link: title on my trees. same cache as other images
share_image() {
	size=60
	[ "${#title}" -le 60 ] || size=44
	text="<span foreground=\"#dcdcdc\">$(esc "$title")</span>
<span foreground=\"#0e9ec1\" size=\"50%\">$(esc "$sitename")</span>"
	card=$image_cache/share-$(printf '%s %s' "$size" "$text" | cat - "$here/theme/share.png" | cksum | tr ' ' -).jpg
	if [ ! -e "$card" ]; then
		vips text "$job/title.png" "$text" --font "sans bold $size" --width 1040 --rgba
		# x * .3 + 23: darker ∴ text stands out
		vips linear "$here/theme/share.png" "$job/dark.png" .3 23
		vips composite2 "$job/dark.png" "$job/title.png" "$job/card.jpg[Q=80,keep=none]" over --x 80 --y 90
		mv "$job/card.jpg" "$card"
	fi
	share=/share/$page.jpg
	mkdir -p "$stage/http${share%/*}"
	cp "$card" "$stage/http$share"
}

head_html() {
	jq -nr -L "$here" --rawfile all "$all" --arg page "$page" --arg lang "$lang" --arg base "$base_url" --arg sitename "$sitename" \
		--arg author "$author" --arg bio "$bio" --arg photo "$photo" --arg profiles "$profiles" -f "$here/head.html.jq"
}

# data-graph: page, empty = everything
graph_html() { # page
	printf '<div class="graph"><div data-graph="%s"></div></div>\n<script src="/graph.js?v=%s" defer></script>\n' "$1" "$version"
}

### kinds of pages: each writes $job/page.html (inside of <main>), $job/page.gmi + its $parts

note_page() {
	render_note html "/$page" "/$page" | feed_html > "$job/feed.html"
	add_popups < "$job/feed.html" > "$job/body.html"
	if [ -z "$source" ]; then
		run_awk text -v page="$page" "$job/body.html" >> "$job/texts"
		feed=$work/feed/$page.html
		mkdir -p "${feed%/*}"
		mv "$job/feed.html" "$feed"
	fi
	toc=$(run_awk toc "$job/body.html")
	tasks=$(run_awk tasks "$job/body.html")
	current=$page linked_title="Linked notes"
	[ "$page" != graph ] || current="" linked_title="All links"
	# right column: contents, else linked notes
	linked_class="linked side"
	[ -z "$toc" ] && [ "$page" != graph ] || linked_class=linked
	linked=$(run_awk graph-list -v current="$current" "$pages" "$work/edges")
	# not inside text below ∵ there a failure doesnt stop build
	breadcrumbs=$(tree breadcrumbs "$page")
	folder=$(tree folder "$page")
	latest=
	[ "$page" != index ] || latest=$(run_awk latest -v ext=html -v author="$author" -v amount="$latest_notes" "$work/notes")
	# lists of notes + saved ones have nothing of mine to reply to
	reply=
	[ -n "$source" ] || case $page in
		index | */index | graph) ;;
		*) reply=$(jq -nr -L "$here" --arg title "$title" --arg email "$email" 'include "lib"; {$title} | reply_address($email)') ;;
	esac
	share_image
	cat > "$job/page.html" << HTML
<article class="h-entry">
$breadcrumbs
<header>
<h1 class="p-name"><a class="u-url" href="/$page.html">$(esc "$title")</a></h1>
<div class="meta">
<p$([ "$page" != index ] || echo " hidden")>$(byline)</p>
$(properties_html)
</div>
$tasks
</header>
$([ -z "$description" ] || [ "$page" = index ] || echo "<p class=\"p-summary\">$(esc "$description")</p>")
$([ -z "$toc" ] || printf '<nav class="toc-top" aria-label="Table of contents"><details><summary>Table of contents</summary>\n%s\n</details></nav>\n' "$toc")
<div class="e-content">
$(cat "$job/body.html")
</div>
$([ -z "$reply" ] || echo "<p><a href=\"$reply\">reply by email</a></p>")
</article>
$folder
$latest
$([ "$page" != graph ] || graph_html "")
$([ "$page" != graph ] || echo '<p class="graph-keys">click graph, then: <kbd>+</kbd> <kbd>-</kbd></p>')
$([ -z "$linked" ] || printf '<nav class="%s" aria-labelledby="linked-title">\n<h2 id="linked-title">%s</h2>\n%s\n</nav>\n' "$linked_class" "$linked_title" "$linked")
$([ -z "$toc" ] || printf '<nav class="toc-side side" aria-label="Table of contents">\n<h2>Table of contents</h2>\n%s\n</nav>\n' "$toc")
HTML
	[ "$page" = graph ] || [ -z "$linked" ] || graph_html "$page" > "$parts/graph.html"
	head_html > "$parts/head.html"
	# not mine ∴ cant license it + search engines should send people to original
	if [ -n "$source" ]; then
		grep -v 'rel="license"' "$work/footer.html" > "$parts/footer.html"
		echo '<meta name="robots" content="noindex">' > "$parts/robots.html"
	fi
	{
		case $source in
			'') ;;
			http://* | https://*) printf '=> %s From %s\n\n' "$source" "$(source_name)" ;;
			*) printf 'From %s\n\n' "$source" ;;
		esac
		render_note gmi "/$page" "/$page"
		[ -z "$reply" ] || printf '\n=> %s reply by email\n' "$reply"
		tree folder "$page" gmi
		[ "$page" != index ] || run_awk latest -v ext=gmi -v amount="$latest_notes" "$work/notes"
	} > "$job/page.gmi"
}

# html on stdin
plain_page() {
	tree breadcrumbs "$page"
	printf '<h1>%s</h1>\n' "$(esc "$title")"
	cat
}

folder_page() {
	tree folder "$page" | plain_page > "$job/page.html"
	tree folder "$page" gmi > "$job/page.gmi"
}

# only html ∵ nothing on gemini links to them
tag_page() {
	{
		[ "$page" = tags/index ] ||
			echo '<nav class="breadcrumbs" aria-label="cool breadcrumbs"><ol><li><a href="/tags/index.html">Tags</a></li></ol></nav>'
		printf '<h1>%s</h1>\n' "$(esc "$title")"
		if [ "$page" = tags/index ]; then
			run_awk tags -v show=index "$work/tags" "$work/notes"
		else
			run_awk tags -v show=notes -v current="$page" -v name="$title" -v author="$author" "$work/notes"
		fi
	} > "$job/page.html"
}

document_page() {
	render_embed html "/$page" "/$page" "" page | page_html | plain_page > "$job/page.html"
	render_embed gmi "/$page" "/$page" "" page > "$job/page.gmi"
}

new_page() {
	parts=$job/parts
	rm -rf "$parts" "$job/page.gmi"
	mkdir "$parts"
	# parts not every page has
	for part in head robots graph links; do : > "$parts/$part.html"; done
	[ ! -s "$work/blogroll.opml" ] || echo '<link rel="blogroll" type="text/x-opml" title="Blogroll" href="/blogroll.opml">' > "$parts/links.html"
	# off: webmention (replies from other sites), websub (feed readers update instantly), indieauth (log in w/ own domain)
	# ∵ other servers have to open my site for all 3, they cant open .onion. to turn on:
	# 1. normal domain w/ https, base_url above = https://<domain>
	# 2. log in on https://indielogin.com w/ it: works w/ links of profile_html, github + codeberg need link back. pgpkey = w/ my key
	# 3. log in on https://webmention.io, it collects + shows them
	# 4. remove # here, in index.xml.jq + in home/dot_local/bin/executable_site-update
	# cat >> "$parts/links.html" << HTML
	# <link rel="webmention" href="https://webmention.io/<domain>/webmention">
	# <link rel="pgpkey" href="/key.asc">
	# HTML
	cp "$work/footer.html" "$parts/footer.html"
	share=/share.png
}

publish() {
	mv "$job/page.html" "$parts/main.html"
	tree explorer "$page" > "$parts/explorer.html"
	sed "s|href=\"/$page.html\"|& aria-current=\"page\"|" "$here/theme/menu.html" > "$parts/menu.html"
	PAGE_LANG=${lang%%,*} PAGE_TITLE=$(esc "$title") SITE_NAME=$sitename NOTE_COUNT=$note_count VERSION=$version PAGE_URL=$base_url/$page.html BASE_URL=$base_url SHARE_IMAGE=$share \
		run_awk include -v dir="$parts" -v template=1 "$here/theme/page.html" > "$stage/http/$page.html"
	[ -e "$job/page.gmi" ] || return 0
	{
		printf '# %s\n\n' "$title"
		cat "$job/page.gmi"
	} > "$stage/gemini/$page.gmi"
	run_awk gph "$stage/gemini/$page.gmi" > "$stage/gopher/$page.gph"
}

### 1. lists of pages

vault_files -name '*.md' -exec wak -f "$here/lib.awk" -f "$here/frontmatter.awk" -v content="$content" -v properties="$work/properties" {} + > "$all"
[ -s "$all" ] || fail "no note w/ publish: true in $content, site left as it was"
run_awk pages-without -v column=unlisted "$all" > "$pages"
# bases list notes, not made folder pages
sort_by_title() { sort -f -t "$tab" -k2 "$@"; }
sort_by_title "$pages" > "$work/notes"
# in address of css + js ∴ browser never mixes new page w/ old css from its cache
version=$(cat "$here"/theme/*.css "$here"/theme/*.js | cksum | cut -d " " -f 1)
note_count=$(run_awk pages-without -v column=source "$work/notes" | wc -l | tr -d ' ')
run_awk folders "$all" "$pages" > "$work/folders"
cat "$work/folders" >> "$pages"
cat "$work/folders" >> "$all"
run_awk tags -v show=records "$work/notes" | sort_by_title > "$work/tags"
cat "$work/tags" >> "$all"
vault_files \( -name '*.base' -o -name '*.canvas' \) | run_awk documents -v root="$content/" >> "$all"
twice=$(cut -f 1 "$all" | sort | uniq -d)
[ -z "$twice" ] || fail "two files w/ the same page address: $twice"
sort_by_title -o "$pages" "$pages"
blogroll_file=$(page_field "$blogroll" file)
[ -n "$blogroll_file" ] || fail "no published note $blogroll, blogroll in build.sh"
jq -nr --rawfile note "$blogroll_file" --arg author "$author" -f "$here/blogroll.opml.jq" > "$work/blogroll.opml"
i=0
while [ "$i" -lt "$jobs" ]; do
	mkdir "$work/job.$i"
	: > "$work/job.$i/list"
	i=$((i + 1))
done
tr '\t' "$sep" < "$all" | wak -v jobs="$jobs" -v work="$work" '{ print > (work "/job." NR % jobs "/list") }'

### 2. who links where, before pages: graph + bases need it for every page

# all of vault ∴ typo in link ≠ link to unpublished note
find "$content" -type f ! -path '*/.*' | run_awk addresses -v root="$content/" | cut -f 1 > "$work/vault"
# links = from TAB to, refs = bases + canvases that notes use, lost = links + embeds page wont show
find_links() {
	touch "$job/links" "$job/refs" "$job/lost"
	while read_page_record <&3; do
		case $file in *.md) ;; *) continue ;; esac
		prepare html "$file" "$title" -v srcdir="$(dirname "$path")" -v assets=/dev/null \
			-v links="$job/links" -v refs="$job/refs" -v from="/$page" -v embeds=/dev/null \
			-v lost="$job/lost" -v vault="$work/vault" > /dev/null
	done 3< "$job/list"
}
in_parallel find_links
# warning, note may still have to be written
sort -u "$work"/job.*/lost >&2
cat "$work"/job.*/refs > "$work/refs"
sort -u "$work"/job.*/links > "$work/links"
# once /pair, only listed pages
wak -F"$tab" 'FILENAME == ARGV[1] { listed["/" $1] = 1; next }
	$1 != $2 && ($1 in listed) && ($2 in listed) && !seen[$1, $2]++ { print substr($1, 2) "\t" substr($2, 2) }' \
	"$pages" "$work/links" > "$work/edges"

### 3. pages

cut -f 1 "$all" | make_dirs
mkdir "$work/feed"
make_pages() {
	touch "$job/assets" "$job/texts"
	while read_page_record <&3; do
		lang=${lang:-en}
		new_page
		case $file in
			*.md) note_page ;;
			'') case $page in tags/*) tag_page ;; *) folder_page ;; esac ;;
			*)
				grep -qxF "/$page" "$work/refs" || continue
				document_page
				;;
		esac
		publish
	done 3< "$job/list"
}
in_parallel make_pages
mkdir "$stage/http/id"
run_awk redirects -v dir="$stage/http" -v base="$base_url" "$all" "$work/properties"

# nginx sends it for every missing page. 404.md in vault replaces it
if [ -z "$(page_field 404 page)" ]; then
	page=404 title="Page not found" lang=en
	new_page
	echo '<p>yeah idfk what happend, send a mail to me or sum shi?</p>' |
		plain_page > "$job/page.html"
	publish
fi

### 4. everything that is not a page

cat "$work"/job.*/texts > "$work/texts"
jq -n -L "$here" --rawfile pages "$pages" --rawfile texts "$work/texts" -f "$here/search.json.jq" > "$stage/http/search.json"
printf 'User-agent: *\nAllow: /\nSitemap: %s/sitemap.xml\n' "$base_url" > "$stage/http/robots.txt"
{
	echo '@layer simple {'
	cat "$here/theme/simple.css"
	echo '}'
	cat "$here/theme/site.css"
} > "$stage/http/site.css"
# w/o comments + indentation
slim() { sed 's|/\*.*\*/||; /\/\*/,/\*\//d; s/^[[:space:]]*//; /^\/\//d; /^$/d'; }
for file in canvas.js graph.js; do
	slim < "$here/theme/$file" > "$stage/http/$file"
done
# what every page needs in 1 file ∵ every extra request is slow over tor
{
	slim < "$here/theme/settings.js"
	echo 'addEventListener("DOMContentLoaded", () => {'
	cat "$here/theme/random.js" "$here/theme/search.js" "$here/theme/copy.js" | slim
	echo '});'
} > "$stage/http/site.js"
cp "$here/theme/icon.png" "$here/theme/circuit-tree.svg" "$here/theme/share.png" "$stage/http/"
# same key signs commits
cp "$here/../guix/server/signing-key.asc" "$stage/http/key.asc"
cp "$force_graph" "$stage/http/force-graph.js"
[ ! -s "$work/blogroll.opml" ] || cp "$work/blogroll.opml" "$stage/http/"

# hard linked ∵ each server is chrooted in own tree
vault_files | run_awk addresses -v root="$content/" > "$work/files"
sort -u "$work"/job.*/assets |
	wak -F"$tab" '
		FILENAME == ARGV[1] { if ($1 in source) twice[$1] = 1; source[$1] = $2; next }
		$0 in twice { print "two files w/ the same address " $0 > "/dev/stderr"; failed = 1; next }
		$0 in source { print $0 "\t" source[$0]; next }
		{ print "missing file " $0 > "/dev/stderr"; failed = 1 }
		END { exit failed }' "$work/files" - > "$work/images"
cut -f 1 "$work/images" | make_dirs
wak -v jobs="$jobs" -v work="$work" '{ print > (work "/job." NR % jobs "/images") }' "$work/images"
copy_small_image() { # file type vips-options to
	small=$image_cache/$(cksum < "$1" | tr ' ' -)-$max_image_width.$2
	if [ ! -e "$small" ]; then
		# also turns phone photos right side up. 16383 = highest webp. keep=none: no camera data
		vips thumbnail "$1" "$job/small.$2[$3,keep=none]" "$max_image_width" --height 16383 --size down --output-profile srgb
		mv "$job/small.$2" "$small"
	fi
	cp "$small" "$4"
}
# browsers get webp, gemini + gopher type of original ∵ not every client knows webp
copy_images() {
	touch "$job/images"
	while IFS=$tab read -r key file <&3; do
		case $key in
			# 256 colors: 4x smaller
			*.png) copy_small_image "$file" png palette,Q=90 "$stage/gemini$key" ;;
			*.jpg | *.jpeg | *.webp | *.avif) copy_small_image "$file" "${key##*.}" Q=80 "$stage/gemini$key" ;;
			# as it is, video + pdf too
			*)
				cp "$file" "$stage/gemini$key"
				ln -f "$stage/gemini$key" "$stage/gopher$key"
				ln -f "$stage/gemini$key" "$stage/http$key"
				continue
				;;
		esac
		ln -f "$stage/gemini$key" "$stage/gopher$key"
		copy_small_image "$file" webp Q=80 "$stage/http${key%.webp}.webp"
	done 3< "$job/images"
}
# each job makes 1 image at a time
export VIPS_CONCURRENCY=1
in_parallel copy_images
# not a normal link ∴ lychee doesnt check it
[ -e "$stage/http$photo" ] || fail "no note uses $photo, my photo in build.sh"
find "$stage/http" -name '*.webp' -exec vipsheader {} + > "$work/sizes"
find "$stage/http" "$work/feed" -name '*.html' -exec wak -f "$here/lib.awk" -f "$here/images.awk" -v root="$stage/http" "$work/sizes" {} +

# after images ∵ notes in feeds have them too. {"page.html": html of note}
(cd "$work/feed" && find . -name '*.html' -exec jq -nR 'reduce inputs as $line (null; .[input_filename | ltrimstr("./")] += $line + "\n")' {} +) > "$work/notes_html"
for file in index.xml feed.json sitemap.xml graph.json; do
	jq -nr -L "$here" --rawfile pages "$pages" --rawfile edges "$work/edges" --arg base "$base_url" \
		--arg sitename "$sitename" --argjson items "$feed_items" \
		--arg author "$author" --arg email "$email" --arg photo "$photo" --slurpfile notes_html "$work/notes_html" -f "$here/$file.jq" > "$stage/http/$file"
done

### 5. check + go live

[ -n "$simple" ] || lychee --offline --include-fragments --no-progress --root-dir "$stage/http" "$stage/http"

# nginx sends these to browsers that take them. -n ∴ same page = same file
[ -n "$simple" ] || find "$stage/http" -type f \( -name '*.html' -o -name '*.css' -o -name '*.js' -o -name '*.json' -o -name '*.xml' \) \
	-exec gzip -9nk {} +

# servers chroot into the 3 dirs ∴ they stay. --checksum + no times ∴ unchanged files stay cached in browsers
rsync -aH --no-times --checksum --delete-delay --delay-updates "$stage/http" "$stage/gemini" "$stage/gopher" "$out/"

[ -n "$simple" ] || exit 0
# exec skips trap
rm -rf "$stage" "$work"
exec python3 -m http.server --bind 127.0.0.1 --directory "$out/http" 8000
