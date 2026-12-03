---
name: agent-memory-setup
description: where memories/skills live (~/.agents via chezmoi) and how they are linked into claude
metadata:
  type: reference
---

- Memories + skills live in `~/.agents/` (chezmoi `dot_agents/`). Root `~/.agents/memories/*.md` = global, `~/.agents/memories/<project>/` = per project (`.path` holds the project path relative to `$HOME`).
- Every agent uses `~/.agents`, claude too: `CLAUDE_CONFIG_DIR=~/.agents` (in `~/.profile`, `~/.config/fish/conf.d/agents.fish`, `~/.config/plasma-workspace/env/agents.sh` for Delta). Never create or use `~/.claude`. Claude state (logins, sessions, `projects/`) lives in `~/.agents` and is in `.chezmoiignore`.
- `.chezmoiscripts/run_after_link-agents.sh` imports the global files in `~/.agents/CLAUDE.md` and symlinks `~/.agents/projects/<project>/memory` -> the project folder. Claude reads `~/.agents/skills/` + `~/.agents/settings.json` itself. `~/.local/bin/link-delta-memory` links Delta worktree memory dirs to the project one; `~/.local/bin/link-delta-memory-watch` reruns it on every new worktree (inotifywait, else polling). Both POSIX sh, no systemd: `~/.local/bin/start-user-daemons` starts the watcher (+ promnesia-daemon) and is called from xdg autostart (`~/.config/autostart/user-daemons.desktop`), fish login (`~/.config/fish/conf.d/user-daemons.fish`), `~/.profile` and the apply script; the claude SessionStart hook (`~/.agents/settings.json`) starts the watcher too. One instance per daemon via `~/.local/lib/daemon-lock.sh`. Instant w/ `inotifywait` (linux, inotify-tools) or `fswatch` (bsd/macos/illumos), else polls every 5s. Keep these scripts POSIX sh + OS agnostic (no systemd, no GNU-only flags).
- Conventions: one memory per file, kebab-case file name = `name:`, frontmatter + **Why:** + **How to apply:**, Dean in 3rd person, "I" = the agent, no em dashes or apostrophes. Index line in the folders MEMORY.md.

**Why:** Dean wanted memories AI agnostic + synced to all machines via chezmoi (2026-11-27).
**How to apply:** save new global memories in the root folder, project ones in the project folder, then remind Dean to `chezmoi re-add` (new files: `chezmoi add`).
