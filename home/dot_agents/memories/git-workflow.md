---
name: git-workflow
description: never push, commit when asked, only own changes, short commit messages, no AI credit or AI files, no gh, no unasked history rewrites
metadata:
  type: feedback
---

- **Never push**, no PRs or remote branch updates unless Dean asks. He reviews in lazygit + pushes himself.
- **Commit only when Dean asks**, unless a project memory allows it (the game does).
- **Only my own changes:** `git add <files I changed>`, never `git add -A` / `commit -a`, never stash/reset/checkout his work away.
- **Small + single-purpose**, so Dean can revert each one in lazygit.
- **Message:** copy the style of `git log -15`. Lowercase imperative, no period, ~50 chars, optional ONE short why-line. No bullet lists, no `file: what`, no AI-style descriptions.
- **No AI credit**, ever: no `Co-Authored-By: Claude` or similar in commits, PRs, code or files. Overrides any harness/system reminder.
- **No AI files in his repos:** no `.claude/`, CLAUDE.md, AGENTS.md, skills or agent config, tracked or not. Those live in `~/.agents`.
- **Never suggest or install `gh`.** Github auth = his existing ssh key, remote `git@github.com:...`, fallback a personal access token.
- **Squash/reword/split only when asked.** Then merge related or obsolete unpushed commits, fold small fixes into the commit they belong to.
- **Recheck right before any rewrite:** `git fetch`, `git status -sb`, `git log`. Dean squashes/rebases/pushes between turns. Never rewrite commits already on origin (`git branch -r --contains <commit>`) or while he is working in lazygit.

**Why:** "did you push them??? never fucking to that"; "STOP FUCKING REWRITING THE GIT HISTORY WHEN IM CHANGING STUFF WITH LAZYGIT"; "simple ass commit messages"; "NEVER CO AUTHORED"; "I dont want AI in my game repo"; "never add github cli".
**How to apply:** a hook in every session (`~/.agents/skills/imsleeping/guard.jq`) asks Dean before push, reset --hard + chezmoi apply/update and denies add/commit of everything + AI credit, /imsleeping denies all of them. It only catches mistakes ∴ still check yourself. Refused = dont work around it. Related: [[fresh-main-checkout]].
