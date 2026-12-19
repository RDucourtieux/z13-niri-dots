#!/usr/bin/env bash
# Google fonts used by the shell, from the official google/fonts repository (OFL).
# Replaces ttf-google-fonts-git (~2 GB) with just the files needed.
set -euo pipefail
DEST="$HOME/.local/share/fonts/surface"
BASE="https://github.com/google/fonts/raw/main/ofl"
mkdir -p "$DEST"
files=(
    "manrope/Manrope[wght].ttf"
    "newsreader/Newsreader[opsz,wght].ttf"
    "newsreader/Newsreader-Italic[opsz,wght].ttf"
    "dmmono/DMMono-Light.ttf"
    "dmmono/DMMono-Regular.ttf"
    "dmmono/DMMono-Medium.ttf"
    "dmmono/DMMono-Italic.ttf"
    "fraunces/Fraunces[SOFT,WONK,opsz,wght].ttf"
    "lora/Lora[wght].ttf"
    "lora/Lora-Italic[wght].ttf"
    "ebgaramond/EBGaramond[wght].ttf"
    "ebgaramond/EBGaramond-Italic[wght].ttf"
)
for f in "${files[@]}"; do
    out="$DEST/$(basename "$f")"
    [[ -s $out ]] && continue
    url="$BASE/$(printf '%s' "$f" | sed 's/\[/%5B/g; s/\]/%5D/g')"
    curl -fsSL --retry 2 -o "$out" "$url" || { echo "failed: $f" >&2; rm -f "$out"; exit 1; }
done
fc-cache -f "$DEST" >/dev/null
echo "fonts installed in $DEST"
