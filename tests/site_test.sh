#!/bin/sh
# awk + jq of site/ w/ small input, no lowdown/vault/build needed
site=site
tab=$(printf '\t')
# like build.sh
export LC_NUMERIC=C

oneTimeSetUp() {
	mkdir "$SHUNIT_TMPDIR/bin"
	# draws ∅, keeps what mermaid.awk asked for
	printf '#!/bin/sh\necho "<svg></svg>"\n' > "$SHUNIT_TMPDIR/bin/dot"
	chmod +x "$SHUNIT_TMPDIR/bin/dot"
	pages=$SHUNIT_TMPDIR/pages
	# fields: see frontmatter.awk
	{
		page index Home index 2026-01-05
		page raw/index "Raw & co" Raw/index 2026-01-02
		page raw/b "10 b" Raw/b 2026-01-03
		page raw/a "2 a" Raw/a 2026-12-03
		page raw/moc/c C Raw/MOC/c 2026-01-04
	} > "$pages"
	cp "$pages" "$SHUNIT_TMPDIR/all"
}

page() { # slug title path created
	printf '%s\t%s\t%s\t\t\t\t%s\t%s\t\t\n' "$1" "$2" "$3" "$4" "$4"
}

run_awk() { # script [awk arguments], like build.sh
	script=$1
	shift
	wak -f $site/lib.awk -f "$site/$script.awk" "$@"
}

prepare() { # html|gmi [awk arguments], note on stdin
	ext=$1
	shift
	run_awk prepare -v ext="$ext" -v published=/dev/null -v assets=/dev/null -v labels=/dev/null "$@"
}

testCalloutMarks() {
	assertEquals "> zzfoldnonezzdangerzzHot" "$(echo '> [!DANGER] Hot' | prepare html | head -n 1)"
	assertEquals "> zzfoldshutzznotezzNote" "$(echo '> [!note]-' | prepare html | head -n 1)"
	assertEquals "> **Hot**" "$(echo '> [!danger]+ Hot' | prepare gmi | head -n 1)"
}

# lowdown would make 1 quote of these
testQuotesStayApart() {
	assertEquals 1 "$(printf '> a\n\n> b\n' | prepare html | grep -c '<!-- -->')"
	assertEquals 0 "$(printf '> a\n> b\n' | prepare html | grep -c '<!-- -->')"
}

testEmbedInsideCallout() {
	printf 'x\tX\n' > "$SHUNIT_TMPDIR/published"
	assertEquals "text after embed stays in callout" '> zzfoldnonezznotezzT
>
>
> zzembed1zz
>
> more' "$(printf '> [!note] T\n> ![x](x.md)\n> more\n' | prepare html -v published="$SHUNIT_TMPDIR/published" -v embeds=/dev/null)"
}

testImageSizes() {
	assertEquals '![a](http://x/a.png =288x "t")' "$(echo '![a|288](http://x/a.png "t")' | prepare html)"
	assertEquals '![](/b.png =20x30)' "$(echo '![20x30](b.png)' | prepare html)"
	assertEquals '![a 2](/b.png)' "$(echo '![a 2](b.png)' | prepare html)"
	assertEquals '![a](/b.png)' "$(echo '![a|288](b.png)' | prepare gmi)"
	assertEquals '![image](/b.png)' "$(echo '![288](b.png)' | prepare gmi)"
}

testHtmlTagOverMoreLines() {
	tag=$(printf '<iframe\n\tsrc="https://x.org/a"\n\twidth="6"\n></iframe>\n\ntext <b\n')
	assertEquals '<iframe src="https://x.org/a" width="6" ></iframe>

text <b' "$(echo "$tag" | prepare html)"
	assertEquals "text <b" "$(echo "$tag" | prepare gmi)"
	assertEquals "never closed stays 2 paragraphs" 1 "$(printf '<b\na\n\nc\n' | prepare html | grep -c '^$')"
}

testCallouts() {
	assertEquals '<details class="callout note"><summary>Title</summary>
<blockquote>
<p>quote</p>
</blockquote>
</details>
<aside class="callout tip">
<p class="callout-title">Tip</p>
</aside>
<blockquote>
<p>normal</p>
</blockquote>' "$(
		run_awk callouts << 'HTML'
<blockquote>
<p>zzfoldshutzznotezzTitle</p>
<blockquote>
<p>quote</p>
</blockquote>
</blockquote>
<!-- -->
<blockquote>
<p>zzfoldnonezztipzzTip</p>
</blockquote>
<blockquote>
<p>normal</p>
</blockquote>
HTML
	)"
}

testContents() {
	assertEquals '<ul>
<li><a href="#a">A</a><ul>
<li><a href="#b">B</a></li></ul></li>
<li><a href="#c">C</a></li>
</ul>' "$(printf '%s\n' '<h2 id="a">A</h2>' '<h3 id="b"><em>B</em></h3>' '<div class="embed">' '<h2 id="x">X</h2>' '</div>' \
		'<h2 id="c">C</h2>' | run_awk toc)"
	assertEquals "" "$(echo '<h2 id="a">A</h2>' | run_awk toc)"
}

testTasks() {
	assertEquals '<label class="tasks">1 of 3 done <progress value="1" max="3"></progress></label>' \
		"$(printf '<input type="checkbox" disabled checked="checked">\n<input type="checkbox" disabled><input type="checkbox" disabled>\n' | run_awk tasks)"
	assertEquals "" "$(printf '<input type="checkbox" disabled>\n' | run_awk tasks)"
}

testFootnotes() {
	assertEquals '<p>a<sup id="fnref1"><button type="button" class="noteref" popovertarget="popup1" style="anchor-name:--note1" aria-label="Footnote 1">1</button></sup></p>
<div class="footnotes">
<ol>
<li id="fn1">
<p>note&#160;<a href="#fnref1" role="doc-backlink">x</a></p>
</li>
</ol>
</div>
<div popover class="popup" id="popup1" style="position-anchor:--note1">

<p>note</p>

</div>
<p>after</p>' "$(printf '%s\n' '<p>a<sup id="fnref1"><a href="#fn1" role="doc-noteref">1</a></sup></p>' '<div class="footnotes">' '<ol>' \
		'<li id="fn1">' '<p>note&#160;<a href="#fnref1" role="doc-backlink">x</a></p>' '</li>' '</ol>' '</div>' '<p>after</p>' |
		run_awk footnotes)"
}

testZoom() {
	zoomed=$(echo '<p><img src="/a.png" alt=""> <a href="/x"><img src="/b.png"></a></p>' | run_awk zoom)
	assertContains "$zoomed" 'commandfor="zoom1" popovertarget="zoom1" command="show-modal" aria-label="Enlarge image"><img src="/a.png" alt=""></button> <a'
	assertContains "dialog after the text" "$zoomed" '</p>
<dialog popover class="lightbox" id="zoom1"'
	assertContains "in a link: as it was" "$zoomed" '<a href="/x"><img src="/b.png"></a>'
	card='<div class="canvas"><div><img src="/a.png"></div></div>'
	assertEquals "$card" "$(echo "$card" | run_awk zoom)"
}

testTaskLabels() {
	tasks=$(printf '%s\n' '- [ ] one' '- [x] two' '  - [ ] sub' '' 'text' '' '- [ ] loose' '' '  more' |
		lowdown -Thtml --parse-no-metadata | sed -f $site/html.sed)
	assertContains "$tasks" '<li><label><input type="checkbox" disabled>one</label></li>'
	assertContains "w/ list under it" "$tasks" '<label><input type="checkbox" disabled checked="checked">two</label>
<ul>'
	assertContains "w/ paragraphs" "$tasks" '<li><p><label><input type="checkbox" disabled>loose</label></p>
<p>more</p></li>'
}

testBaseFilters() {
	cat > "$SHUNIT_TMPDIR/a.base" << 'BASE'
views:
  - type: table
    name: T
    filters:
      and:
        - file.inFolder("Raw")
        - file.ext == "md"
        - file.path != "Raw/index.md"
        - title != "10 b"
BASE
	assertEquals '## T

=> /raw/a.gmi a
=> /raw/moc/c.gmi c' "$(run_awk bases -v ext=gmi -v this=/x "$SHUNIT_TMPDIR/a.base" "$pages" /dev/null)"
}

# expression of formula > what cell shows
base_formula() {
	printf '%s\n' 'formulas:' "  x: $1" '  y: formula.y' 'views:' '  - type: table' '    name: T' '    order:' '      - formula.x' > "$SHUNIT_TMPDIR/f.base"
	printf 'raw/a-b\tA & b\tRaw/a b\tMOC\t\tx,y/z,\t2026-12-01\t\t\t7\n' > "$SHUNIT_TMPDIR/one"
	printf 'raw/a-b\tprice\t2.5\t\nraw/a-b\taliases\tq,r,\t1\nother\tstage\tgrowing\t\n' > "$SHUNIT_TMPDIR/one.properties"
	printf '/raw/a-b\t/x\n' > "$SHUNIT_TMPDIR/one.links"
	run_awk bases -v ext=html -v this=/x "$SHUNIT_TMPDIR/f.base" "$SHUNIT_TMPDIR/one" "$SHUNIT_TMPDIR/one.links" "$SHUNIT_TMPDIR/one.properties" 2>&1 |
		sed -n -e '/^[^<]/p' -e 's/^<tr><td>\(.*\)<\/td><\/tr>$/\1/p'
}

testBaseFormulas() {
	while IFS='~' read -r expression expected; do
		assertEquals "$expression" "$expected" "$(base_formula "$expression")"
	done << 'LIST'
file.asLink(title)~<a href="/raw/a-b.html">A &amp; b</a>
file.asLink()~<a href="/raw/a-b.html">a b</a>
link("[[A b]]", "there")~<a href="/raw/a-b.html">there</a>
link("https://x.y")~<a href="https://x.y">https://x.y</a>
1 + 2 * 3 - 4 / 2~5
(1 + 2) * -3 % 4~-1
0.1 + 0.2~0.3
12345678 * 10~123456780
"a" + 1 + 'b'~a1b
2 > 10~false
"b" >= "a" && !(1 == 2)~true
true || false && false~true
price * 2~5
price.toFixed(2) + " euro"~2.50 euro
if(stage, stage.toFixed(1), "none")~none
(2.3456).round(2)~2.35
(-2.5).floor()~-3
max(1, 3, min(2, 9))~3
file.name + file.folder + file.ext~a b.mdRawmd
file.tags~x, y/z
tags.contains("y") || file.tags.contains("x")~true
file.hasTag("y") && !file.hasTag("z")~true
file.tags[1].slice(0, 1)~y
aliases.length + aliases.join("")~2qr
aliases.containsAny("n", "r") && !aliases.containsAll("n", "r")~true
note["price"] == note.price~true
title.lower().replace("&", "+").title()~A + B
"a.b.c".split(".")[2]~c
"hello".startsWith("he") && "hello".endsWith("lo")~true
created > "2026-11-30"~true
"".isEmpty() && stage.isEmpty()~true
file.hasLink("a b") || file.hasProperty("stage")~false
LIST
	while IFS='~' read -r expression expected; do
		assertContains "$expression" "$(base_formula "$expression")" "$expected"
	done << 'LIST'
title.shout()~unknown function shout()
title.inFolder("x")~inFolder() doesnt work on string
file.inFolder()~inFolder() needs 1 values
titel~no note has property titel
formula.z~no formula z
formula.y~formula y uses itself
(1 + 2~missing )
1 +~something missing at end
1 2~unexpected 2
title / 2~not a number: A & b
created + "1M"~no maths w/ dates
title ? 1 : 2~cant read ?
file.hasLink("nope")~no published note nope
LIST
}

testBaseGroups() {
	cat > "$SHUNIT_TMPDIR/g.base" << 'BASE'
filters: file.ext == "md"
views:
  - type: table
    name: T
    filters:
      and:
        - or:
            - title == "2 a"
            - title == "10 b"
            - and:
                - title == "nope"
        - not:
            - title == "10 b"
            - title == "nope"
  - type: table
    name: U
    filters: file.inFolder("Raw")
    sort:
      - property: file.name
        direction: DESC
    limit: 1
BASE
	assertEquals '## T

=> /raw/a.gmi a

## U

=> /raw/index.gmi index' "$(run_awk bases -v ext=gmi -v this=/x "$SHUNIT_TMPDIR/g.base" "$pages" /dev/null)"
}

testFrontmatter() {
	mkdir -p "$SHUNIT_TMPDIR/v"
	printf '%s\n' --- 'title: "A: b"' 'author:' '  - X Y' '  - Z' 'tags: [a, b]' 'publish: true' 'stage: growing' --- text > "$SHUNIT_TMPDIR/v/n.md"
	fields=$(run_awk frontmatter -v content="$SHUNIT_TMPDIR/v" -v properties="$SHUNIT_TMPDIR/properties" "$SHUNIT_TMPDIR/v/n.md")
	assertEquals "n|A: b|a,b,|X Y, Z" "$(echo "$fields" | wak -F'\t' '{ print $1 "|" $2 "|" $6 "|" $15 }')"
	base() {
		printf 'views:\n  - type: table\n    name: T\n    order:\n      - %s\n' "$1" > "$SHUNIT_TMPDIR/s.base"
		echo "$fields" | cut -f 1-10 > "$SHUNIT_TMPDIR/notes"
		run_awk bases -v ext=html -v this=/x "$SHUNIT_TMPDIR/s.base" "$SHUNIT_TMPDIR/notes" /dev/null "$SHUNIT_TMPDIR/properties" 2>&1
	}
	assertContains "own property" "$(base stage)" "<td>growing</td>"
	assertContains "typo stops" "$(base stagee)" "no note has property stagee"
}

testFolders() {
	assertEquals "raw/moc/index${tab}MOC${tab}Raw/MOC/index" \
		"$(run_awk folders "$SHUNIT_TMPDIR/all" "$pages" | cut -f 1-3)"
	assertEquals '
## In this folder

* MOC/
=> /raw/a.gmi 2 a
=> /raw/b.gmi 10 b' "$(run_awk tree -v show=folder -v ext=gmi -v current=raw/index "$pages")"
}

testSavedNotes() {
	{
		cat "$pages"
		printf 'raw/x\tX & y\tRaw/x\t\t\t\t2026-12-09\t\t\t\t\thttps://x.y\n'
	} > "$SHUNIT_TMPDIR/saved"
	list=$(run_awk tree -v show=explorer -v current=raw/x "$SHUNIT_TMPDIR/saved")
	assertContains "own fold-out" "$list" '</ul>
<details class="saved" open><summary>Saved from others (1)</summary>
<ul>
<li><a href="/raw/x.html" aria-current="page">X &amp; y</a></li>'
	assertContains "own folders stay closed" "$list" '<details><summary>Raw &amp; co</summary>'
	{
		page index Home index
		page raw/index Raw Raw/index
		page raw/old/index Old Raw/old/index
		printf 'raw/x\tX & y\tRaw/x\t\t\t\t2026-12-09\t\t\t\t\thttps://x.y\n'
	} > "$SHUNIT_TMPDIR/only_saved"
	assertEquals "folder w/ only saved notes" '<ul>
</ul>
<details class="saved" open><summary>Saved from others (1)</summary>
<ul>
<li><a href="/raw/index.html">Raw</a></li>
<li><a href="/raw/x.html">X &amp; y</a></li>
</ul>
</details>' "$(run_awk tree -v show=explorer -v current=raw/old/index "$SHUNIT_TMPDIR/only_saved")"
	for file in index sitemap; do
		assertNotContains "not in $file" "$(LC_ALL=C jq -nr -L $site --rawfile pages "$SHUNIT_TMPDIR/saved" --arg base http://x --arg sitename x \
			--argjson items 25 -f $site/$file.xml.jq)" raw/x.html
	done
}

testBreadcrumbs() {
	assertEquals '<nav class="breadcrumbs" aria-label="Breadcrumbs"><ol><li><a href="/raw/index.html">Raw &amp; co</a></li><li>MOC</li></ol></nav>' \
		"$(run_awk tree -v show=breadcrumbs -v current=raw/moc/c "$pages")"
	for current in index raw/index; do
		assertEquals "" "$(run_awk tree -v show=breadcrumbs -v current=$current "$pages")"
	done
}

testFeeds() {
	rss=$(LC_ALL=C jq -nr -L $site --rawfile pages "$pages" --arg base http://x --arg sitename "D's" \
		--argjson items 25 -f $site/index.xml.jq)
	assertEquals "newest first" "<link>http://x/raw/a.html</link>" "$(printf '%s\n' "$rss" | grep '<link>' | sed -n 2p)"
	assertContains "$rss" "<pubDate>Thu, 03 Dec 2026 00:00:00 +0000</pubDate>"
	assertContains "$rss" "<title>Raw &amp; co</title>"
	assertEquals 5 "$(jq -nr -L $site --rawfile pages "$pages" --arg base http://x -f $site/sitemap.xml.jq | grep -c '<loc>')"
}

mermaid() { # lines of diagram > dot input/error
	printf '<pre><code class="language-mermaid">flowchart LR\n%s\n</code></pre>\n' "$1" |
		PATH=$SHUNIT_TMPDIR/bin:$PATH run_awk mermaid -v dir="$SHUNIT_TMPDIR" -v page=p 2>&1 &&
		cat "$SHUNIT_TMPDIR/mermaid.dot"
}

testMermaid() {
	assertContains "$(mermaid 'a --&gt;|x| b')" '"a" -> "b" [label="x"]'
	nested=$(mermaid 'subgraph cell[the cell]
kern((kern))
end')
	assertContains "$nested" 'subgraph cluster_1 {
label="the cell"
"kern" [label="kern", shape=circle]
}'
	assertContains "$(mermaid 'a ==&gt; b')" "unknown arrow"
	assertContains "$(mermaid 'subgraph a')" "subgraph w/o end"
}

testEmbedsPutIn() {
	echo '<p>in</p>' > "$SHUNIT_TMPDIR/embed12"
	assertEquals '<p>a</p>
<p>in</p>' "$(printf '<p>a</p>\n<p>zzembed12zz</p>\n' | run_awk include -v dir="$SHUNIT_TMPDIR")"
}

testTemplate() {
	mkdir "$SHUNIT_TMPDIR/parts"
	echo '<p>main</p>' > "$SHUNIT_TMPDIR/parts/main.html"
	assertEquals '<title>A &amp; b | S</title>
<p>main</p>' "$(printf '<title>@title@ | @sitename@</title>\n@main@\n' |
		PAGE_TITLE='A &amp; b' SITE_NAME=S run_awk include -v dir="$SHUNIT_TMPDIR/parts" -v template=1)"
}

testSmallImages() {
	echo "/out/a.png.webp: 1600x1200 uchar, 3 bands, srgb, webpload" > "$SHUNIT_TMPDIR/sizes"
	echo '<img loading="lazy" src="/a.png"><img loading="lazy" src="/a.png" width="288"><img loading="lazy" src="http://x/a.png">' > "$SHUNIT_TMPDIR/page"
	run_awk images -v root=/out "$SHUNIT_TMPDIR/sizes" "$SHUNIT_TMPDIR/page"
	assertEquals "first one isnt lazy" '<img src="/a.png.webp" width="1600" height="1200" style="--ratio:1.333"><img loading="lazy" src="/a.png.webp" width="288" height="216" style="--ratio:1.333"><img loading="lazy" src="http://x/a.png">' \
		"$(cat "$SHUNIT_TMPDIR/page")"
}

testTags() {
	{
		printf 'a\tA\ta\t\t\tnote-taking,X y,\t\t2026-12-01\t<b>\n'
		printf 'b\tB\tb\t\t\tx Y,\t\t\t\t\t\thttps://x.y\n'
	} > "$SHUNIT_TMPDIR/tagged"
	run_awk tags -v show=records "$SHUNIT_TMPDIR/tagged" > "$SHUNIT_TMPDIR/tags"
	assertEquals "tags/index|Tags|1
tags/note-taking|note-taking|1
tags/x-y|X y|1" "$(wak -F'\t' '{ print $1 "|" $2 "|" $14 }' "$SHUNIT_TMPDIR/tags")"
	assertEquals '<ul class="folder">
<li><a href="/tags/note-taking.html">note-taking</a> (1)</li>
<li><a href="/tags/x-y.html">X y</a> (2)</li>
</ul>' "$(run_awk tags -v show=index "$SHUNIT_TMPDIR/tags" "$SHUNIT_TMPDIR/tagged")"
	assertEquals '<ul class="folder">
<li><a href="/a.html">A</a> <time datetime="2026-12-01">2026-12-01</time><p>&lt;b&gt;</p></li>
</ul>
<h2>Saved from others</h2>
<ul class="folder">
<li><a href="/b.html">B</a></li>
</ul>' "$(run_awk tags -v show=notes -v current=tags/x-y "$SHUNIT_TMPDIR/tagged")"
	assertEquals "tag w/o page gets no link" \
		'<a class="p-category" rel="tag" href="/tags/x-y.html">X y</a> <span class="p-category">secret</span> ' \
		"$(run_awk tags -v show=links -v tags="X y,secret," "$SHUNIT_TMPDIR/tags")"
}

testPermalinks() {
	record() { printf '%s\t%s\t\t\t\t\t\t\t\t%s\n' "$1" "$2" "$3"; }
	{
		record d/a "A & b" 7x
		record c C ""
	} > "$SHUNIT_TMPDIR/ids"
	run_awk permalinks -v dir="$SHUNIT_TMPDIR" -v base=http://x "$SHUNIT_TMPDIR/ids"
	assertContains "$(cat "$SHUNIT_TMPDIR/7x.html")" '<link rel="canonical" href="http://x/d/a.html">
<meta http-equiv="refresh" content="0; url=/d/a.html">
<p><a href="/d/a.html">A &amp; b</a></p>'
	record e E 7x >> "$SHUNIT_TMPDIR/ids"
	assertStops "same id: /d/a.html + /e.html" run_awk permalinks -v dir="$SHUNIT_TMPDIR" "$SHUNIT_TMPDIR/ids"
	record e E ../e > "$SHUNIT_TMPDIR/ids"
	assertStops "cant be an address: ../e" run_awk permalinks -v dir="$SHUNIT_TMPDIR" "$SHUNIT_TMPDIR/ids"
}

testCodeColors() {
	colors=$(printf '%s\n' '```sh' "# it's <b>" 'for i in $in "a # b' 'c" x#y 12' '```' '```text' 'if "a"' '```' |
		lowdown -Thtml | run_awk code | sed 's/<span class="\([a-z]\)[a-z]*">/[\1 /g; s/<\/span>/]/g')
	assertEquals '<pre><code class="language-sh">[c # it'"'"'s &lt;b&gt;]
[k for] i [k in] $in [s &quot;a # b]
[s c&quot;] x#y [n 12]
</code></pre>
<pre><code class="language-text">if "a"
</code></pre>' "$colors"
}

testSearchTexts() {
	printf '%s\n' '<h2 id="a">A</h2>' '<p>on<b>e</b> &#38;lt; caf&#233;</p>' '<svg><title>x</title>' '<text>y</text>' '</svg>' |
		run_awk text -v page=raw/a > "$SHUNIT_TMPDIR/texts"
	echo '<p>unlisted</p>' | run_awk text -v page=secret >> "$SHUNIT_TMPDIR/texts"
	assertEquals '{"/raw/a.html":" A one &lt; café "}' \
		"$(jq -nc -L $site --rawfile pages "$pages" --rawfile texts "$SHUNIT_TMPDIR/texts" -f $site/search.json.jq)"
}

# message + failed exit
assertStops() { # message command...
	message=$1
	shift
	output=$("$@" < /dev/null 2>&1)
	assertNotEquals "exit status: $message" 0 $?
	assertContains "$output" "$message"
}

testMistakesStopBuild() {
	echo @mian@ > "$SHUNIT_TMPDIR/template"
	assertStops "cant read $SHUNIT_TMPDIR/mian.html" run_awk include -v dir="$SHUNIT_TMPDIR" -v template=1 "$SHUNIT_TMPDIR/template"
	echo '<p>zzembed99zz</p>' > "$SHUNIT_TMPDIR/body"
	assertStops "cant read $SHUNIT_TMPDIR/embed99" run_awk include -v dir="$SHUNIT_TMPDIR" "$SHUNIT_TMPDIR/body"
	assertStops "cant read /nope" prepare html -v published=/nope
	assertStops "cant read /nope" run_awk gmi -v labels=/nope
	assertStops "cant show explorrer" run_awk tree -v show=explorrer "$pages"
	assertStops "cant show tagz" run_awk tags -v show=tagz "$pages"
	assertStops "no page column titel" run_awk page-field -v page=index -v column=titel "$pages"
	assertStops "no page column titel" run_awk pages-without -v column=titel "$pages"
}

# unpublished = left out on purpose, says nothing
testLostLinks() {
	printf 'd/x\tX\n' > "$SHUNIT_TMPDIR/published"
	printf '/d/x.md\n/d/secret.md\n/d/pic.png\n' > "$SHUNIT_TMPDIR/vault"
	: > "$SHUNIT_TMPDIR/lost"
	printf '%s\n' '[a](x.md) [b](secret.md) [c](nope.md) [d](https://x.y/z.md)' '' '![[x]]' '' '![[secret]]' '' '![[pic.png|20]]' '' \
		'![[gone#a]]' '' 'text ![[x]]' '' '`[e](code.md)`' |
		prepare html -v srcdir=d -v published="$SHUNIT_TMPDIR/published" -v vault="$SHUNIT_TMPDIR/vault" \
			-v lost="$SHUNIT_TMPDIR/lost" -v from=/d/n -v embeds=/dev/null > /dev/null
	assertEquals '/d/n: no such file: nope.md
/d/n: image needs ![text](path): ![[pic.png|20]]
/d/n: no such file: ![[gone#a]]
/d/n: embed needs its own line: ![[x]]' "$(cat "$SHUNIT_TMPDIR/lost")"
}

testGemtextLinks() {
	printf '/a.gmi\tfirst\n/a.gmi\t**second**\n' > "$SHUNIT_TMPDIR/labels"
	gemtext=$(printf '%s\n' '=> /a.gmi' '=> /a.gmi' '=> /b.gmi own text' '```' '=> /a.gmi' '```' | run_awk gmi -v labels="$SHUNIT_TMPDIR/labels")
	assertEquals '=> /a.gmi first
=> /a.gmi second
=> /b.gmi own text
```
=> /a.gmi
```' "$gemtext"
	assertEquals '[1|first|/a.gph|server|port]
[1|second|/a.gph|server|port]
[1|own text|/b.gph|server|port]
[i|=> /a.gmi|Err|server|port]
[h|x/y|URL:https://x.y|server|port]
[I|/p.png|/p.png|server|port]' "$(printf '%s\n=> https://x.y x|y\n=> /p.png\n' "$gemtext" | run_awk gph)"
}

testGraphData() {
	printf 'raw/a\traw/b\n' > "$SHUNIT_TMPDIR/edges"
	assertEquals '<ul>
<li><a href="/raw/a.html">2 a</a></li>
</ul>' "$(run_awk graph-list -v current=raw/b "$pages" "$SHUNIT_TMPDIR/edges")"
	assertEquals '<ul>
<li><a href="/raw/a.html">2 a</a><ul><li><a href="/raw/b.html">10 b</a></li></ul></li>
</ul>' "$(run_awk graph-list "$pages" "$SHUNIT_TMPDIR/edges")"
	assertEquals '[{"id":"raw/a","title":"2 a"},[[3,2]]]' \
		"$(jq -nr -L $site --rawfile pages "$pages" --rawfile edges "$SHUNIT_TMPDIR/edges" -f $site/graph.json.jq | jq -c '[.nodes[3], .links]')"
}

testAddresses() {
	assertEquals "/a-b/c.md${tab}v/A b/C!.md" "$(echo 'v/A b/C!.md' | run_awk addresses -v root=v/)"
	assertEquals "a-b/c.base|C|v/A b/C.base|1" \
		"$(echo 'v/A b/C.base' | run_awk documents -v root=v/ | jq -Rrs -L $site 'include "lib"; page_records[] | "\(.page)|\(.title)|\(.file)|\(.unlisted)"')"
}

testCanvas() {
	cat > "$SHUNIT_TMPDIR/c.canvas" << 'CANVAS'
{"nodes": [
{"id": "1", "type": "file", "file": "Raw/b.md", "x": 0, "y": 0, "width": 100, "height": 50},
{"id": "2", "type": "file", "file": "Raw/secret.md", "x": 0, "y": 100, "width": 100, "height": 50},
{"id": "3", "type": "file", "file": "Raw/My Pic.PNG", "x": 0, "y": 200, "width": 100, "height": 50}],
"edges": [{"id": "e", "fromNode": "1", "toNode": "2", "label": "to"}]}
CANVAS
	canvas() { jq -r -L $site --arg ext "$1" --arg id i --rawfile published "$pages" --rawfile pages "$pages" --slurpfile texts /dev/null -f $site/canvas.jq "$SHUNIT_TMPDIR/c.canvas"; }
	assertEquals '=> /raw/b.gmi 10 b

unpublished note

=> /raw/my-pic.png image

## Connections

* 10 b -> unpublished note (to)' "$(canvas gmi)"
	html=$(canvas html)
	assertContains "$html" '<p><a href="/raw/b.html">10 b</a></p>'
	assertContains "$html" '<img loading="lazy" src="/raw/my-pic.png" alt="">'
	assertNotContains "name of unpublished note" "$html" secret
}

page_column_names() { sed -n 's/^BEGIN { name_page_columns("\(.*\)") }$/\1/p' $site/lib.awk | tr ' ' '\n'; }

# lists that awk, jq + sh each need own copy of
testCopiesAgree() {
	names=$(page_column_names | paste -s -)
	assertEquals "lib.jq columns" true "$(printf '%s\n' "$names" | jq -Rs -L $site 'include "lib"; page_records[0] | length == 15 and all(to_entries[]; .key == .value)')"
	eval "$(sed -n '/^read_page_record() {/,/^}/p' $site/build.sh)"
	sep=$(printf '\037')
	read_page_record << RECORD
$(printf '%s' "$names" | tr '\t' "$sep")
RECORD
	for name in page title path tags created modified description id lang source file note_author; do
		assertEquals "read_page_record" "${name#note_}" "$(eval "echo \$$name")"
	done
	for address in 'A b/C!d_é.MD' x.JPEG y.svg z.pngs; do
		assertEquals "$address" "$(echo "$address" | run_awk addresses | cut -f 1)" "$(jq -nr -L $site --arg a "$address" 'include "lib"; "/" + ($a | slug)')"
	done
	images='png|jpe?g|webp|gif|svg|avif'
	assertEquals "image types, once in lib.awk + once in lib.jq" "$site/lib.awk
$site/lib.jq" "$(grep -rlF "$images" $site)"
}

# rules grep can check
testCodeConventions() {
	page_column_names > "$SHUNIT_TMPDIR/names"
	assertEquals "column name lib.awk doesnt know" "" \
		"$(grep -ohE 'page_column\["[a-z]+"\]' $site/*.awk | cut -d '"' -f 2 | sort -u | grep -vxFf "$SHUNIT_TMPDIR/names")"
	assertEquals "marks typed out outside of lib.awk" $site/lib.awk "$(grep -rlE 'zz(fold|embed)' $site)"
	assertEquals "page columns as numbers" "" "$(grep -nE '\$1[0-9]|\.\[[0-9]+\]' $site/*.awk $site/*.jq $site/build.sh | grep -v '\.\[0:')"
	assertEquals "url check typed out" $site/lib.awk "$(grep -lF '[a-z][a-z0-9+.-]*:/' $site/*.awk)"
	assertEquals "em dashes" "" "$(grep -rn "$(printf '\342\200\224')" $site)"
}

. shunit2
