---
name: comment-style
description: gdscript comments: only when name/types/tags dont give contract; # lowercase no dot, ## capital + dot; compact w/ symbols
metadata:
  type: feedback
  modified: 2026-12-02T20:37:47.034Z
---

- Comment only when name, types + tags dont already give contract: units, side effects, failure behaviour, sentinels, a why. No `##` that restates the name ("Walk speed.", "Emitted once when dash starts.").
- Only `class_name` must have a `##` (test_code_conventions `test_classes_have_doc_comment`), members only when rule above applies.
- Link tags (`[method]`, `[member]`, `[signal]`, `[constant]`, `[param]`) only when they add clarity: never for params or same file names (plain name), keep links to other classes + where bare name reads as normal word (`not [signal jumped]`). Dean 2026-12-02: "mostly code clutter".
- `#` inline: lowercase, no trailing dot. `##` doc: capital letter, ends w/ dot (TDD HYGIENE). Both as compact as possible.
- Symbols instead of words even if slightly less readable: `∴` so, `∵` because, `≠`, `≈`, `⚠`, `∅` nothing, `+` and, `/` or, `>` then (not `->`).
- In code use `not` instead of `!`.

**Why:** Dean asked for terse symbols 2026-11-20 + 2026-11-25. 2026-12-02 comments had drifted from why to what ∵ test forced `##` on every public member, test narrowed + restating docs dropped.
**How to apply:** match it in every comment I write. Deleting or rewriting existing comments only in a comment pass Dean asked for ([[only-change-what-was-asked]]). TDD in nexus is source of truth ([[code-rules]]), dont write rules into it unless asked ([[design-doc-rules]]).
