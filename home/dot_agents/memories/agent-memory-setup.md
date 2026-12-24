---
name: agent-memory-setup
description: where memories + skills live, their format, how they get synced
metadata:
  type: reference
---

- All agents use `~/.agents/` (`CLAUDE_CONFIG_DIR=~/.agents`). Never create or use `~/.claude`. Its in chezmoi as `dot_agents/`.
- Root `memories/*.md` = global, loaded in EVERY session ∴ only rules that count everywhere, short. Rest goes in `memories/<project>/` (`.path` holds the project path relative to `$HOME`).
- One memory per file, kebab-case file name = `name:`, frontmatter + **Why:** + **How to apply:**, Dean in 3rd person, "I" = the agent, no em dashes or apostrophes. Index line in the project folders MEMORY.md, root has none.
- How the linking works (scripts, watcher, hook): `memories/chezmoi/link-agents.md`.

**Why:** Dean wanted memories AI agnostic + synced to all machines via chezmoi (2026-11-27), and trimmed (2026-12-25).
**How to apply:** first look if a memory about it exists, update that one. After saving, remind Dean to `chezmoi re-add` (new files: `chezmoi add`).
