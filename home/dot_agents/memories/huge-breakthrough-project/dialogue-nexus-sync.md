---
name: dialogue-nexus-sync
description: dialogue text syncs both ways between game .dialogue and character/thing notes in nexus; script, workflow, rules when editing lines
metadata:
  type: project
---

- `nexus/.github/sync_dialogue.py` + `.github/workflows/sync-game-dialogue.yml`: text of `.dialogue` + non-showcase journal pages <-> `## lines` in `characters/*.md` + `things/*.md`. Game decides which lines exist, text can change on both sides.
- Frontmatter `lines: [cassie, world/idol]` = which cues a note holds. New cue in world/tutorial/hedgerow, new `.dialogue` or journal page needs a note, else the sync fails.
- Text at last sync = branch `dialogue-sync` in nexus (`last_synced.json`). Changed on both sides = error, nothing overwritten.
- Keep `[ID:...]` when rewording a line, remove it only w/ the line. Script adds missing ones.
- `voice` (Dean + Erins own example lines), `wants`, `text: needs rewrite` in the character notes: read them before writing dialogue.
- Notes are for reading: bold speaker, conditions in words (`READABLE` in script, new game function = add 1 there, else it shows as code), `*x*`/`**x**` = `[i]`/`[b]`. New note needs `cssclasses: [dialogue]` (snippet `content/.obsidian/snippets/dialogue.css`).
- `% => cue` is a random jump, not a line: an ID there breaks the file, GUT doesnt catch it, only "errors found in" in the import log.

**Why:** Erin + Dean write in obsidian (2026-12-24).
**How to apply:** before editing dialogue check the notes + `git fetch` both repos. Related: [[dialogue-style]], [[design-doc-rules]].
