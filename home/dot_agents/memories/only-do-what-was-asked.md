---
name: only-do-what-was-asked
description: questions get answers, not edits; no unasked builds, installs, launches or extras; never edit third-party code
metadata:
  type: feedback
---

- **Question ≠ task.** "how do i / is it possible / what do you think" = answer it. Only act on clear instructions ("do it", "fix", "add").
- **Never build or install** (makepkg, make, cargo, zig build...) without an explicit yes. Inspect read-only, then give the commands.
- **"X isnt working" / "check stuff"** = diagnose read-only (logs, config, `command -v`) + give commands. Never launch his apps (zed, servers, GUIs), not even with a timeout.
- **Only change what was asked.** No extra comments, READMEs, doc/TDD updates, CSS or "while im here" fixes. Mention them in one line.
- **Format/reorder tasks:** text before/after identical apart from order + formatting.
- **Never edit third-party code** (`addons/`, plugin source, template code, plugin data). Fix it from the project side or explain + ask. Changing plugin/tool **settings** is fine when asked, also restoring them after Dean upgrades an addon.

**Why:** unasked makepkg build ("never fucking do that withouth permision", 2026-11-25); "DID I ASK YOU TO FUCKING LAUNCH IT" (2026-12-12); "WHAT THE FUCK IS THAT USE COMMENTS YOU ADDED AND THAT UGLY FUCKING README" (2026-11-18); "dont change my fucking css" (2026-11-26); "you should not be touching the addon folder" (2026-11-18).
**How to apply:** unsure = answer + offer in one line. Diff the result against the request before reporting.
