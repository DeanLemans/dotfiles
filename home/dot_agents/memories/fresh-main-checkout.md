---
name: fresh-main-checkout
description: work in the main checkout w/ absolute paths, read files fresh, leave Deans uncommitted work alone
metadata:
  type: feedback
---

- Dean looks at the main checkout (lazygit at the repo root). A Delta worktree is stale: read + edit + commit in the main checkout w/ absolute paths, unless Dean says otherwise. cwd resets between calls.
- Dean edits files himself between turns. Re-read before editing or analysing, never work from memory, an old summary or an old worktree.
- Memories say what was true when written. Files disagree: files win, update the memory.
- Never commit, stash or discard his uncommitted work ([[git-workflow]]).

**Why:** "i dont see the changes in lazygit" many times; "are you using fucking memories? your shit is not up to date"; "READ EVERYTHING FRESH DIPSHIT" (2026-11-26).
**How to apply:** check `pwd` at the start, `.delta/worktrees/` in it = not the main checkout.
