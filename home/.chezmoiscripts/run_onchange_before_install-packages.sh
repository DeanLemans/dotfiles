#!/bin/sh
# asks /app, reruns when this file changes. ask again: chezmoi state delete-bucket --bucket=entryState
# arch names ∴ w/o pacman only prints list. server packages are in guix/server/
set -eu
. "$CHEZMOI_SOURCE_DIR/.lib/as_root.sh"

machine=${DOTFILES_MACHINE:?"not set, run chezmoi init first"}
[ "$machine" != server ] || exit 0

if ! { : < /dev/tty; } 2> /dev/null; then
	echo "install-packages: no terminal, nothing asked or installed. to get asked:" >&2
	echo "    chezmoi state delete-bucket --bucket=entryState && chezmoi apply" >&2
	exit 0
fi

# "package:what its for"
pkgs="fish:shell
fastfetch:greeting in fish
kitty:terminal
zed:editor
emacs:editor
lazygit:git ui
zoxide:cd replacement
bat:cat replacement
eza:ls replacement
dust:du replacement
duf:df replacement
nemo:file manager
godot:game engine
equibop:discord client
betterbird-bin:mail
flatpak:for obs + pixelorama
inotify-tools:instant link-agents-watch
ripgrep:grep replacement, agents use it
fd:find replacement, agents use it
jq:edit json
go-yq:edit yaml + toml
shellcheck:shell script lint
shfmt:shell script format
difftastic:diffs in lazygit
git-delta:diffs in chezmoi + lazygit
uv:python packages, promnesia
ast-grep:search code by structure
yggdrasil:reach server
tor:reach server when yggdrasil is down
openbsd-netcat:ssh over tor
socat:mc-forward, minecraft over yggdrasil
libnotify:server-watch, server is down
rsync:server-backup-fetch
age:open server backups
sops:edit guix/secrets
guile:guix/check.sh
shunit2:guix/check.sh
nftables:guix/check.sh
quickjs-ng:guix/check.sh
lowdown:site build
floorp-bin:browser"
aur="albert:launcher
chezmoi_modify_manager:kde configs, apply fails without it
wak-git:site build + guix/check.sh"
flatpaks="com.obsproject.Studio:obs
com.orama_interactive.Pixelorama:pixelorama"

has_login_manager() {
	[ -e /etc/systemd/system/display-manager.service ] && return 0
	for dm in plasmalogin sddm gdm lightdm greetd lemurs ly xdm; do
		PATH=$PATH:/usr/sbin:/sbin command -v "$dm" > /dev/null 2>&1 && return 0
	done
	return 1
}
has_login_manager || pkgs="$pkgs
ly:login manager"

# "name:why" lines > names $1 says are missing + got a yes
ask_missing_packages() { # check-command lines
	printf '%s\n' "$2" | while IFS=: read -r name why; do
		if ! "$1" "$name" && ask_yes_no "install $name ($why)?"; then
			printf '%s ' "$name"
		fi
	done
}
pacman_has_package() { pacman -Q "$1" > /dev/null 2>&1; }
flatpak_has_app() { flatpak info "$1" > /dev/null 2>&1; }

if command -v pacman > /dev/null 2>&1; then
	chosen=$(ask_missing_packages pacman_has_package "$pkgs")
	# unquoted ∴ splits into package names
	[ -n "$chosen" ] && as_root pacman -S --needed $chosen

	if command -v paru > /dev/null 2>&1; then
		chosen=$(ask_missing_packages pacman_has_package "$aur")
		[ -n "$chosen" ] && paru --sudo "$(root_tool_name)" -S --needed $chosen
	else
		echo "install-packages: no paru, skipped aur stuff" >&2
	fi
else
	echo "install-packages: no pacman on $(uname -s), install by hand if wanted (arch names):" >&2
	printf '%s\n%s\n' "$pkgs" "$aur" | sed 's/^/    /' >&2
fi

if command -v flatpak > /dev/null 2>&1; then
	chosen=$(ask_missing_packages flatpak_has_app "$flatpaks")
	if [ -n "$chosen" ]; then
		flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
		flatpak install -y --noninteractive flathub $chosen
	fi
fi

if ! command -v promnesia > /dev/null 2>&1 && command -v uv > /dev/null 2>&1 &&
	ask_yes_no "install promnesia (browser history, uv)?"; then
	uv tool install 'promnesia[all]' --with browserexport --with sqlite_backup --with google_takeout_parser \
		--with git+https://github.com/karlicoss/rexport --with git+https://github.com/karlicoss/ghexport \
		--with git+https://github.com/purarue/HPI --with git+https://github.com/purarue/discord_data --with urlextract
fi
