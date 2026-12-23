
# name > address, canvas.jq has the same
function slug(s) {
	s = tolower(s)
	gsub(/ /, "-", s)
	gsub(/[^a-z0-9._\/-]/, "", s)
	return s
}

# 'it''s' > it's
function unquote(s) {
	if (s ~ /^'.*'$/) {
		s = substr(s, 2, length(s) - 2)
		gsub(/''/, "'", s)
	} else if (s ~ /^".*"$/) {
		s = substr(s, 2, length(s) - 2)
		gsub(/\\"/, "\"", s)
	}
	return s
}

function esc(s) {
	gsub(/&/, "\\&amp;", s)
	gsub(/</, "\\&lt;", s)
	gsub(/>/, "\\&gt;", s)
	gsub(/"/, "\\&quot;", s)
	return s
}
