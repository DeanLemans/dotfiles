---
name: user-setup
description: Deans machines, shell, tools + ssh facts
metadata:
  type: user
---

- Dean. Main pc: CachyOS (arch) + KDE Plasma. Server: Guix System, no desktop, no pacman, no systemd.
- Shell is **fish**: every command for Dean must work in fish (a glob w/ no match is an error).
- AUR helper **paru**, file manager nemo, editor zed (refuses root), git UI lazygit.
- Dotfiles: chezmoi, `~/.local/share/chezmoi`, repo is **public**: never keys/tokens/passwords/ids in it.
- Agents run through Delta, sessions can start in `<repo>/.delta/worktrees/<id>/<name>` ([[fresh-main-checkout]]).
- Main pc + server are on **different networks**. They reach each other over a tor onion service (`ssh server`), details in `memories/chezmoi/ssh-key-and-networks.md`. One existing ssh key everywhere, never suggest a new one.
- Dont assume setup details Dean didnt say (network, hardware, what is installed). Check or ask.

**Why:** wrong-tool mistakes: dolphin/cosmic, a fish glob error, `sudo zeditor`, a shared lan that isnt there.
**How to apply:** check commands against this before giving them.
