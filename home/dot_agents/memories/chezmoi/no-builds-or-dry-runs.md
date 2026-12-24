---
name: no-builds-or-dry-runs
description: no test builds or guix dry runs on the server unless Dean asks for that run
metadata:
  node_type: memory
  type: feedback
  originSessionId: c3fd571e-e138-4fed-a505-eba452ae6637
  modified: 2026-12-06T23:59:53.954Z
---

In the dotfiles repo, dont start builds on the server on my own: no `guix system build`, no `guix/check.sh server` (dry run), no test builds of the site. `guix/check.sh` (syntax only, local) is fine.

Browser screenshots to check how the site looks are allowed since 2026-12-25 ("screenshots are now allowed"). Keep it to a few, long screenshot rounds annoyed Dean before (2026-12-07).

**Why:** Dean stopped a running site test build ("dont build it", 2026-12-07), then answered "no" to test builds and stopped a dry run too ("dont dryrun", same day).
**How to apply:** after changing guix files, run only the local syntax check and say the rest is unverified. See [[dotfiles-repo]].
