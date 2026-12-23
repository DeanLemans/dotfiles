# pages.tsv + edges > data for theme/graph.js
def rows: split("\n") | map(select(. != "") | split("\t"));
{nodes: [$pages | rows[] | {id: .[0], title: .[1]}],
 links: [$edges | rows[] | {source: .[0], target: .[1]}]}
