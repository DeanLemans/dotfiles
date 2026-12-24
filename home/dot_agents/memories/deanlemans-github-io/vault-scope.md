---
name: vault-scope
description: vault work = content/ only; ignore .obsidian + quartz/publish (incl. publish flags, privacy, licensing, broken links) when reviewing notes; read vault rules/colophon/lifecycle first
metadata:
  node_type: memory
  type: feedback
  originSessionId: fdf8937b-2540-4c86-a505-f155e2d11215
  modified: 2026-12-12T23:58:07.783Z
---

- The vault is `content/`. When reviewing or analysing notes, look only there and ignore `.obsidian` + quartz/publish stuff (Dean says "ignore quartz completely" often).
- That includes publishing + privacy: in reviews never flag publish/unlisted flags, "hidden" notes that are published, private info (names, network details) or clipping licensing. Dean decides that himself ("ignore 1, also in future", 2026-12-13).
- Also never flag broken/dead links (missing targets, bad link paths, error-page reference titles) in reviews ("alsso ignore 2 in the future", 2026-12-13).
- `content/.trash`: no edits, deletes, moves or link updates, exclude it from every grep/find/scan. `content/Plugin data/`: plugin history, gitignored ∴ damage is invisible in git status, exclude it in every vault-wide script. Obsidian is often open + its rename plugins react to outside renames ∴ re-verify after bulk renames.
- Commits go on `v5` in the main checkout, no separate branches, only when asked ([[fresh-main-checkout]], [[git-workflow]]).
- Obsidian/quartz **config** tasks are separate: when Dean asks to configure plugins, graph or quartz, editing their settings is the task ([[only-do-what-was-asked]]). Plugin data stays off limits.
- Conventions live in 3 notes: vault rules, colophon, note lifecycle. Read them fresh before structural work, they win over these memories. Put new vault-wide rules there only when asked.
- `static_files` is the attachment folder, it wins over plugin settings.
- Focus is extracting from what already exists, not writing new notes.
- "see also / related / references / sources" were conflated; a note in archive/clipping counts as a reference. Skip school notes for that kind of pass.

**Why:** repeated corrections while reviewing the vault (2026-11-16..26).
**How to apply:** see also [[vault-edits-no-own-writing]].
