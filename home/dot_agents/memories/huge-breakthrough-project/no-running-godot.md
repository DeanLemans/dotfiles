---
name: no-running-godot
description: running godot 4.8 is allowed, but on a copy + --offline, never in Deans checkout
metadata:
  type: feedback
---

- Godot 4.8 may be run whenever needed, screenshots + GUT too ("your allowd to use godot 4.8 whenever you want", 2026-12-24). Replaces the old "never run it" rule.
- Always on a copy: rsync the repo to scratch, own `XDG_DATA_HOME`. Running it in the main checkout rewrites `.godot/` caches while Dean has the editor open.
- `--offline`, else it joins the live SpacetimeDB server: `gamescope --backend headless -- godot --path <copy> -- --offline`. GUT: headless w/o `--offline` (skips net itself).
- The `godot` MCP server (godot-mcp-runtime) can run it, take screenshots + press input. Also on the copy.
- Dont start Deans own editor.

**Why:** headless runs were stopped in november ∵ caches + live server + time (2026-11-12, 11-25).
**How to apply:** which binary: `godot --version`, else newest `~/Downloads/Godot_v4.8*`.
