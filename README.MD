# the deansest dean / th3seekers dotfiles

cachyos + kde plasma, fish, kitty, zed as main editor. also has my server in it (guix, mostly there for minecraft).

no keys/passwords/tokens should be in here, if there is thats a mistake

---

## Stuff

### shell/terminal

- fish, with zoxide/bat/eza/dust/duf
- kitty, theme is ANSI 1987

### desktop

- KDE plasma
- nemo as file manager, and as file picker

### editors/dev

- zed, lazygit, git config
- [Emacs Bedrock](https://codeberg.org/ashton314/emacs-bedrock)
- godot 4.8 editor settings

### browser

- floorp: user.js, userChrome.css, bookmarks
- addons get installed by a policy file (`etc/floorp/policies.json`), a script in `home/.chezmoiscripts/` puts it in `/etc/floorp/policies/`. downside is you cant uninstall them from inside floorp anymore, only disable
- addon settings are not in here, floorp keeps them in its own storage so id have to export them by hand

### apps

- obs (flatpak): scenes + profiles
- pixelorama (flatpak): config, shortcuts, layouts
- equibop, a script keeps my pinned dms out of the repo
- betterbird
- albert (meta+space)
- promnesia, indexes floorp history, notes, downloads + nexus folder every hour. only listens on localhost

### stupid fuckass agents

memories + skills for agents, see [home/dot_agents/README.md](home/dot_agents/README.md)

### background stuff

plain posix sh scripts in `~/.local/bin`, no systemd. `start-user-daemons` starts all of them (link-agents-watch, promnesia-daemon, mc-forward, server-watch) and gets called from pretty much everywhere: autostart, fish login, .profile, chezmoi apply, claude hook. calling it twice does nothing.

link-agents-watch is instant if you have inotifywait or fswatch, otherwise it checks every few seconds.

---

## Server (guix)

guix system, all of it in `guix/server/`. only my own machines, no paid vps / company in the middle if avoidable.

### why (non)guix

- whole server is `config.scm` + `channels.scm`, so i can rebuild it
- no systemd
- nonguix bc i care about it working, not gnu idealism

### files

- `config.scm`: the system. what differs per machine is in the block at the top, only change it there
- `protocols.scm`: every site port. services, firewall + monit checks are made from this
- `minecraft/`, `networks/`, `site/`: the services, each has its `.scm` + everything it needs. `helpers.scm` is what they share. every `.scm` is a guile module: top says what it uses + gives, new one also needs a line on top of the file that uses it
- `monitoring/`, `backup/`, `trading-bot/`: scripts + configs, timers for them are in `config.scm`
- `home.scm`: user packages
- `binaries.scm`: shit guix doesnt have, update by hand. `guix/newer-versions.sh` says what has a newer version, `update-channels.sh` runs it too
- `channels.scm`: pinned guix + nonguix + sops-guix. `guix/update-channels.sh` makes a new pin, read the diff before reconfigure
- `guix/check.sh`: checks every scm + sh file and runs the tests, also runs before a commit that touches them. `guix/check.sh minecraft` loads the datapacks in the real game code, for when i change those. `guix/check.sh server` does a dry run on the server too, takes minutes but finds errors the quick one cant

### changing smth

commit (signed), push, then `server-apply` on the server. no sudo needed, a timer picks it up within a minute. root has its own clone and only applies commits signed with my key (`guix/server/signing-key.asc`), then reconfigures and restarts whatever is still on the old config. log is `/var/log/server-apply.log`.

nostr isnt in guix, `build.sh` builds it by hand as its own user (command is on top of `networks.scm`, log is `/var/log/server-build.log`).

minecraft only gets the new files when it starts, so `mc restart`. `mc status` says if its behind. a service with a new name needs a reboot, shepherd cant swap those while running.

### looking at shit

`dashboard` shows whats broken, machine, memory by program, checks, backups, last apply, minecraft + its log in [wtf](https://github.com/wtfutil/wtf), and keeps updating. ctrl+c quits, a number or tab goes to a box so you can scroll it. on the main pc it opens the one of the server over ssh. terminal smaller than 116x40 or no wtf: it prints everything once. boxes are in `home/dot_config/wtf/config.yml`. login + tty1 after boot get a short version (`server-status login`), `dashboard top` is btop.

history + disk growth get measured every 10 min, traffic comes from vnstat. `server-status public` is the long one with every monit check + plugin, thats also whats on the status page. `server-status problems` prints only whats broken. shepherd gives up on a service after a few failed starts in a row.

`alert.sh` checks the same problems every 5 min and mails me when smth breaks and when its fixed. only after 2 times in a row, so a restart doesnt mail. if the whole server or its internet is down theres no mail, it cant send one. `server-watch` on main pc sees that: notification after 10 min without answer. log, as root: `herd status alert`, same for every other timer in `config.scm`.

dns goes through unbound on the server itself, so the one of the provider can break. it stays as fallback in `/etc/resolv.conf`.

on main pc dns goes encrypted to quad9, with 3 others behind it (`etc/systemd/resolved.conf.d/dns-over-tls.conf`). if a wifi has a login page, that file says what to do.

if the kernel hangs the mainboard resets the machine after 2 min (`watchdog.sh`). `/var/log/watchdog.log` has the reset cause of last boot.

root stuff goes through `su -` (idk man, still need to configure it so i dont use as much sudo)

### minecraft

velocity proxy in front of a purpur server, configs in `guix/server/minecraft/files/`. runs as its own user so a bad plugin cant touch my main acc.

control it with `mc status|log|console|cmd|start|stop|restart`, it switches to the right user itself. in game theres `!status`, `!backup` and `!help`, only whoever asked sees the answer.

- if it crashes or someone does `/stop`, shepherd starts it again after 5 sec. `mc stop` keeps it off
- restart-script in spigot.yml is empty on purpose, otherwise `/restart` starts a 2nd purpur without console
- if the list of minecraft services changed: `herd restart minecraft` as root (kicks everyone) or reboot
- java 25 from guix. velocity gets 512M ram, purpur 4G (set in minecraft.scm)

the modem forwards tcp 25565 (velocity), tcp + udp 19132 (bedrock) and tcp 8079 (status page). never forward purpur.

for configs the repo only has what i changed from the default. on every start mc-run.sh + mc-deploy.sh merge that into the servers own files (yml, json, properties), so remove a key here and the server puts its default back. toml, conf, txt + datapacks cant be merged like that and get copied whole.

jars, plugins + datapacks are listed in `guix/server/minecraft/minecraft-files.txt` with url + hash, the jars arent in the repo. jars + datapack zips not on the list get removed from the server. to update, run `sh guix/server/minecraft/mc-files.sh update` on the main pc, read the diff, commit.

everything lives in `/srv/minecraft`, its own subvolume, so a backup is one snapshot. saving is off while it gets made. world, logs, bans + hyperzonelogin db are not in the repo.

backups get made every night but stay on the servers own disk. `server-backup-fetch` on the main pc gets the newest one (~7 GB, encrypted) into `~/backups/server`, decrypts + unpacks it into nothing to check that it works, and keeps the last 2. `server-status` complains if you didnt do that for 14 days.

### how join works man

```
player > velocity :25565 > hyperzonelogin (login) > purpur 127.0.0.1:25567
```

1. you connect to velocity. purpur has to be running already, otherwise everyone gets "server not found"
2. hyperzonelogin checks your account. mojang, ely.by + littleskin accounts go through yggdrasil, offline accounts do `/register` + `/login` (password 6-64 chars, 5 wrong is a 5 min lock, `/totp add` for 2fa)
3. till thats done you wait on purpur with a temp name and cant switch servers. theres no separate limbo server yet
4. logged in, you get your real name and can play

online-mode is false in velocity.toml, server.properties and proxies.velocity in paper-global.yml. looks wrong but the login already happened before purpur. all 3 have to be the same. purpur only trusts players velocity hands over (modern forwarding), connect to it directly and you get kicked.

- offline players are recognized by `match` in auth-offline.conf: all-0 uuid (zalith launcher), standard offline uuid, pcl2 uuids, or a host starting with `offline` / `o-` (docs dont explain that one, probb joining via `offline.<ip>` (?))
- email recovery is off, theres no smtp
- the docs warn that waiting on the real server with a temp name can get around ban plugins. their limbo mode (nanolimbo) would fix that, not set up

### which file does what

- `velocity/velocity.toml`: config for [velocity](https://github.com/PaperMC/Velocity) (perhaps switch to [Velocity-CTD](https://github.com/GemstoneGG/Velocity-CTD))
- `velocity/forwarding.secret` + `proxies.velocity.secret` in `purpur-server/config/paper-global.yml`: shared secret, must match
- `velocity/plugins/hyperzonelogin/`:
	- `core.conf`: which parts are on (offline auth, yggdrasil, safe, skins), db, where players wait + go after login
	- `auth-offline.conf`: password rules, lockout, email recovery, totp, what counts as offline player
	- `auth-yggd/*.conf`: yggdrasil services (mojang, ely.by, littleskin)
	- `safe.conf`: rate limits against bots
	- `data/`: db with player passwords + totp, NOT in repo
- `purpur-server/server.properties`, `purpur.yml`, `spigot.yml`, `bukkit.yml`, `config/paper-*.yml`: game config
- `home/.chezmoidata.toml`: ports, addresses + server user, for configs, firewall, monit + `mc-forward`

### ssh into that shit

normally over yggdrasil: `ssh <serverUser>@<serverAddress>` (both in `home/.chezmoidata.toml`).

if yggdrasil is down theres a tor onion service, address is onionAddress in the same file. needs tor running on main, and this in `~/.ssh/config`:

```
Host server
    HostName <the address>.onion
    User <serverUser>
    ProxyCommand nc -X 5 -x 127.0.0.1:9050 %h %p
```

keys only, no passwords, same key as main pc. the server has no github key, it clones over https. so if someone breaks in they cant push to my repos.

### site

`site-update` pulls `~/vault` and builds every note with `publish: true` into `/srv/site` (html, gemtext, gopher). the converter is in `site/`, sh + awk + lowdown, no pandoc.

anyone can see the server status at `http://<server>:8079/`, curl works too. on yggdrasil + tor also `finger status@<server>`.

`git clone git://[<server>]/dotfiles` works on yggdrasil, `git-mirror.sh` copies my public repos from github every night (list is in `config.scm`). if github locks my account i still have the code + history, also of branches that got deleted there.

ipfs is off, it ate 240mb ram for nothing. gnunet too, it used more cpu than minecraft. to turn one back on: `herd start ipfs` / `herd start gnunet` as root + put publish_ipfs / publish_gnunet back in the loop of site-update. nomadnet is also off: `herd start nomadnet`.

### music

navidrome on `http://[<server>]:4533`, plays `/srv/music`. only main pc can reach it, for phone add its yggdrasil address in `nftables.conf`. fill it from main pc: `rsync -rt --info=progress2 ~/Music/ server:/srv/music/`. first one to open the page makes the admin account.

off by default (ram), as root: `herd start navidrome`.

no backup of the music itself bc main pc has it, only of the db (playlists, play counts).

### secrets

edit with `sops guix/secrets/secrets.yaml`. age key is the same on main and the server (`/root/.config/sops/age/keys.txt` there).

has the dynv6 + duckdns token, velocity forwarding secret, purpur management secret and the mail account for alerts. they get decrypted to `/run/secrets`, `server-apply` fills the mc ones into the configs.

`alert-mail` is a [curl config](https://curl.se/docs/manpage.html#-K), the apply fails without it. most mail providers want an app password there:

```
alert-mail: |
    url = "smtps://<smtp server>:465"
    user = "<address>:<app password>"
    mail-from = "<address>"
    mail-rcpt = "<address>"
```

yggdrasil + ssh host keys arent in there yet. one mistake locks me out, so ill do that when im next to it. till then these are by hand, all in the backup (`home-`, `world-` + `system-` files):

- yggdrasil key
- onion + i2p keys (`/var/lib/arti/state`, `/var/lib/i2pd`)
- gnunet, nncp + floodgate keys
- the world, hyperzonelogin db

### new server

1. boot the guix iso, `sh guix/server/format-disk.sh /dev/sdX` (erases the disk!), then `guix system init` with the pinned channels
2. as root: `passwd root`, put the age key in `/root/.config/sops/age/keys.txt`
3. `git clone https://github.com/DeanLemans/deanlemans.github.io.git ~/vault`, then as root `chown -R <user>:users /srv/site`
4. `server-apply`
5. copy the by hand things from the backup
6. `server-apply` again, `mc start`

if i want nncp, as root: `nncp-cfgnew > /var/lib/nncp/nncp.hjson` + `chown nncp:nncp` it, after step 4

---

## New machine i totally did not test

- [ ] install chezmoi
- [ ] `chezmoi init deanlemans/dotfiles`, asks MAIN or SERVER
- [ ] `chezmoi diff` then `chezmoi apply`
- [ ] it asks per app if you want it installed (ALSO some weird ly exception)
	- said no but want it after all: `chezmoi state delete-bucket --bucket=entryState`, apply again
	- ly/floorp config to /etc also asks first, only when the file changed
- [ ] type pw in popup (or terminal, depends on what you have: run0, pkexec, doas, sudo)
- [ ] main only: restart floorp, check `about:policies` for addons

---

## Updating

- `home/` is what chezmoi puts in my home folder, `etc/` is the system files
- changed a tracked file > `chezmoi re-add`, `chezmoi cd`, commit + push
- changed smth in the repo from somewhere else > apply first, re-add after, otherwise re-add copies the old pc version over it
- `chezmoi diff` before every apply, it asks before overwriting local changes but not for kde files. `chezmoi apply --exclude=scripts` does only files, no installing
- godot/pixelorama/betterbird/floorp bookmarks rewrite their own files whenever they feel like it, so `chezmoi status` is never empty. idc, re-add when i want it saved

---

## Current Tasks

### later

- [ ] export addon settings (ublock/violentmonkey/sidebery/leechblock/dark reader/libredirect) and put them here (if nothing private in)
- [ ] create and put godot starter project on github, paste link here
- [ ] dark css for promnesia sidebar maybe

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
