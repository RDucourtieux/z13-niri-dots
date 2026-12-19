#!/usr/bin/env bash
# Polices Google utilisées par le shell, depuis le dépôt officiel google/fonts (OFL).
# Remplace ttf-google-fonts-git (~2 Go) par les seuls fichiers nécessaires.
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
    curl -fsSL --retry 2 -o "$out" "$url" || { echo "échec : $f" >&2; rm -f "$out"; exit 1; }
done
fc-cache -f "$DEST" >/dev/null
echo "polices installées dans $DEST"
