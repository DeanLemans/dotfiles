#!/bin/sh
# site/build.sh <content dir> <out dir>
# obsidian vault > one tree per protocol, every note (publish: is ignored).
#   out/http    html: lowdown + the page template below (microformats + ARIA, no js)
#   out/gemini  gemtext (lowdown), also served by nex + spartan
#   out/gopher  geomyidae menus (.gph) made from the gemtext (gph.awk)
# needs lowdown + awk. paths are lowercased, spaces become -, same as prepare.awk
set -eu
content=$1
out=$2
here=$(cd "$(dirname "$0")" && pwd)

slug() { printf '%s' "$1" | tr 'A-Z ' 'a-z-' | tr -cd 'a-z0-9._/-'; }

# note path > page path without extension: dir/Some Note.md > dir/some-note
page_of() {
	rel=${1#"$content"/}
	page=$(slug "$(dirname "$rel")/${rel##*/}")
	page=${page#./}
	printf '%s' "${page%.md}"
}

# frontmatter value, quotes removed
meta() {
	sed -n "2,/^---\$/s/^$2: *//p" "$1" | head -n 1 | sed 's/^"\(.*\)"$/\1/'
}

esc() { printf '%s' "$1" | sed 's/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g; s/"/\&quot;/g'; }

html_page() { # title created modified description body-file
	set -- "$(esc "$1")" "$2" "$3" "$(esc "$4")" "$5"
	cat <<HTML
<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>$1</title>
$([ -n "$4" ] && echo "<meta name=\"description\" content=\"$4\">")
<style>body{max-width:44rem;margin:2rem auto;padding:0 1rem;font:1.05rem/1.6 sans-serif}pre{overflow:auto}blockquote{border-left:.25rem solid;margin:1rem 0;padding:0 1rem}</style>
</head>
<body>
<header role="banner"><a href="/index.html">Dean Lemans</a></header>
<main id="main" role="main">
<article class="h-entry">
<h1 class="p-name">$1</h1>
$([ -n "$2" ] && echo "<p><time class=\"dt-published\" datetime=\"$2\">$2</time>$([ -n "$3" ] && echo ", updated <time class=\"dt-updated\" datetime=\"$3\">$3</time>")</p>")
$([ -n "$4" ] && echo "<p class=\"p-summary\">$4</p>")
<div class="e-content">
$(cat "$5")
</div>
</article>
</main>
</body>
</html>
HTML
}

# a rebuild starts empty so deleted notes disappear. the dirs stay (servers chroot into them)
for tree in http gemini gopher; do
	mkdir -p "$out/$tree"
	find "$out/$tree" -mindepth 1 -delete
done

# pass 1: every page, prepare.awk only links to those
published=$out/.published
find "$content" -name '*.md' | while IFS= read -r file; do
	echo "/$(page_of "$file")"
done > "$published"

# pass 2: convert
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
find "$content" -name '*.md' | while IFS= read -r file; do
	page=$(page_of "$file")
	dir=$(dirname "${file#"$content"/}")
	title=$(meta "$file" title)
	[ -n "$title" ] || title=${page##*/}
	for tree in http gemini gopher; do
		mkdir -p "$out/$tree/$(dirname "$page")"
	done

	awk -v ext=html -v srcdir="$dir" -v published="$published" -f "$here/prepare.awk" "$file" |
		lowdown -Thtml --html-no-skiphtml --html-no-escapehtml > "$work/body.html"
	html_page "$title" "$(meta "$file" created)" "$(meta "$file" modified)" "$(meta "$file" description)" "$work/body.html" \
		> "$out/http/$page.html"

	{
		printf '# %s\n\n' "$title"
		awk -v ext=gmi -v srcdir="$dir" -v published="$published" -f "$here/prepare.awk" "$file" |
			lowdown -Tgemini --gemini-link-noref
	} > "$out/gemini/$page.gmi"

	awk -f "$here/gph.awk" "$out/gemini/$page.gmi" > "$out/gopher/$page.gph"
done
