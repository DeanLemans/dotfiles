#!/bin/sh
# awk + jq of site/ w/ small input, no lowdown/vault/build needed
site=site
tab=$(printf '\t')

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

prepare() { # html|gmi, note on stdin
	wak -v ext="$1" -v published=/dev/null -v assets=/dev/null -v labels=/dev/null \
		-f $site/lib.awk -f $site/prepare.awk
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
		wak -f $site/callouts.awk << 'HTML'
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
		'<h2 id="c">C</h2>' | wak -f $site/toc.awk)"
	assertEquals "" "$(echo '<h2 id="a">A</h2>' | wak -f $site/toc.awk)"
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
		wak -f $site/footnotes.awk)"
}

testZoom() {
	zoomed=$(echo '<p><img src="/a.png" alt=""> <a href="/x"><img src="/b.png"></a></p>' | wak -f $site/zoom.awk)
	assertContains "$zoomed" 'popovertarget="zoom1" aria-label="Enlarge image"><img src="/a.png" alt=""></button><span popover'
	assertContains "in a link: as it was" "$zoomed" '<a href="/x"><img src="/b.png"></a>'
	card='<div class="canvas"><div><img src="/a.png"></div></div>'
	assertEquals "$card" "$(echo "$card" | wak -f $site/zoom.awk)"
}

testFolders() {
	assertEquals "raw/moc/index${tab}MOC${tab}Raw/MOC/index" \
		"$(wak -f $site/folders.awk "$SHUNIT_TMPDIR/all" "$pages" | cut -f 1-3)"
	assertEquals '
## In this folder

* MOC/
=> /raw/a.gmi 2 a
=> /raw/b.gmi 10 b' "$(wak -v show=folder -v ext=gmi -v current=raw/index -f $site/lib.awk -f $site/tree.awk "$pages")"
}

testBreadcrumbs() {
	assertEquals '<nav aria-label="Breadcrumbs"><p><a href="/index.html">Home</a> / <a href="/raw/index.html">Raw &amp; co</a> / MOC</p></nav>' \
		"$(wak -v show=breadcrumbs -v current=raw/moc/c -f $site/lib.awk -f $site/tree.awk "$pages")"
	assertEquals "" "$(wak -v show=breadcrumbs -v current=index -f $site/lib.awk -f $site/tree.awk "$pages")"
}

testFeeds() {
	rss=$(LC_ALL=C jq -nr --rawfile pages "$pages" --arg base http://x --arg sitename "D's" \
		--argjson items 25 -f $site/index.xml.jq)
	assertEquals "newest first" "<link>http://x/raw/a.html</link>" "$(printf '%s\n' "$rss" | grep '<link>' | sed -n 2p)"
	assertContains "$rss" "<pubDate>Thu, 03 Dec 2026 00:00:00 +0000</pubDate>"
	assertContains "$rss" "<title>Raw &amp; co</title>"
	assertEquals 5 "$(jq -nr --rawfile pages "$pages" --arg base http://x -f $site/sitemap.xml.jq | grep -c '<loc>')"
}

mermaid() { # lines of diagram > dot input/error
	printf '<pre><code class="language-mermaid">flowchart LR\n%s\n</code></pre>\n' "$1" |
		PATH=$SHUNIT_TMPDIR/bin:$PATH wak -v dir="$SHUNIT_TMPDIR" -v page=p -f $site/lib.awk -f $site/mermaid.awk 2>&1 &&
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

. shunit2
