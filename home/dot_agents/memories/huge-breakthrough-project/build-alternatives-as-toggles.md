---
name: build-alternatives-as-toggles
description: when I offer look/feel variants (highlight style, hud layout), Dean wants all of them built + switchable via export, not one picked
metadata:
  type: feedback
---

When I list visual/feel alternatives for one feature, Dean often answers "make it configurable for all options which i then can toggle". Build every variant behind 1 `@export` (enum/bool) on the widget, default = my recommendation.

**Why:** playtest pass 2026-12-10: picked glow but asked for glow/outline/pulse switchable, + "do all but make it configurable" for the controls HUD extras.
**How to apply:** for look/feel choices, offer "all, switchable" as an option up front. Not for architecture choices, those still get 1 pick ([[how-to-answer]]).
