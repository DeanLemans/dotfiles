---
name: ci-godot-version-mismatch
description: CI + editor both on Godot 4.8 since 2026-12-14; what breaks when CI lags the editor
metadata:
  type: project
---

CI (.github/workflows/godot-ci.yaml) uses barichello/godot-ci:4.8 since 2026-12-14 (8c52c99), before that 4.7.2 on purpose.

Only when CI ever lags the editor again: 4.8 saves `PackedScene` export props as inline `[sub_resource type="PackedScene"]` + a `[resource]` marker, and some scenes as `format=5`. 4.7 cant read those > menus dont load on the web build. Fix = point them back at ExtResources, like 9b78f23.

**Why:** cost 2 fix rounds (2026-11-19, 11-30, first one got lost in a history rewrite).
**How to apply:** CI web build shows tscn "Unknown tag" errors > grep `^\[sub_resource type="PackedScene"` + `format=[45]` in .tscn outside addons. Unused-ext cleanup: match ` id="`, not `uid="`.
