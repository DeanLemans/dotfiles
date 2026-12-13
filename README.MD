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
	- root pulls its own https clone, only applies it when the commit is signed with my key (`guix/server/signing-key.asc`), reconfigures + restarts what is still on the old config
	- then `build.sh` builds arti + nostr as user `build`, own log `/var/log/server-build.log` (also daily). failed build ≠ failed apply
	- minecraft takes the new files on its next start: `mc restart` (mc status says when its on an older apply)
2. smth new name = reboot, shepherd cant swap while running

### looking at shit

- `server-status` = fastfetch + monit + mc status.
- login prints table when smth fails (tty1 prints `server-status` after boot).
- root jobs are `su -` or  root. (idk man, still need to configure it so i diont use as much sudo)
- shepherd disables service after few failed starts in a row.

### minecraft

- configs in `guix/server/minecraft/`. velocity proxy (`velocity/`) in front of purpur (`purpur-server/`).
- runs as user `minecraft` so bad plugin cant touch main acc. all its files in `/srv/minecraft` (servers, plugin data, world), own subvolume ∴ one backup snapshot is one moment. backup does `save-off` + `save-all flush` first, `save-on` after the snapshot. `mc status|log|console|cmd|restart`, switches to that user on its own.
- that user has its own shepherd (root service `minecraft`): purpur, velocity (needs purpur), mc-watch. crash, `/stop` or `/restart` = shepherd starts it again after 5 sec, `mc stop` = stays off. its service list changed = `herd restart minecraft` as root (kicks everyone) or reboot
- minecraft: `!status` + `!backup` chat, `mc-watch.sh` answers only who asked
- firewall only opens velocity, bedrock + status page. 
  - modem forwards tcp 25565 (velocity), 
  - tcp + udp 19132 (bedrock), 
  - tcp 8079. 
  - never forward purpur
- jars, plugins + datapacks: `guix/server/minecraft-files.txt`, each with hash + url, jars not in repo. remove
- updates: `sh guix/server/mc-files.sh update guix/server/minecraft-files.txt` on main pc, read diff, commit. `mc status` uses the same script to say whats newer
- not in repo: world, logs, bans, hyperzonelogin db
- configs in repo = only what differs from default (yml, json, properties). every server start (`mc-run.sh` > `mc-deploy.sh`) merges them into the servers own files, server keeps its defaults + migrations. key removed from repo = server writes its default again. other files (toml, conf, txt, datapacks) get copied whole. jars + datapack zips the repo doesnt list get removed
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

- `velocity/velocity.toml`: config for [velocity](https://github.com/PaperMC/Velocity) (perhaps switch to https://github.com/GemstoneGG/Velocity-CTD)
- `velocity/forwarding.secret` + `proxies.velocity.secret` in `purpur-server/config/paper-global.yml`: shared secret, must match
- `velocity/plugins/hyperzonelogin/` (version uses `backend-server.conf`, current docs puts `core.conf` ∴ check version before copying from docs)
	- `modules.conf`: which parts are on (offline auth, yggdrasil, safe, skins)
	- `backend-server.conf`: where players wait + go after login
	- `offline-auth.conf`: password rules, lockout, email recovery, totp
	- `offlinematch.conf`: what counts as offline player
	- `entry/*.conf`: yggdrasil services (mojang, ely.by, littleskin)
	- `safe.conf`: rate limits against bots
	- `data/`: db with player passwords + totp, NOT in repo
- `purpur-server/server.properties`, `purpur.yml`, `spigot.yml`, `bukkit.yml`, `config/paper-*.yml`: game config
- ports, addresses + server user: `home/.chezmoidata.toml`, used by configs, firewall, monit + `mc-forward`

### ssh into that shit

- yggdrasil: `ssh <serverUser>@<serverAddress>` (`home/.chezmoidata.toml`)
- or tor onion service for when yggdrasil is down. address is `onionAddress` in `home/.chezmoidata.toml`, made from key in `/var/lib/arti/state` (not in repo). on main with tor running, in `~/.ssh/config`:

	```
	Host server
	    HostName <the address>.onion
	    User <serverUser>
	    ProxyCommand nc -X 5 -x 127.0.0.1:9050 %h %p
	```

- keys only (no password login), same key as main pc
- server clones over https (repos are public) ∴ no github key there, a break-in cant push to my repos

### site

- status for anyone, read-only (`server-status` output, written by `status-snapshot.sh`): `http://<server>:8079/` or `curl <server>:8079`, on yggdrasil + tor also `finger status@<server>`
- `site-update` pulls `~/vault`, builds every note with `publish: true` into `/srv/site` (html, gemtext, gopher) + puts html on gnunet
- ipfs is off (240mb ram for nothing). back on: `herd start ipfs` as root + `publish_ipfs` in the loop of `site-update`
- converter is `site/`: sh + awk + lowdown, no pandoc

### secrets

- `sops guix/secrets/secrets.yaml`, recipient in `.sops.yaml` (post-quantum age key, same on main + `/root/.config/sops/age/keys.txt` on the server)
- in there: dynv6 + duckdns token, velocity forwarding secret, purpur management secret. decrypted to `/run/secrets`, `server-apply` fills the mc ones into the configs
- not yet: yggdrasil + ssh host keys, need root on the box + a mistake locks me out, do it when im next to it
- till then by hand: yggdrasil key, onion + i2p keys (`/var/lib/arti/state`, `/var/lib/i2pd`), gnunet + nncp keys, floodgate key, the world, hyperzonelogin db. all in the backup (`home-`, `world-` + `system-` files)

### new server

1. boot guix iso thing, `sh guix/server/format-disk.sh /dev/sdX` (erases it, makes layout config.scm wants), `guix system init` with pinned channels
2. `passwd root` (as root, no sudo), age key in `/root/.config/sops/age/keys.txt`
3. `git clone https://github.com/DeanLemans/deanlemans.github.io.git ~/vault`, as root `chown -R <user>:users /srv/site`
4. `server-apply` (builds arti + puts the minecraft files in place). nncp if i want it, as root: `nncp-cfgnew > /var/lib/nncp/nncp.hjson` + `chown nncp:nncp` it
5. copy the by hand things from the backup
6. `server-apply` again, `mc start`

---

## New machine i totally did not test

- [ ] install chezmoi
- [ ] `chezmoi init deanlemans/dotfiles`, asks MAIN or SERVER
- [ ] `chezmoi diff` then `chezmoi apply`
- [ ] `.chezmoiscripts/run_onchange_before_install-packages.sh` asks per app. (ALSO some weird ly exception)
	- said no + want it after all: `chezmoi state delete-bucket --bucket=entryState`, apply again
	- ly/floorp config to /etc also asks first, only when the file changed
- [ ] type pw in popup (run0, polkit, > pkexec > doas > sudo `home/.lib/as_root.sh`)
- [ ] main only: restart floorp, check `about:policies` for addons

---

## Updating

- `home/` is chezmoi source (`.chezmoiroot`), `etc/`
- changed a tracked file > `chezmoi re-add`, `chezmoi cd`, commit+ push.
- check = `chezmoi status`
- source changed somewhere else? apply first, re-add after, else re-add copies pc version over it
- `chezmoi apply` asks before rewriting local stuff except kde files ∴ `chezmoi diff` first. `--exclude=scripts` = only files, no install scripts
- godot/pixelorama/betterbird/floorp bookmarks rewrite own files whenever ∴ `chezmoi status` is never empty. idc, re-add when i want it saved

---

## Current Tasks

### later

- [ ] export addon settings (ublock/violentmonkey/sidebery/leechblock/dark reader/libredirect) and put them here (if nothing private in)
- [ ] create and put godot starter project on github, paste link here
- [ ] dark css for promnesia sidebar maybe
- [ ] backup `/var/lib/tor/ssh/` somewhere private

### done

- [x] set up chezmoi properly + sync everything with whats actually on pc
- [x] swap cosmic config for kde
- [x] fuck off dolphin file picker
- [x] per machine kde + minecraft server box
- [x] ssh into server over tor
- [x] promnesia browser history + hourly index
- [x] get discord ids out of the repo history

---

## References

- [Manage different types of file - chezmoi](https://www.chezmoi.io/user-guide/manage-different-types-of-file/)
- [CachyOS](https://cachyos.org)
- [Velocity](https://papermc.io/software/velocity)
- [Purpur](https://purpurmc.org)
- [Tor onion services setup](https://community.torproject.org/onion-services/setup/)
- [HyperZoneLogin](https://github.com/HyperZoneLogin/HyperzoneLogin) + [docs](https://docs.h2l.icu/manual/zh/)
- [zoxide](https://github.com/ajeetdsouza/zoxide)
- [Emacs Bedrock](https://codeberg.org/ashton314/emacs-bedrock)
- [Floorp](https://floorp.app)
- [Policy Templates for Firefox](https://mozilla.github.io/policy-templates/)
- [Equibop](https://github.com/Equicord/Equibop)
- [Betterbird](https://www.betterbird.eu)
- <https://pixelorama.org>
- [promnesia](https://github.com/karlicoss/promnesia)
- [HPI](https://github.com/karlicoss/HPI)
- [browserexport](https://github.com/purarue/browserexport)
- [chezmoi source state attributes](https://www.chezmoi.io/reference/source-state-attributes/)
- [chezmoi update](https://www.chezmoi.io/reference/commands/update/)
- [inotify-tools](https://github.com/inotify-tools/inotify-tools)
- [fswatch](https://github.com/emcrisostomo/fswatch)
