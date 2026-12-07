# a json canvas (jsoncanvas.org) > html: boxes at their coordinates + svg lines, or gemtext
#   jq -r --arg ext html|gmi --arg id <unique on the page> --rawfile published <list> \
#      --rawfile pages pages.tsv --slurpfile texts <{node id: rendered text}> -f canvas.jq file.canvas
# a file node of a note that is not published shows no name
def slug: ascii_downcase | gsub(" "; "-") | gsub("[^a-z0-9._/-]"; "");
def rows: split("\n") | map(select(. != "") | split("\t"));
($published | split("\n")) as $public
| ($pages | rows | map({(.[0]): .[1]}) | add // {}) as $titles
| ($texts | add // {}) as $text
| def key: .file | slug | sub("\\.md$"; "");
  def is_image: .file | ascii_downcase | test("\\.(png|jpe?g|webp|gif|svg|avif)$");
  def is_public: ("/" + key) as $path | $public | index([$path]) != null;
  def name: key as $key | $titles[$key] // (.file | split("/") | last | sub("\\.(md|base|canvas)$"; ""));
  def card_name:
	if .type == "text" then (.text | split("\n") | map(gsub("^[#>*\\- \\t]+|[*_`\\[\\]]"; "")) | map(select(. != "")) | first // "empty card") | .[0:60]
	elif .type == "link" then .url
	elif .type == "group" then .label // "group"
	elif is_image then "image"
	elif is_public then name
	else "unpublished note" end;
  def color_class: if (.color // "") | test("^[1-6]$") then " c" + .color else "" end;
  def color_style: if (.color // "") | test("^#[0-9a-fA-F]{6}$") then ";--color:" + .color else "" end;
  (.nodes // []) as $nodes
| (.edges // []) as $edges
| ($nodes | map({(.id): .}) | add // {}) as $node
| if $ext == "gmi" then
	($nodes | sort_by(.y, .x)[]
	 | if .type == "text" then $text[.id], ""
	   elif .type == "link" then "=> " + .url, ""
	   elif .type == "group" then "## " + card_name, ""
	   elif is_image then "=> /" + (.file | slug) + " image", ""
	   elif is_public then "=> /" + key + ".gmi " + name, ""
	   else card_name, "" end),
	(if $edges == [] then empty else
		"## Connections", "",
		($edges[] | "* " + ($node[.fromNode] | card_name) + " -> " + ($node[.toNode] | card_name)
			+ (if .label then " (" + .label + ")" else "" end))
	 end)
  elif $nodes == [] then "<p>Empty canvas</p>"
  else
	(($nodes | map(.x) | min) - 40) as $left
	| (($nodes | map(.y) | min) - 40) as $top
	| (($nodes | map(.x + .width) | max) - $left + 40) as $width
	| (($nodes | map(.y + .height) | max) - $top + 40) as $height
	| def box: "left:\(.x - $left)px;top:\(.y - $top)px;width:\(.width)px;height:\(.height)px" + color_style;
	  # where a line leaves a box, and the direction it leaves in
	  def anchor($side):
		if $side == "top" then {x: (.x + .width / 2), y: .y, dx: 0, dy: -1}
		elif $side == "bottom" then {x: (.x + .width / 2), y: (.y + .height), dx: 0, dy: 1}
		elif $side == "left" then {x: .x, y: (.y + .height / 2), dx: -1, dy: 0}
		else {x: (.x + .width), y: (.y + .height / 2), dx: 1, dy: 0} end;
	"<div class=\"canvas\" tabindex=\"0\" role=\"group\" aria-label=\"canvas\">",
	"<div class=\"canvas-board\" style=\"width:\($width)px;height:\($height)px;zoom:\([1200 / $width, 0.5] | max | [., 1] | min)\">",
	($nodes[] | select(.type == "group")
	 | "<div class=\"group\(color_class)\" style=\"\(box)\"><span class=\"group-label\">\(.label // "" | @html)</span></div>"),
	"<svg width=\"\($width)\" height=\"\($height)\" viewBox=\"\($left) \($top) \($width) \($height)\" aria-hidden=\"true\">",
	"<defs><marker id=\"\($id)\" viewBox=\"0 0 10 10\" refX=\"9\" refY=\"5\" markerWidth=\"7\" markerHeight=\"7\" orient=\"auto-start-reverse\"><path d=\"M0 0L10 5L0 10z\"/></marker></defs>",
	($edges[]
	 | . as $edge
	 | ($node[.fromNode] | anchor($edge.fromSide // "right")) as $a
	 | ($node[.toNode] | anchor($edge.toSide // "left")) as $b
	 | "<g class=\"\(color_class)\" style=\"\(color_style | ltrimstr(";"))\"><path d=\"M\($a.x) \($a.y)C\($a.x + 80 * $a.dx) \($a.y + 80 * $a.dy) \($b.x + 80 * $b.dx) \($b.y + 80 * $b.dy) \($b.x) \($b.y)\""
	   + (if $edge.fromEnd == "arrow" then " marker-start=\"url(#\($id))\"" else "" end)
	   + (if ($edge.toEnd // "arrow") == "arrow" then " marker-end=\"url(#\($id))\"" else "" end)
	   + "/>"
	   + (if $edge.label then "<text x=\"\(($a.x + $b.x) / 2)\" y=\"\(($a.y + $b.y) / 2)\">\($edge.label | @html)</text>" else "" end)
	   + "</g>"),
	"</svg>",
	($nodes | map(select(.type != "group")) | sort_by(.y, .x)[]
	 | "<div class=\"card\(color_class)\" style=\"\(box)\">",
	   (if .type == "text" then $text[.id]
		elif .type == "link" then
			if .url | test("^https?://") then "<p><a href=\"\(.url | @html)\">\(.url | @html)</a></p>"
			else "<p>\(.url | @html)</p>" end
		elif is_image then "<img loading=\"lazy\" src=\"/\(.file | slug)\" alt=\"\">"
		elif is_public then "<p><a href=\"/\(key).html\">\(name | @html)</a></p>"
		else "<p>unpublished note</p>" end),
	   "</div>"),
	"</div>",
	"</div>",
	(if $edges == [] then empty else
		"<details><summary>Connections</summary><ul>",
		($edges[] | "<li>\($node[.fromNode] | card_name | @html) to \($node[.toNode] | card_name | @html)"
			+ (if .label then ": \(.label | @html)" else "" end) + "</li>"),
		"</ul></details>"
	 end)
  end
