#!/usr/bin/env bash
# kyo-osk, the on-screen keyboard for tablet mode (source: .source_codes/kyo-osk/).
# Builds it and installs it to ~/.local/bin/kyo-osk. Safe to run again after an update.
# Needs rust (sudo pacman -S --needed rust).
set -euo pipefail

repo="$(dirname "$(dirname "$(readlink -f "$0")")")"
src="$repo/.source_codes/kyo-osk"
bin="$HOME/.local/bin/kyo-osk"

step() { printf '\n\033[1m%s\033[0m\n' "$*"; }
die() { printf '\033[31m%s\033[0m\n' "$*" >&2; exit 1; }

command -v cargo >/dev/null || die "cargo not found: sudo pacman -S --needed rust"

step "Building kyo-osk"
cargo build --release --manifest-path "$src/Cargo.toml"

step "Installing $bin"
install -Dm755 "$src/target/release/kyo-osk" "$bin"

echo "ok: kyo-osk installed."
echo "It starts with niri. To restart it now:"
echo "  pkill -x kyo-osk; ~/.config/niri/scripts/osk.sh --start"
