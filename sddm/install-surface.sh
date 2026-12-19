#!/bin/bash
# Installs the "surface" SDDM theme (matches the Quickshell lock) and makes it current.
# Copies the wallpaper awww shows now and the Quickshell avatar, since sddm can't read ~.
# Also creates /var/lib/sddm-surface, owned by the user: the shell drops the current
# wallpaper and theme colours there (utils/login-theme.sh) and the theme reads them
# through theme.conf.user, so the login follows the desktop without sudo.
# Run once: sudo ~/z13-niri-dots/sddm/install-surface.sh
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "run with sudo" >&2; exit 1; }
src="$(dirname "$(readlink -f "$0")")/themes/surface"
user="${SUDO_USER:?run with sudo from your own account}"; home="$(getent passwd "$user" | cut -d: -f6)"
dst=/usr/share/sddm/themes/surface

rm -rf "$dst"; cp -r "$src" "$dst"
wp="$(sudo -u "$user" XDG_RUNTIME_DIR="/run/user/$(id -u "$user")" awww query 2>/dev/null | sed -n 's/.*image: //p' | head -1 || true)"
[[ -n "$wp" && -f "$wp" ]] && cp "$wp" "$dst/assets/background.jpg"
[[ -f "$home/.config/quickshell/profile.jpg" ]] && cp "$home/.config/quickshell/profile.jpg" "$dst/assets/avatar.jpg"
chmod -R a+rX "$dst"

# Shared with the shell: wallpaper + colours, rewritten by the user on every change
shared=/var/lib/sddm-surface
install -d -m 755 -o "$user" -g "$(id -gn "$user")" "$shared"
ln -sfn "$shared/theme.conf.user" "$dst/theme.conf.user"
[[ -n "$wp" && -f "$wp" ]] && sudo -u "$user" bash "$home/.config/quickshell/utils/login-theme.sh" "$wp" || true

mkdir -p /etc/sddm.conf.d
printf '[Theme]\nCurrent=surface\n' > /etc/sddm.conf.d/10-theme.conf
echo "SDDM theme 'surface' installed (wallpaper: ${wp:-bundled default})"
