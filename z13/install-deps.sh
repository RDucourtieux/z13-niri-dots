#!/usr/bin/env bash
# Dependencies of the surface-dots rice ported to niri (run once, needs sudo).
set -euo pipefail
sudo pacman -S --needed \
    quickshell awww matugen rofi playerctl brightnessctl pamixer pavucontrol \
    cliphist grim slurp swappy libnotify jq upower khal nm-connection-editor \
    blueman papirus-icon-theme qt6ct kvantum qt6-svg polkit-gnome swayidle nodejs \
    ttf-jetbrains-mono-nerd ttf-iosevka-nerd ttf-nerd-fonts-symbols inter-font
# CMU Typewriter (AUR, PKGBUILD reviewed: just copies the cm-unicode .ttf files)
paru -S --needed --skipreview ttf-cm-unicode
