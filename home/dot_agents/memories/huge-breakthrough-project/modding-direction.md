---
name: modding-direction
description: decisions + why behind the mod system; how it works is in the TDD (Modding) + scripts/mods/
metadata:
  type: project
---

How it works now: TDD section Modding + `scripts/mods/`. Here only what Dean decided and why.

- Game code stays `.gd`, dont re-suggest switching it to `.sgd`: no debugger, undocumented feature support, GDExtension on web needs threads + headers github pages cant send.
- Base game = core mods on the same ModApi as third-party ones (bevy-like, no ECS). Mods can add AND replace/disable core stuff (total conversions). Core capabilities are replaceable, not removable.
- 1 giant ModApi, no stability promised, methods tagged by access level. `mod.cfg` = only source of truth, 1 file per mod. Hooks = signals only to start.
- Conflicts: core vs core fails loudly, general vs general warns, general over core = intended. Save w/ missing core mod fails loudly, w/ missing general mod loads + keeps the unknown data + warns.
- New mods are OFF by default, popup asks to enable (code ones w/ a warning). `mod.cfg` of general mods gets pre-scanned ∵ ConfigFile accepts Object(...) = code. No dialogue in data mods for now.
- Levels talk to rules via facts/groups, not signal wiring ∵ placeholder signal sources print load errors.
- Tuning: every system gets a Profile resource, `user://tuning.cfg` is applied last. Dean wants the game largely data-driven.
- `replace_scene` via take_over_path not done on purpose: patches/scripts are keyed by id ∴ no less code.
- Web = easy playtesting + perf testing, code mods off there.
- godot-sandbox **editor plugin** is disabled (6c74940), files + plug.gd entry stay, Dean wants to enable it later. "disable" = turn off, NOT remove files (I removed the addon, Dean was angry). Game code has no hard deps on it.
- Open: core mod granularity (decide after porting a few), steam/mod.io converters (need SDKs, no install w/o yes).

**Why:** brainstorm 2026-12-02..09, singleplayer only for now, scope as big as possible.
**How to apply:** check the code + nexus TDD for what exists. Related: [[code-rules]], [[design-doc-rules]].
