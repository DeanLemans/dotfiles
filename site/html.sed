# lowdown html > valid + accessible
s|<input type="checkbox"|<input type="checkbox" disabled|g
s|<th>|<th scope="col">|g
s|<table>|<div class="scroll"><table>|g
s|</table>|</table></div>|g
# no list inside <p>
s|</ul></p>|</ul>|g
s|</ol></p>|</ol>|g
# lazy ∵ goes over tor
s|<img |<img loading="lazy" decoding="async" |g
s|<iframe |<iframe loading="lazy" |g
# title = name of its site
s|\(<iframe[^>]*\) title=""|\1|g
/<iframe[^>]* title=/!s|<iframe\([^>]* src="[a-z]*://\([^/"]*\)\)|<iframe title="\2"\1|g
s|<div class="footnotes">|<div class="footnotes" role="doc-endnotes" aria-label="Footnotes">|
s|rel="footnote"|role="doc-noteref"|g
s|rev="footnote"|role="doc-backlink" aria-label="Back to the text"|g
