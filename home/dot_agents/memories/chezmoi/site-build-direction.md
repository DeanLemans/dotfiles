---
name: site-build-direction
description: "goals + constraints for the dotfiles site build (site/), no node, weigh before picking tools"
metadata:
  node_type: memory
  type: project
  originSessionId: 2e85b3bf-d499-43da-84cb-79dbe307c9de
  modified: 2026-12-07T12:33:18.594Z
---

Dean wants the server site build (`site/`) extensible. Baseline: semantic html, microformats, aria. Also wanted: json-ld, mermaid, obsidian bases, graph, embeds like `![thing.bases]`, json canvas. Dean likes suckless.

- **No Node.js, no javascript tooling.** Exceptions: small browser scripts in `site/theme/`, self hosted force-graph, and pele at build time.
- Mermaid = `site/mermaid.js` run by quickjs (`qjs`) + pele, at build time, browsers get plain svg. Dean picked this 2026-12-24 over own awk + graphviz (less own code, no node). Path in `$PELE`.
- Feed = atom at `/index.xml` (not rss) + json feed, ids = `/id/<uid>.html`.
- Prefers sh/awk + css + small libraries over a rewrite in a big language.

All implemented 2026-12-07 (Bases + canvas only cover what the vault used then). Local build on the main pc: needs lowdown, lychee, `qjs` (arch: quickjs-ng), force-graph in `~/.local/share/force-graph`, pele via `$PELE`.

**Why:** "node is to heavy and fuck javascript, i only use it bc i have to" (2026-12-07), after a short try with TypeScript stripped by node.
**How to apply:** check any site build change or tool pick against these. Say up front when smth pulls in a new runtime.
