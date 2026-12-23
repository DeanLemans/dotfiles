# pages.tsv + edges > data for theme/graph.js. links = numbers of nodes ∵ addresses are long
include "lib";
[$pages | page_records[] | {id: .page, title}] as $nodes
| ($nodes | to_entries | map({(.value.id): .key}) | add) as $number
| {$nodes, links: [$edges | rows[] | map($number[.])]}
