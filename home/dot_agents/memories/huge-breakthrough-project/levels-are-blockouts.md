---
name: levels-are-blockouts
description: levels in this game are blockouts, plain rotated boxes + labels; no environment decoration unless Dean asks
metadata:
  type: feedback
---

- Level geometry = plain `CSGBox3D` blocks, rotated where needed, each w/ a label (`mods/core/base/entities/block_label.tscn`). No scenery (trunks, roots, ribs, banks) to fill space.
- "improve the layout" means moving/rotating blocks, not decorating.
- Particles (mist, leaves, dust) are fine.

**Why:** "did i ask you to fill the scenes in with decoration?? they need to be blockouts and simple shit, just simple blocks you rotate, and slap a label on them" (2026-12-23), after 392fc7f filled the levels w/ cones.
**How to apply:** new level piece > box + label. Related: [[hands-off-folders]], [[showcase-scene]].
