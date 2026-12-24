---
name: imsleeping
description: Dean goes to sleep, work alone on the given tasks, then keep improving the project while there is limit left
argument-hint: "[tasks, empty = keep improving the project]"
disable-model-invocation: true
disallowed-tools: AskUserQuestion
allowed-tools: Bash(sh "${CLAUDE_SKILL_DIR}/limit.sh")
---

Dean is asleep. Nobody answers until he writes again.

Tasks: $ARGUMENTS

## Order

1. Do the tasks above, one by one.
2. No tasks given or all done: improve the project holistically, in a loop. Look at how all parts fit together (for a game: code, levels, dialogue, ui, sound), pick the 1 most valuable improvement, finish it, check it, then pick the next. Polish + integration over new features. Each one small enough to review in 5 minutes.

Before every task and every improvement run `sh "${CLAUDE_SKILL_DIR}/limit.sh"`:

- `go`: continue.
- `wait <seconds>`: 5 hour limit is too full. Run `sleep <seconds>` as a background command with timeout 7200000, check again when it is done.
- `stop`: weekly limit is too full. Finish the tasks Dean gave, skip the loop.
- `error`: usage is unknown. Same as `stop`.

## Rules

- All global + project rules stay in force: which checkout, when to commit, what not to touch, what needs his permission. Being asleep is not permission. His tasks above can give it, only for what they name.
- Never ask, never wait for an answer. Unclear: take the option that is easiest to undo and put it in the report.
- Something gets denied or needs approval: skip it, no workaround, put it in the report.
- Nothing that cant be undone or that others can see: no push, no publishing, no installs, no deleting things you didnt make, no history rewrites.
- 1 commit per improvement where the project allows commits, so Dean can drop each one alone. Run it as `timeout 60 git commit`, since signing can wait for a passphrase. If that fails, leave it uncommitted, never turn signing off, and stop the loop so changes dont pile up in one diff. Same when the project doesnt allow commits: 1 improvement, then stop.
- Dont edit design docs unless a task says so. Doc and code disagree: report it.
- Stop the loop when only taste changes or churn are left. Doing nothing beats making something up.

## Report

End with a short report, most important first:

- what changed, w/ commit + how Dean can check it
- what is untested
- choices made for him
- what got skipped or denied, and why
- why it stopped
