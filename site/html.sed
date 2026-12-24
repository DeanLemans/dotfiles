# lowdown html > valid + accessible
s|<\([bh]r\) */>|<\1>|g
# img + input
s|<\(i[mn][gp][^>]*"\) */>|<\1>|g
s|<input type="checkbox"|<input type="checkbox" disabled|g
# label = task text on same line, inside its <p>
s|\(<input type="checkbox"[^>]*>\)<p>|<p>\1|
/<input type="checkbox"/{
	s|<input.*|<label>&</label>|
	s|\(</li>\)</label>$|</label>\1|
	s|\(</p>\)</label>|</label>\1|
}
s|<th>|<th scope="col">|g
s|<table>|<div class="scroll"><table>|g
s|</table>|</table></div>|g
# no list inside <p>
s|</ul></p>|</ul>|g
s|</ol></p>|</ol>|g
# lazy ∵ goes over tor
s|<img |<img loading="lazy" decoding="async" |g
s|<iframe |<iframe loading="lazy" |g
# embeds cant send visitors to another page
/<iframe[^>]* sandbox/!s|<iframe |<iframe sandbox="allow-scripts allow-same-origin allow-popups" |g
# title = name of its site
s|\(<iframe[^>]*\) title=""|\1|g
/<iframe[^>]* title=/!s|<iframe\([^>]* src="[a-z]*://\([^/"]*\)\)|<iframe title="\2"\1|g
s|<div class="footnotes">|<div class="footnotes" role="doc-endnotes" aria-label="cool footnotes">|
s|rel="footnote"|role="doc-noteref"|g
s|rev="footnote"|role="doc-backlink" aria-label="back to txt"|g
