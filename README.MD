# the deansest dean / th3seekers dotfiles

my stack is cachyos + kde plasma, fish, kitty, zed as main editor

no keys/passwords/tokens should be in here, if there is thats a mistake

---

## Stuff

**shell/terminal**

- fish, with cd/cat/ls/du/df swapped for zoxide/bat/eza/dust/duf (falls back to normal ones if not installed)
- kitty, theme is ANSI 1987
- wallust is in but kitty template is turned off
	- it was writing straight into kitty.conf, so every time it ran it replaced my whole config, which is probb why terminal was fucked
	- need to redo it so it writes to its own file (?)

**desktop**

- KDE plasma: colors/kwin/shortcuts/panels/mouse+touchpad/krunner/lockscreen/power
	- used COSMIC before this, its cool and i like that its rust and open source but it wasnt finished enough for daily use, at least when i tried
- file manager is nemo, not dolphin
	- uninstalled dolphin but open/save dialog still looked like it bc thats the kde file picker, so file picker is nemo now
	- kde/qt apps like obs and krita still use the kde one, dont care enough to change that ATM
- nemo sidebar bookmarks (music, repositories, manga, books ETC)

**editors/dev**

- zed
- emacs, its [Emacs Bedrock](https://codeberg.org/ashton314/emacs-bedrock)
- godot 4.8 editor settings (not project settings, just go search my open source games for that)
- lazygit
- git config

**browser**

- floorp: user.js, userChrome.css, bookmarks
- addons get installed by floorp policy file (`etc/floorp/policies.json`)
	- a script in `home/.chezmoiscripts/` puts it in `/etc/floorp/policies/` so it needs root, only asks when the file changed
	- downside is you cant uninstall them from inside floorp anymore, only disable
	- addon settings (ublock filters, violentmonkey scripts, sidebery ETC) are not in here, floorp keeps them in own storage so id have to export them by hand

**why floorp and not chrome/brave/whatever?**

firefox based browsers have more customizability, thats mostly it. other people use them bc chrome must not become the only browser engine, which i get, but personally idc about that that much. floorp specifically bc of workspaces and the sidebar stuff

**apps**

- obs (flatpak), scenes and profiles yes, stream key no ofc
- pixelorama (flatpak), config + shortcuts + layouts
- equibop
	- pinned dms plugin was storing discord ids in the settings file and it got pushed
	- so now theres a small script that keeps pinned dms out of the repo but keeps them on pc
	- annoying bc `re-add` doesnt work for it anymore (see updating)
- betterbird, only layout. mail is on mailbox.org anyway so theres nothing to back up there
- albert (launcher, meta+space)
- promnesia
	- indexes floorp history + notes + downloads + nexus folder every hour with `~/.local/bin/promnesia-daemon` (no systemd, starts on login)
	- server only listens on localhost now, was on 0.0.0.0 before which means anyone on same wifi could look through my history
	- selfhosting this bc i want my browsing history on my own machine and not on some companys server, thats kinda the whole point of it

**ai agents**

- memories + skills for ai agents, see [home/dot_agents/README.md](home/dot_agents/README.md)

**background stuff (no systemd)**

- its all plain sh in ~/.local/bin, so it should work on the bsds too (never tested (?))
- start-user-daemons starts link-agents-watch + promnesia-daemon
	- gets called from autostart, fish login, .profile, chezmoi apply + claude hook
	- sounds like a lot but each daemon has a lock so it never runs twice
- watcher is instant with inotifywait or fswatch, else it just checks every 5s

---

## Server (leftover pc)

`machine = server` in chezmoi. it gets everything except floorp, and has own kde in `home/.kde/server/`

**minecraft**

- velocity proxy (`~/velocity`, port 25566) sits in front of purpur (`~/purpur-server`, 25565), players join on velocity
- velocity plugin is hyperzonelogin (offline + premium login). purpur has spark
- 2 secrets, both are templates so they never end up in git, values are only in `~/.config/chezmoi/chezmoi.toml` on the server (it asks on `chezmoi init`)
	- velocity forwarding secret, in `velocity/forwarding.secret` AND `purpur-server/config/paper-global.yml`, has to be the same in both or nobody can join
	- purpur `management-server-secret` in `server.properties`
	- both are just random strings, if lost make new ones
- not in repo: jars, world, logs, ops/whitelist/bans, hyperzonelogin db (thats player passwords + totp, not going on github)
- paper/purpur rewrite own yml on start so `chezmoi diff` shows stuff sometimes, idc

**how it works**

```
player > velocity :25566 > hyperzonelogin (login) > purpur 127.0.0.1:25565
```

- players only ever talk to velocity. velocity reaches purpur over 127.0.0.1 (`[servers]` in velocity.toml), so purpur never needs to be reachable from outside
- joining, step by step:
	1. client connects to velocity on 25566
	2. velocity itself doesnt check accounts (`online-mode = false`), hyperzonelogin does all of that. premium + skin site accounts go through yggdrasil (`entry/`: mojang, ely.by, littleskin), offline accounts use `/register` + `/login` (password 6-64 chars, 5 wrong = 5 min lock, `/totp add` for 2fa)
	3. till thats done the player waits on purpur itself (`fallback-auth-server=purpur`, theres no separate limbo server), cant switch servers and has a temp HZLxxxxxx name
	4. once logged in its `post-auth-default-server=purpur`, real name, playing
- velocity hands the player to purpur with "modern forwarding": real name, uuid, ip + skin, signed with the forwarding secret. purpur has `online-mode=false` bc the login already happened on velocity, it only trusts that signed handoff, so connecting to 25565 directly gets you kicked
- so purpur first, velocity after. velocity without purpur means everyone gets "server not found"
- offline players get recognized by `offlinematch.conf`: all-0 uuid (zalith launcher), standard offline uuid, pcl2 launcher uuids, + a host starting with `offline` / `o-` (docs dont explain that one, probb joining via an address like `offline.<ip>` (?))
- email recovery is `delivery-mode=LOG` and theres no smtp set up, so the code probb lands in the velocity log instead of a mail (?)
- `online-mode` has to be `false` in velocity.toml, server.properties and `proxies.velocity` in paper-global.yml, all 3 the same (says hyperzonelogin docs). `true` in velocity = offline players cant get in
- ⚠ players that arent logged in yet wait on the real server, and the docs warn the temp rename can get around ban plugins. their limbo mode (nanolimbo) would fix that but i havnt set it up
- java 25 (`jre25-openjdk`). velocity gets 1G ram, purpur 6G (pc has 11)

**who can reach it**

- ufw on the server blocks everything incoming and theres no rule for 25566, so for now its only reachable from the server itself
- from the same network as the server: `sudo ufw allow 25566/tcp`
- from the internet: needs a port forward on that router (cant), or smth like playit.gg / a vps in between. not set up
- never open 25565, only velocity is meant for players

**which file does what**

- `velocity/velocity.toml`: port, server list, forwarding mode, online-mode (false, see above)
- `velocity/forwarding.secret` + `proxies.velocity.secret` in `purpur-server/config/paper-global.yml`: the shared secret, has to match
- `velocity/plugins/hyperzonelogin/`
	- `modules.conf`: which parts are on (offline auth, yggdrasil, safe, skins)
	- `backend-server.conf`: where players wait + go after login
	- `offline-auth.conf`: password rules, lockout, email recovery, totp
	- `offlinematch.conf`: what counts as offline player
	- `entry/*.conf`: yggdrasil services (mojang, ely.by, littleskin)
	- `safe.conf`: rate limits against bots
	- `data/`: the db with player passwords + totp, NOT in repo
	- comments in these are chinese, docs at docs.h2l.icu (also chinese, english one is just a stub)
	- this version uses `backend-server.conf` but current docs put that in `core.conf`, so check the version before copying stuff from the docs
- `purpur-server/server.properties`, `purpur.yml`, `spigot.yml`, `bukkit.yml`, `config/paper-*.yml`: game settings

**running it**

`mc` (`~/.local/bin/mc`, server only) runs both in tmux, in the right order:

```fish
mc start              # purpur, waits till its up, then velocity
mc stop               # velocity first (kicks players), then purpur (saves world)
mc restart
mc status
mc console purpur     # type server commands. leave with ctrl+b then d, NOT ctrl+c (kills it)
mc log velocity       # follow log
```

- "up" means the `Done (` line is in `logs/latest.log`, not just port open
- each `start.sh` loops, so after a crash or `/restart` its back up after 5 sec. only stops for real on `mc stop` (makes a `.stop` file) or ctrl+c
- `restart-script` in spigot.yml is empty on purpose, otherwise `/restart` starts a 2nd purpur outside tmux without console
- doesnt start on boot (no systemd), so `mc start` after reboot
- aikar flags for purpur, velocitys recommended ones for velocity

**updating mc**

- get new jars from papermc.io (velocity) + purpurmc.org and replace `velocity.jar` / `purpur.jar`, same names
- new mc version means update both + check plugins still work
- velocity plugins are in `velocity/plugins/`, purpur ones in `purpur-server/plugins/`. jar is not in repo, its config is (`chezmoi add` the config file)

**ssh into it (over tor)**

pcs are on different networks and i cant port forward on that router. tailscale would work but thats a company server again, so its a tor onion service. works on any wifi, no ports open. its slow but its ssh

- on server, `/etc/tor/torrc` (NOT `/etc/torrc`, arch reads the tor/ one):

	```
	HiddenServiceDir /var/lib/tor/ssh/
	HiddenServicePort 22 127.0.0.1:22
	```

	then `sudo systemctl enable --now tor sshd`. .onion address is in `/var/lib/tor/ssh/hostname`
- address is NOT in this repo. backup `/var/lib/tor/ssh/` somewhere private to keep the same address after reinstall (its made from the key in there)
- password login is off (`/etc/ssh/sshd_config.d/10-keys-only.conf`), keys only, same key as main pc
- on main pc: `sudo pacman -S tor torsocks openbsd-netcat`, enable tor, and in `~/.ssh/config`:

	```
	Host server
	    HostName <the address>.onion
	    User tv
	    ProxyCommand nc -X 5 -x 127.0.0.1:9050 %h %p
	```

	then `ssh server` / `scp file server:~/`. first connect takes like 10-30 sec

**updating the server**

main pc pushes to github, server mostly just pulls. server has own ssh key on github but no gpg key, so commits from there arent signed (gitconfig only signs on main)

```fish
chezmoi update --apply=false
chezmoi diff
chezmoi apply
```

- first one only pulls, doesnt touch files. `apply --exclude=scripts` skips install scripts
- `chezmoi update` alone = pull + apply, fine if i dont care what changes
- dont re-add on server before pulling, it copies the server version over source and undoes whatever came from main
- mc configs: change on main, push, pull on server. if you change on server you have to re-add + push from there, which needs github login on server

---

## Server (guix)

server runs guix system now, all of it is in `guix/server/`. so the arch stuff in the section above (tmux, ufw, pacman, tor torrc) is old, `mc` runs in zellij now and the firewall is nftables

**files**

- `config.scm`: the system. top block is whatever differs per machine (user, host name, disks, boot, smart device, lan subnet, main pc address), change it there and nowhere else
- `protocols.scm`: every site port. services, firewall + monit checks get made from it, so a port only exists once and using the same one twice is an error. `nftables.conf` + `monitrc` are templates for that (`@NAME@`)
- `site.scm`, `networks.scm`, `minecraft.scm`: the services by job. `home.scm`: user packages
- `channels.scm`: pinned guix + nonguix + sops-guix. `guix/update-channels.sh` makes a new pin, read the diff before reconfigure
- `guix/check.sh`: syntax check of every scm + sh file, takes seconds. a reconfigure takes minutes and only shows eval errors at the end, idc to wait for that

**changing smth**

1. edit on main, `guix/check.sh`, commit, push
2. on the server run `server-apply`: pulls, installs the scripts, install-arti, reconfigure, and restarts whatever a reconfigure leaves on the old config
3. if smth got a new name it needs a reboot, shepherd cant swap those while running

**looking at it**

- `server-status` = monit table + mc status + plugins. `server-status networks` (or protocols, minecraft, system) is just one group, `server-status herd` is every shepherd service, `server-status log <name>` is its log
- login prints the table when smth is failing, tty1 prints `server-status` once after boot
- shepherd disables a service that fails to start a few times in a row, and then `herd start` does nothing, so `sudo herd enable <name>` first. site services retry every 5 sec so probb wont happen anymore
- `mc status|log|console|restart`. plugin jars are not in the repo
- minecraft runs as its own user `minecraft` (files in `/home/minecraft`) so a bad plugin cant touch my account. `mc` switches to it on its own, `mc apply` puts the repo configs there (`server-apply` doesnt)
- in game: `!status` + `!backup` in chat, `mc-watch.sh` answers only who asked

**site**

- `site-update` pulls `~/vault`, builds every note with `publish: true` into `/srv/site` (html, gemtext, gopher) + puts the html on gnunet
- ipfs is off bc its 240mb ram for nothing. to turn it back on, `sudo herd start ipfs` + `publish_ipfs` in the loop of `site-update`
- converter is `site/`: sh + awk + lowdown, no pandoc

**secrets**

- `sops guix/secrets/secrets.yaml`, recipient is in `.sops.yaml` (post-quantum age key, same key on main + `/root/.config/sops/age/keys.txt` on the server)
- only dynv6 + duckdns token are in there for now
- yggdrasil key, ssh host keys and velocity secret not yet, didnt want to break remote access on a guess
- till then these are by hand: yggdrasil key, onion + i2p keys (`~/.local/share/arti`, `/var/lib/i2pd`), gnunet + nncp keys, the world, hyperzonelogin db. all in the backup

**new machine**

1. boot the guix image, `sh guix/server/format-disk.sh /dev/sdX` (erases it, makes the layout config.scm wants), `guix system init` with the pinned channels
2. `sudo passwd root`, put age key in `/root/.config/sops/age/keys.txt`
3. clone the vault: `git clone git@github.com:DeanLemans/deanlemans.github.io.git ~/vault`, then `sudo chown -R <user>:users /srv/site`
4. `install-arti` (server-apply does it), `nncp-cfgnew > ~/.config/nncp.hjson` if i want nncp
5. copy the by hand things from the backup

havnt tested this on a brand new machine either, especially format-disk.sh

---

## New machine (tbh i havnt tested it on a brand new machine, cant be bothered)

- [ ] install chezmoi
- [ ] `chezmoi init deanlemans/dotfiles`, it asks `main` or `server` (server = minecraft box, asks for the 2 mc secrets)
- [ ] `chezmoi diff` then `chezmoi apply`
- [ ] apps: `home/.chezmoiscripts/run_onchange_before_install-packages.sh` asks y/N for every app thats missing (pacman + paru + flatpak + pipx), installs nothing without yes. only asks about ly when theres no login manager yet, and java when theres no java 25+
	- if you said no and want it after all: `chezmoi state delete-bucket --bucket=entryState` then apply again
	- ly/floorp config to /etc also asks first, only when the file changed
- [ ] type pw in popup (scripts use run0/polkit, falls back to pkexec > doas > sudo, see `home/.lib/as_root.sh`)
- [ ] main only: restart floorp, check `about:policies` to see if addons are there
- [ ] sign into mailbox.org in betterbird
- [ ] redownload pixelorama extensions (discordrpc, timetracking), theyre binaries
- [ ] agents: nothing to do, apply runs link-agents. if codex/opencode get installed later the watcher links them within 5 min

---

## Updating

- `home/` is the chezmoi source (`.chezmoiroot`), `etc/` + this readme are outside it so chezmoi doesnt see them
- changed smth that is already tracked > `chezmoi re-add`, then `chezmoi cd`, commit, push
- new file > `chezmoi add <path>`
- check = `chezmoi status` or `chezmoi diff --reverse`
- equibop is exception, re-add skips it, use this:

```fish
printf %s (jq --indent 4 '.plugins.PinDMs.userBasedCategoryList = {}' ~/.config/equibop/settings/settings.json | string collect) > (chezmoi source-path)/dot_config/private_equibop/settings/.settings.base.json
```

- kde is per machine: `home/.kde/main/` + `home/.kde/server/`, picked by `machine` in chezmoi config (asked on `chezmoi init`)
	- applied by [chezmoi_modify_manager](https://github.com/VorpalBlade/chezmoi_modify_manager) modify scripts (`home/dot_config/modify_*`), they skip keys kde keeps rewriting (uuids, popup sizes, icon positions ETC) so those dont show in `chezmoi status`
	- re-add skips them, save with `sh (chezmoi source-path)/.kde/save.sh`
- server also skips floorp
- godot/pixelorama/betterbird/floorp bookmarks all rewrite own files whenever, so `chezmoi status` is never empty. idc its fine, just re-add when i want it saved
- `chezmoi apply` always asks before rewriting local stuff, except kde files (modify scripts skip that check), so `chezmoi diff` first
- `chezmoi apply --exclude=scripts` = only files, no install scripts
- source changed somewhere else (pull, agent edited it)? apply first and re-add after, otherwise re-add copies the pc version over it
- chezmoi doesnt delete files on other machines when you delete them here, thats what the empty remove_ files are for. delete those once every machine applied

---

## Current Tasks

**later**

- [ ] export addon settings (ublock/violentmonkey/sidebery/leechblock/dark reader/libredirect) and put them here (if nothing private in)
- [ ] fix wallust kitty template so it writes to own file
- [ ] create and put godot starter project on github, paste link here
- [ ] dark css for promnesia sidebar maybe
- [ ] (bi?)monthly `chezmoi re-add` so this doesnt go stale for months again
- [ ] promnesia timer is pointless on server (no floorp), skip it there
- [ ] backup `/var/lib/tor/ssh/` somewhere private

**done**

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
- <https://explosion-mental.codeberg.page/wallust/>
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
