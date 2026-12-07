# the deansest dean / th3seekers dotfiles

cachyos + kde plasma, fish, kitty, zed as main editor

no keys/passwords/tokens should be in here, if there is thats a mistake

---

## Stuff

### shell/terminal

- fish, zoxide/bat/eza/dust/duf
- kitty, ANSI 1987

### desktop

- KDE plasma 
- file manager nemo. file picker = nemo too 

### editors/dev

- zed, lazygit, git config
- [Emacs Bedrock](https://codeberg.org/ashton314/emacs-bedrock)
- godot 4.8 editor settings

### browser

- floorp: user.js, userChrome.css, bookmarks.
- addons come from a policy file (`etc/floorp/policies.json`), script in `home/.chezmoiscripts/` puts it in `/etc/floorp/policies/` ∴ addons cant be uninstalled from floorp, only disabled
- addon settings not here, floorp keeps them in own storage ∴ export by hand

### apps

- obs (flatpak): scenes + profiles
- pixelorama (flatpak): config, shortcuts, layouts
- equibop: script keeps pinned dms
- betterbird
- albert (meta+space)
- promnesia: indexes floorp history, notes, downloads + nexus folder every hour (`~/.local/bin/promnesia-daemon`, starts on login). listens localhost only.

### stupid fuckass agents

- memories + skills for agents, see [home/dot_agents/README.md](home/dot_agents/README.md)

### background stuff

- plain sh posix 2024 in ~/.local/bin
- start-user-daemons starts link-agents-watch + promnesia-daemon, called from autostart, fish login, .profile, chezmoi apply + claude hook.
- watcher is instant with inotifywait or fswatch

---

## Server (guix)

guix system, all of in `guix/server/`. `mc` runs minecraft zellij, firewall = nftables. (only my machines, no paid vps / company in middle if avoidable

### why (non)guix

- reproducible, whole server = `config.scm` + `channels.scm`
- no systemd
- nonguix bc i care about it working, not gnu idealism

### files

- `config.scm`: system. top block = what differs per machine, only change those there
- `protocols.scm`: every site port, services + firewall + monit checks get made from it ∴ each port in 1 place.
- `site.scm`, `networks.scm`, `minecraft.scm`: services by job, `daemon.scm` = shape they share. `home.scm`: user packages
- `binaries.scm`: shit guix doesnt have, update them there
- `channels.scm`: pinned guix + nonguix + sops-guix. `guix/update-channels.sh` makes new pin, read diff before reconfigure
- `guix/check.sh`: syntax check of every scm + sh file, seconds (pre-commit) `guix/check.sh server` = dry run on server too, minutes but catches eval errors before a reconfigure does

### changing smth

1. on server `server-apply` (no sudo): updates scripts + root, timer picks it within minute (`apply.sh`, log `/var/log/server-apply.log`)
	- root pulls its own https clone, only applies it when the commit is signed with my key (`guix/server/signing-key.asc`), reconfigures, builds arti + nostr as user `build`, restarts what is still on the old config + puts the minecraft files in place
2. smth new name = reboot, shepherd cant swap while running

### looking at shit

- `server-status` = fastfetch + monit + mc status.
- login prints table when smth fails (tty1 prints `server-status` after boot).
- root jobs are `su -` or  root. (idk man, still need to configure it so i diont use as much sudo)
- shepherd disables service after few failed starts in a row.

### minecraft

- configs in `guix/server/minecraft/`. velocity proxy (`velocity/`) in front of purpur (`purpur-server/`).
- runs as user `minecraft` (files = `/home/minecraft`) so bad plugin cant touch main acc. `mc status|log|console|restart`, switches to that user on its own.
- minecraft: `!status` + `!backup` chat, `mc-watch.sh` answers only who asked
- firewall only opens velocity, bedrock + status page. 
  - modem forwards tcp + udp 25565 (velocity + voice chat), 
  - tcp + udp 19132 (bedrock), 
  - tcp 8079. 
  - never forward purpur
- jars, plugins + datapacks: `guix/server/minecraft-files.txt`, each with hash + url, jars not in repo. remove
- not in repo: world, logs, bans, hyperzonelogin db
- `server-apply` overwrites configs on server with repo ones ∴ change settings in repo.
- "up" = the `Done (` line in `logs/latest.log`, not just port open
- each `start.sh` loops: after crash or `/restart` its back after 5 sec. only stops for real on `mc stop` (makes a `.stop` file) or ctrl+c
- `restart-script` spigot.yml empty on purpose, else `/restart` starts 2nd purpur outside zellij without console
- java 25 from guix. velocity 512M ram, purpur 4.5G (`minecraft.scm`)

### how join works man

```
player > velocity :25565 > hyperzonelogin (login) > purpur 127.0.0.1:25567
```

1. client connects to velocity. velocity reaches purpur∴ purpur never needs to be reachable from outside. start purpur first, velocity without purpur = "server not found" for everyone
2. hyperzonelogin checks accounts. premium + skin site accounts go through yggdrasil (`entry/`: mojang, ely.by, littleskin), offline accounts `/register` + `/login` (password 6-64 chars, 5 wrong = 5 min lock, `/totp add` for 2fa)
3. till thats done player waits on purpur itself with a temp name + cant switch servers (`fallback-auth-server=purpur`, no separate limbo server yet)
4. logged in: `post-auth-default-server=purpur`, real name, playing

- velocity hands player to purpur with "modern forwarding". purpur has `online-mode=false` bc login already happened, it only trusts that signed handoff ∴ connecting to purpur directly gets you kicked
- `online-mode` must be `false` in velocity.toml, server.properties + `proxies.velocity` in paper-global.yml, all 3 the same.
- offline players get recognized by `offlinematch.conf`: all-0 uuid (zalith launcher), standard offline uuid, pcl2 launcher uuids + a host starting with `offline` / `o-` (docs dont explain that one, probb joining via `offline.<ip>` (?))
- email recovery is `delivery-mode=LOG` + no smtp ∴ the code probb lands in the velocity log (?)
- ⚠ players that arent logged in yet wait on the real server, docs warn the temp rename can get around ban plugins. their limbo mode (nanolimbo) would fix that, not set up

### which file does what

- `velocity/velocity.toml`: port, server list, forwarding mode, online-mode
- `velocity/forwarding.secret` + `proxies.velocity.secret` in `purpur-server/config/paper-global.yml`: the shared secret, has to match
- `velocity/plugins/hyperzonelogin/` (comments chinese, docs at docs.h2l.icu also chinese, english one is a stub. this version uses `backend-server.conf`, current docs put that in `core.conf` ∴ check the version before copying from the docs)
	- `modules.conf`: which parts are on (offline auth, yggdrasil, safe, skins)
	- `backend-server.conf`: where players wait + go after login
	- `offline-auth.conf`: password rules, lockout, email recovery, totp
	- `offlinematch.conf`: what counts as offline player
	- `entry/*.conf`: yggdrasil services (mojang, ely.by, littleskin)
	- `safe.conf`: rate limits against bots
	- `data/`: the db with player passwords + totp, NOT in repo
- `purpur-server/server.properties`, `purpur.yml`, `spigot.yml`, `bukkit.yml`, `config/paper-*.yml`: game settings
- ports, addresses + server user: `home/.chezmoidata.toml`, used by the configs, firewall, monit + `mc-forward`

### ssh into it

- yggdrasil: `ssh <serverUser>@<serverAddress>` (`home/.chezmoidata.toml`)
- or the tor onion service (arti) for when yggdrasil is down. address is `onionAddress` in `home/.chezmoidata.toml`, made from the key in `/var/lib/arti/state` (not in repo). on main with tor running, in `~/.ssh/config`:

	```
	Host server
	    HostName <the address>.onion
	    User <serverUser>
	    ProxyCommand nc -X 5 -x 127.0.0.1:9050 %h %p
	```

- keys only (no password login), same key as main pc
- server clones over https (repos are public) ∴ no github key there, a break-in cant push to my repos

### site

- status for anyone, read-only (`server-status` output, written every 10 min by `status-snapshot.sh`): `http://<server>:8079/` or `curl <server>:8079`, on yggdrasil + tor also `finger status@<server>`
- `site-update` pulls `~/vault`, builds every note with `publish: true` into `/srv/site` (html, gemtext, gopher) + puts the html on gnunet
- ipfs is off (240mb ram for nothing). back on: `herd start ipfs` as root + `publish_ipfs` in the loop of `site-update`
- converter is `site/`: sh + awk + lowdown, no pandoc

### secrets

- `sops guix/secrets/secrets.yaml`, recipient in `.sops.yaml` (post-quantum age key, same on main + `/root/.config/sops/age/keys.txt` on the server)
- in there: dynv6 + duckdns token, velocity forwarding secret, purpur management secret. decrypted to `/run/secrets`, `server-apply` fills the mc ones into the configs
- not yet: yggdrasil + ssh host keys, need root on the box + a mistake locks me out, do it when im next to it
- till then by hand: yggdrasil key, onion + i2p keys (`/var/lib/arti/state`, `/var/lib/i2pd`), gnunet + nncp keys, floodgate key, the world, hyperzonelogin db. all in the backup (`home-`, `world-` + `system-` files)

### new server (untested, esp format-disk.sh)

1. boot the guix image, `sh guix/server/format-disk.sh /dev/sdX` (erases it, makes the layout config.scm wants), `guix system init` with the pinned channels
2. `passwd root` (as root, there is no sudo), age key in `/root/.config/sops/age/keys.txt`
3. `git clone https://github.com/DeanLemans/deanlemans.github.io.git ~/vault`, as root `chown -R <user>:users /srv/site`
4. `server-apply` (builds arti + puts the minecraft files in place). nncp if i want it, as root: `nncp-cfgnew > /var/lib/nncp/nncp.hjson` + `chown nncp:nncp` it
5. copy the by hand things from the backup
6. `server-apply` again, `mc start`

---

## New machine (untested on a brand new one, cant be bothered)

- [ ] install chezmoi
- [ ] `chezmoi init deanlemans/dotfiles`, asks `main` or `server` (server = the guix box)
- [ ] `chezmoi diff` then `chezmoi apply`
- [ ] apps: `home/.chezmoiscripts/run_onchange_before_install-packages.sh` asks y/N per missing app (pacman + paru + flatpak + pipx), nothing without yes. ly only when theres no login manager yet
	- said no + want it after all: `chezmoi state delete-bucket --bucket=entryState`, apply again
	- ly/floorp config to /etc also asks first, only when the file changed
- [ ] type pw in popup (run0/polkit, falls back to pkexec > doas > sudo, see `home/.lib/as_root.sh`)
- [ ] main only: restart floorp, check `about:policies` for the addons
- [ ] sign into mailbox.org in betterbird
- [ ] redownload pixelorama extensions (discordrpc, timetracking), theyre binaries
- [ ] agents: nothing, apply runs link-agents. codex/opencode installed later = the watcher links them within 5 min

---

## Updating

- `home/` is the chezmoi source (`.chezmoiroot`), `etc/` + this readme are outside it so chezmoi doesnt see them
- changed a tracked file > `chezmoi re-add`, `chezmoi cd`, commit, push. new file > `chezmoi add <path>`
- check = `chezmoi status` or `chezmoi diff --reverse`
- source changed somewhere else (pull, agent edited it)? apply first, re-add after, else re-add copies the pc version over it
- `chezmoi apply` asks before rewriting local stuff except kde files (modify scripts skip that) ∴ `chezmoi diff` first. `--exclude=scripts` = only files, no install scripts
- godot/pixelorama/betterbird/floorp bookmarks rewrite own files whenever ∴ `chezmoi status` is never empty. idc, re-add when i want it saved
- chezmoi doesnt delete files on other machines, thats what the empty remove_ files are for. delete those once every machine applied
- equibop: re-add skips it, use this:

```fish
printf %s (jq --indent 4 '.plugins.PinDMs.userBasedCategoryList = {} | .plugins.MusicRichPresence.apiKey = "" | .plugins.MusicRichPresence.username = ""' ~/.config/equibop/settings/settings.json | string collect) > (chezmoi source-path)/dot_config/private_equibop/settings/.settings.base.json
```

- kde is per machine: `home/.kde/<machine>/` (only main has one, `machine` is asked on `chezmoi init`)
	- applied by [chezmoi_modify_manager](https://github.com/VorpalBlade/chezmoi_modify_manager) modify scripts (`home/dot_config/modify_*`), they skip keys kde keeps rewriting (uuids, popup sizes, icon positions ETC) so those dont show in `chezmoi status`
	- re-add skips them, save with `sh (chezmoi source-path)/.kde/save.sh`

---

## Current Tasks

### later

- [ ] export addon settings (ublock/violentmonkey/sidebery/leechblock/dark reader/libredirect) and put them here (if nothing private in)
- [ ] create and put godot starter project on github, paste link here
- [ ] dark css for promnesia sidebar maybe
- [ ] (bi?)monthly `chezmoi re-add` so this doesnt go stale for months again
- [ ] promnesia timer is pointless on server (no floorp), skip it there
- [ ] backup `/var/lib/tor/ssh/` somewhere private

### done

- [x] set up chezmoi properly + sync everything with whats actually on pc
- [x] swap cosmic config for kde
- [x] get rid of the dolphin file picker
- [x] per machine kde + minecraft server box
- [x] ssh into server over tor
- [x] promnesia browser history + hourly index
- [x] get discord ids out of the repo history

---

## References

- [chezmoi](https://www.chezmoi.io)
- [Manage different types of file - chezmoi](https://www.chezmoi.io/user-guide/manage-different-types-of-file/) (modify scripts, used for the equibop thing)
- [CachyOS](https://cachyos.org)
- [Velocity](https://papermc.io/software/velocity)
- [Purpur](https://purpurmc.org)
- [Tor onion services setup](https://community.torproject.org/onion-services/setup/)
- [HyperZoneLogin](https://github.com/HyperZoneLogin/HyperzoneLogin) + [docs](https://docs.h2l.icu/manual/zh/) (chinese)
- [zoxide](https://github.com/ajeetdsouza/zoxide)
- [Emacs Bedrock](https://codeberg.org/ashton314/emacs-bedrock)
- [Floorp](https://floorp.app)
- [Policy Templates for Firefox](https://mozilla.github.io/policy-templates/) (floorp uses the same policies)
- [xdg-desktop-portal](https://github.com/flatpak/xdg-desktop-portal)
- [Equibop](https://github.com/Equicord/Equibop)
- [Betterbird](https://www.betterbird.eu)
- <https://pixelorama.org>
- [promnesia](https://github.com/karlicoss/promnesia)
- [HPI](https://github.com/karlicoss/HPI) (promnesia uses this for reading browser history)
- [browserexport](https://github.com/purarue/browserexport)
- [chezmoi source state attributes](https://www.chezmoi.io/reference/source-state-attributes/) (the `remove_` thing)
- [chezmoi update](https://www.chezmoi.io/reference/commands/update/)
- [inotify-tools](https://github.com/inotify-tools/inotify-tools)
- [fswatch](https://github.com/emcrisostomo/fswatch)
