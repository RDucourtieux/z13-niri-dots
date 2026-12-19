#!/usr/bin/env bash
# Dépendances du rice surface-dots porté sur niri (à lancer une fois, demande sudo).
set -euo pipefail
sudo pacman -S --needed \
    quickshell awww matugen rofi playerctl brightnessctl pamixer pavucontrol \
    cliphist grim slurp swappy libnotify jq upower khal nm-connection-editor \
    blueman papirus-icon-theme qt6ct kvantum qt6-svg polkit-gnome swayidle nodejs \
    ttf-jetbrains-mono-nerd ttf-iosevka-nerd ttf-nerd-fonts-symbols inter-font
# CMU Typewriter (AUR, PKGBUILD relu : simple copie des .ttf de cm-unicode)
paru -S --needed --skipreview ttf-cm-unicode
