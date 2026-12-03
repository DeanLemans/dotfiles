---
name: tool-research-lists
description: when listing tools/libs/addons for Dean, give clickable markdown links + include maintained forks of dead originals
metadata:
  type: feedback
---

- Every item gets a clickable markdown link to its source repo: `[name](https://github.com/owner/repo)`. No bare urls, no "Sources" dump at the end instead.
- Forks count. If the original is dead and a fork is actively maintained, list the fork (with link). Dont drop smth just bc its a fork.
- Dean wants AI-generated projects ("ai slop") filtered out. Signs: `.cursor/`, `CLAUDE.md`, `AGENTS.md` in repo, AI co-author commits, AI-style READMEs.

**Why:** "i said give direct source links dipshit where i can click on it, and it doesnt matter if they are forks" (2026-12-02, godot plugin manager research).
**How to apply:** for fork activity w/o gh/api, scrape `github.com/<repo>/forks?sort_by=last_updated` + `<repo>/commits.atom`.
