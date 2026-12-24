---
name: code-principles
description: general code rules: less code, fail loudly, built-ins first, read the docs, posix sh, only current releases
metadata:
  type: feedback
---

- Less code is a feature. Write the minimum. Consider deleting or merging before adding; in reviews propose it, only do it when asked ([[only-do-what-was-asked]]).
- Like netbsd (easy to inspect, modify, extend), openbsd (simple, clear, consistent), suckless (small enough for one person to read + rewrite).
- **Fail loudly where a mistake is likely** (bad ids, missing wiring, broken save data, wrong config), never continue silently. No checks around every call, thats clutter.
- **Read the official docs or source of the version in use** before answering about or changing any library/engine/tool, never own knowledge. Check commands against them before giving them to Dean, say which doc/version its from.
- Built-ins of the engine/language/addons before writing your own.
- Explicit, descriptive names (full words, say the system/target), easy to grep.
- Never silence warnings w/ clutter (ignore annotations, dummy vars, wrappers). Only fix them when the change is small + has clear benefit.
- Shell scripts + CI: POSIX `sh` only.
- Portable (linux distros, BSDs, illumos), but only current releases. No fallbacks for old systems.

**Why:** Deans TDD rules, which count more generally; "dont acount for old ass stuff" (2026-11-27); "dont use you own knowledge, its unreliable" after wrong ly install commands (2026-11-25).
**How to apply:** project specifics are in project memories.
