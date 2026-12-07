#!/bin/sh
# site/build.sh <content dir> <out dir>
# obsidian vault > one tree per protocol, only notes with `publish: true` (also "true", same as
# quartz explicit-publish). links to anything else become plain text, images only when used.
#   out/http    html: lowdown + the page template below (microformats + ARIA, no js),
#               with the explorer tree on the left (explorer.awk) + footer.html.
#               `unlisted: true` notes are not in the tree, links to them still work
#   out/gemini  gemtext (lowdown, link texts from gmi.awk), also served by nex + spartan
#   out/gopher  geomyidae menus (.gph) made from the gemtext (gph.awk)
# built in a hidden dir of <out dir> + copied over the live trees only when everything worked
# needs lowdown, awk + rsync. paths are lowercased, spaces become -, same as prepare.awk
set -eu
# any failing step of a pipeline fails the build, not just the last one
set -o pipefail
content=$1
out=$2
here=$(cd "$(dirname "$0")" && pwd)
sitename="Dean's amazing site"

# frontmatter flag set to true / "true". no pipe: w/ pipefail an early exit of grep fails it
has_flag() { # file key
	awk -v key="$2" 'NR == 1 { next } /^---$/ { exit }
		index($0, key ":") == 1 && substr($0, length(key) + 2) ~ /^ *["\047]?true["\047]? *$/ { found = 1; exit }
		END { exit !found }' "$1"
}

# the published notes. same ignorePatterns as quartz.config.yaml: vault internals are not content
notes() {
	find "$content" -name '*.md' ! -path '*/.*' ! -path '*/private/*' ! -path '*/templates/*' \
		! -path '*/Plugin data/*' ! -path '*/@Plugin sync data*' |
		while IFS= read -r file; do
			if has_flag "$file" publish; then echo "$file"; fi
		done
}

slug() { printf '%s' "$1" | tr 'A-Z ' 'a-z-' | tr -cd 'a-z0-9._/-'; }

# note path > page path without extension: dir/Some Note.md > dir/some-note
page_of() {
	rel=${1#"$content"/}
	page=$(slug "$(dirname "$rel")/${rel##*/}")
	page=${page#./}
	printf '%s' "${page%.md}"
}

# frontmatter value, yaml quotes removed ('it''s' > it's)
meta() {
	awk -v key="$2" 'NR == 1 { next } /^---$/ { exit }
		index($0, key ":") == 1 { sub(/^[^:]*: */, ""); print; exit }' "$1" |
		sed -e "s/^'\(.*\)'\$/\1/;t quoted" -e 's/^"\(.*\)"$/\1/;s/\\"/"/g;b' -e ':quoted' -e "s/''/'/g"
}

esc() { printf '%s' "$1" | sed 's/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g; s/"/\&quot;/g'; }

# frontmatter tags as <span class="p-category">
tags_html() {
	tags=$(awk -f "$here/tags.awk" "$1")
	[ -n "$tags" ] || return 0
	printf '<p>Tags:'
	printf '%s\n' "$tags" | while IFS= read -r tag; do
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

# uses: title created modified description lang page + $work/body.html explorer.html
html_page() {
	e_title=$(esc "$title")
	e_description=$(esc "$description")
	byline='By <a class="p-author h-card" href="/index.html">Dean Lemans</a>'
	[ -z "$created" ] || byline="$byline, <time class=\"dt-published\" datetime=\"$created\">$created</time>"
	[ -z "$modified" ] || byline="$byline, updated <time class=\"dt-updated\" datetime=\"$modified\">$modified</time>"
	cat <<HTML
<!doctype html>
<html lang="$lang">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>$e_title | $sitename</title>
$([ -z "$description" ] || echo "<meta name=\"description\" content=\"$e_description\">")
<link rel="alternate" type="application/rss+xml" title="RSS" href="https://deanlemans.github.io/index.xml">
<link rel="icon" href="data:,">
<style>
html{color-scheme:light dark}
body{margin:0;padding:0 1rem;font:1.05rem/1.6 sans-serif}
.layout{display:grid;grid-template-columns:minmax(12rem,16rem) minmax(0,44rem);gap:2rem;max-width:64rem;margin:0 auto}
img{max-width:100%;height:auto}pre{overflow:auto}.scroll{overflow-x:auto}
blockquote{border-left:.25rem solid;margin:1rem 0;padding:0 1rem}
h1 a{color:inherit;text-decoration:none}
.skip{position:absolute;left:-100vw}.skip:focus{position:static}
.explorer{position:sticky;top:1rem;align-self:start;max-height:calc(100vh - 2rem);overflow:auto;font-size:.95rem}
.explorer-title{font-weight:600;margin:1rem 0 .5rem}
.explorer ul{list-style:none;margin:0;padding:0}
.explorer ul ul{margin-left:6px;padding-left:.8rem;border-left:1px solid color-mix(in srgb,currentColor 25%,transparent)}
.explorer a{color:inherit;text-decoration:none;opacity:.75}.explorer a:hover{opacity:1}
.explorer a[aria-current]{opacity:1;font-weight:600}
.explorer summary{cursor:pointer;font-weight:600;line-height:1.5rem}
footer{margin-bottom:4rem;opacity:.85}
footer ul{list-style:none;margin:0;padding:0;display:flex;flex-wrap:wrap;gap:1rem}
@media (max-width:800px){.layout{display:block}.explorer{position:static;max-height:14rem;margin-bottom:1rem}}
</style>
</head>
<body>
<a class="skip" href="#main">Skip to content</a>
<div class="layout">
<nav class="explorer" aria-labelledby="explorer-title">
<p id="explorer-title" class="explorer-title">File Explorer</p>
$(cat "$work/explorer.html")
</nav>
<div>
<header><a href="/index.html">$sitename</a></header>
<main id="main">
<article class="h-entry">
<h1 class="p-name"><a class="u-url" href="/$page.html">$e_title</a></h1>
<p>$byline</p>
$(tags_html "$file")
$([ -z "$description" ] || echo "<p class=\"p-summary\">$e_description</p>")
<div class="e-content">
$(cat "$work/body.html")
</div>
</article>
</main>
$(cat "$here/footer.html")
</div>
</div>
</body>
</html>
HTML
}

# a build starts empty so deleted notes disappear
mkdir -p "$out"
stage=$(mktemp -d "$out/.build.XXXXXX")
work=$(mktemp -d)
trap 'rm -rf "$stage" "$work"' EXIT
mkdir "$stage/http" "$stage/gemini" "$stage/gopher"

# pass 1: every page. .published = what prepare.awk may link to, .pages = the explorer tree
# (slug, title, original path)
published=$work/published
pages=$work/pages
: > "$published"
: > "$pages"
notes | while IFS= read -r file; do
	page=$(page_of "$file")
	title=$(meta "$file" title)
	rel=${file#"$content"/}
	[ -n "$title" ] || title=$(basename "$rel" .md)
	echo "/$page" >> "$published"
	has_flag "$file" unlisted || printf '%s\t%s\t%s\n' "$page" "$title" "${rel%.md}" >> "$pages"
done

[ -s "$published" ] || { echo "no note w/ publish: true in $content, site left as it was" >&2; exit 1; }

# pass 2: convert
: > "$work/assets"
notes | while IFS= read -r file; do
	page=$(page_of "$file")
	dir=$(dirname "${file#"$content"/}")
	title=$(meta "$file" title)
	[ -n "$title" ] || title=${page##*/}
	created=$(meta "$file" created)
	modified=$(meta "$file" modified)
	description=$(meta "$file" description)
	# html lang for the page: add `lang: nl` to a dutch note
	lang=$(meta "$file" lang | tr -cd 'A-Za-z-')
	[ -n "$lang" ] || lang=en
	for tree in http gemini gopher; do
		mkdir -p "$stage/$tree/$(dirname "$page")"
	done

	SITE_TITLE=$title awk -v ext=html -v srcdir="$dir" -v published="$published" -v assets="$work/assets" -f "$here/prepare.awk" "$file" |
		lowdown --parse-no-metadata -Thtml --html-no-skiphtml --html-no-escapehtml | fix_body > "$work/body.html"
	awk -v current="$page" -f "$here/explorer.awk" "$pages" > "$work/explorer.html"
	html_page > "$stage/http/$page.html"

	: > "$work/labels"
	{
		printf '# %s\n\n' "$title"
		SITE_TITLE=$title awk -v ext=gmi -v srcdir="$dir" -v published="$published" -v assets="$work/assets" -v labels="$work/labels" -f "$here/prepare.awk" "$file" |
			lowdown --parse-no-metadata -Tgemini --gemini-link-noref > "$work/body.gmi"
		awk -v labels="$work/labels" -f "$here/gmi.awk" "$work/body.gmi"
	} > "$stage/gemini/$page.gmi"

	awk -f "$here/gph.awk" "$stage/gemini/$page.gmi" > "$stage/gopher/$page.gph"
done

# pass 3: the images the notes use. one copy, hard linked into every tree (each server is
# chroot'd in its own). a referenced image that is not in the vault is an error
find "$content" -type f \( -iname '*.png' -o -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.webp' \
	-o -iname '*.gif' -o -iname '*.svg' -o -iname '*.avif' \) \
	! -path '*/.*' ! -path '*/private/*' ! -path '*/templates/*' \
	! -path '*/Plugin data/*' ! -path '*/@Plugin sync data*' |
	while IFS= read -r file; do
		printf '/%s\t%s\n' "$(slug "${file#"$content"/}")" "$file"
	done > "$work/images.map"
tab=$(printf '\t')
sort -u "$work/assets" |
	awk -F"$tab" 'FILENAME == ARGV[1] { source[$1] = $2; next } $0 in source { print $0 "\t" source[$0]; next } { print "missing image " $0 > "/dev/stderr" }' "$work/images.map" - |
	while IFS=$tab read -r key file; do
		for tree in http gemini gopher; do
			mkdir -p "$stage/$tree$(dirname "$key")"
		done
		cp "$file" "$stage/http$key"
		ln -f "$stage/http$key" "$stage/gemini$key"
		ln -f "$stage/http$key" "$stage/gopher$key"
	done

# live. the three dirs themselves stay (servers chroot into them), each file is swapped at the end
rsync -aH --delete --delay-updates "$stage/http" "$stage/gemini" "$stage/gopher" "$out/"
