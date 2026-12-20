<div align="center">

# surface-dots · niri · ROG Flow Z13

![last commit](https://img.shields.io/github/last-commit/RDucourtieux/z13-niri-dots?style=for-the-badge&color=87b08a&labelColor=1e2326)
![license](https://img.shields.io/github/license/RDucourtieux/z13-niri-dots?style=for-the-badge&color=87b08a&labelColor=1e2326)
![niri](https://img.shields.io/badge/WM-niri-87b08a?style=for-the-badge&labelColor=1e2326)
![quickshell](https://img.shields.io/badge/shell-Quickshell-87b08a?style=for-the-badge&labelColor=1e2326)
![device](https://img.shields.io/badge/device-ROG_Flow_Z13_%28GZ302%29-87b08a?style=for-the-badge&labelColor=1e2326)

**[Install guide](INSTALL.md)** · **[Shortcuts](INSTALL.md#your-first-minutes)** · **[Troubleshooting](INSTALL.md#troubleshooting)** · **[Credits](#credits)**

<img src="media/screenshots/desktop.jpg" alt="Desktop: wallpaper and the bottom bar" width="100%" />

</div>

A [niri](https://github.com/YaLTeR/niri) desktop for the **ASUS ROG Flow Z13 (2025, GZ302)**, built around a [Quickshell](https://quickshell.org) shell: bar, launcher, hub, notifications, lock screen and settings, plus the scripts that make the Z13's tablet hardware work.

It started as a port of [surface-dots](https://github.com/snes19xx/surface-dots) by [@snes19xx](https://github.com/snes19xx), Hyprland dotfiles for Surface laptops. The shell's design and most of its look come from there. See [Credits](#credits).

## Screenshots

<table>
  <tr>
    <td width="50%"><img src="media/screenshots/launcher.jpg" alt="App launcher with the clipboard tab" /></td>
    <td width="50%"><img src="media/screenshots/settings.jpg" alt="Hub settings panel" /></td>
  </tr>
  <tr>
    <td align="center"><sub>Launcher (<code>Mod + Space</code>), with a clipboard tab</sub></td>
    <td align="center"><sub>Settings in the hub (<code>Mod + S</code>)</sub></td>
  </tr>
  <tr>
    <td width="50%"><img src="media/screenshots/z13-panel.jpg" alt="Z13 panel: battery, power profile, charge limit, rotation, keyboard" /></td>
    <td width="50%"><img src="media/screenshots/lock.jpg" alt="Lock screen" /></td>
  </tr>
  <tr>
    <td align="center"><sub>Z13 panel (ROG key or <code>Mod + /</code>)</sub></td>
    <td align="center"><sub>Lock screen (<code>Mod + Alt + L</code>)</sub></td>
  </tr>
</table>

<details>
<summary><strong>What this is / isn't</strong></summary>

- Config files for niri and the Quickshell shell, plus small scripts that set up the Z13 hardware.
- **Not** an automatic installer: you run each step yourself, and every script says what it writes.
- **Not** a system setup: no drivers, no kernel. Your Arch-based system must already work.

Tested on CachyOS (Arch), kernel 7.3, on a GZ302EA. On other machines the niri config and the shell may work, but the `z13/` hardware scripts won't: they look for the GZ302's USB and audio codec IDs.

</details>

## Features

**Shell**
- **Bar** at the bottom (or top), with workspaces, tray, battery and clock. It can auto-hide.
- **Launcher** with app search and a clipboard history tab.
- **Hub**: calendar and weather, quick toggles (Wi-Fi, Bluetooth, power profile, eco mode), volume and brightness, notifications grouped per app, media controls, Wi-Fi, Bluetooth and sound panels.
- **Settings panel** for the look (accent colours, colours picked from the wallpaper, popup style), the bar, screen borders, display and idle, eco mode and the Z13.
- **Wallpaper picker**, with palettes generated from the wallpaper (matugen).
- **Lock screen** that matches the shell, with fingerprint unlock (fprintd) and a touch keyboard when the keyboard is detached. A matching **SDDM login theme** is included.
- **Power menu** (`Mod + Shift + Q`), notification popups and volume/brightness indicators, in two styles.
- **Google Calendar** in the hub, with two-way sync (optional).

**ROG Flow Z13**
- **Tablet mode**: auto-rotation, touchscreen and pen mapped to the internal display, on-screen keyboard (`Mod + Alt + K`).
- **Touch gestures** on the touchscreen.
- **Light bar** that follows the keyboard backlight level and colour.
- **Z13 panel**: battery and fan readout, power profile, charge limit, rotation lock, keyboard.
- **Eco mode**: lower refresh rate, capped brightness, panel power saving, CPU power saver.
- **Fixes**: power key suspend loop, lid wake-up, right speaker silent after resume.

## Install

New to dotfiles? Follow the **[step-by-step guide](INSTALL.md)**: it explains every command, how to back up your current config and how to uninstall.

In short: install the packages, clone this repository, link five folders into `~/.config`, pick your keyboard layout, run the Z13 scripts you want, then log into the **Niri** session.

> [!WARNING]
> The `z13/install-*.sh` scripts use sudo and write to `/etc`. Each one is short: read it before running it.

## What runs what

| Software | Role |
| --- | --- |
| [niri](https://github.com/YaLTeR/niri) | the compositor: scrollable columns of windows |
| [Quickshell](https://quickshell.org) | bar, launcher, hub, notifications, lock screen, settings |
| awww · matugen | wallpaper, and colours picked from it |
| swayidle | dims, locks and suspends when idle |
| cliphist | clipboard history |
| kyo-osk (`.source_codes/kyo-osk/`) | on-screen keyboard for tablet mode |
| iio-sensor-proxy | auto-rotation in tablet mode |
| asusd (asusctl) · keyd | keyboard backlight colour, Copilot and ROG keys |
| z13-fnkeys (`z13/fnkeys/`) | Fn+F12 airplane mode, Fn+Esc Fn lock, Fn+F10 touchpad: keys the kernel drops |
| vdirsyncer · khal | Google Calendar sync (optional) |

## Things you will want to change

- **Keyboard layout**: `cfg/input.kdl` uses a custom xkb layout, `kyo` (`.config/xkb/symbols/kyo`). It's US with accents: AltGr gives an acute accent, Copilot a grave one, both together a circumflex. Put `layout "us"` (or yours) there if you don't want it.
- **Apps** in `cfg/keybinds.kdl`: Alacritty, Zen Browser, Nautilus, micro.
- **Light theme**: disabled for now, it hasn't been checked on niri yet. Everything stays on the dark theme. To try it, set `lightThemeEnabled: true` in `.config/quickshell/lib/ThemeState.qml` and `LIGHT_THEME_ENABLED=1` in `.config/quickshell/utils/theme-mode.sh`.
- **Display**: `cfg/display.kdl` sets `eDP-1` to 2560x1600@180 at scale 1.5, with on-demand VRR.

## Repository layout

| Path | What it is |
| --- | --- |
| `.config/niri/` | niri config (`config.kdl` and `cfg/*.kdl`) and the tablet scripts (rotation, gestures, light bar, idle) |
| `.config/quickshell/` | the shell |
| `.config/hypr/` | volume, brightness, media, screenshot and wallpaper scripts, and the wallpapers. The name comes from surface-dots; nothing in it is Hyprland config |
| `.config/xkb/` | the `kyo` keyboard layout |
| `.config/swappy/` | the screenshot editor: Copy or Save closes it, since it has no close button for touch |
| `z13/` | Z13 install scripts and system files (udev, logind, keyd, sleep hook), Google Calendar setup |
| `.config/gtk-theme/` · `kvantum/` · `qt6ct/` · `color-schemes/` | Everforest themes for GTK, Qt and KDE apps: the ones the shell's theme switch selects |
| `sddm/themes/surface/` | login theme matching the lock screen |
| `cursor/` | Saturnian cursors (optional, see the install guide) |
| `.source_codes/` | sources of the two helper binaries in `.config/quickshell/bin/` (`now_playing`, `papel`) |
| `INSTALL.md` | the install guide |

surface-dots also ships configs for Hyprland, Waybar, AGS, Firefox, Kitty, Spicetify and more. This repository leaves them out: they're in [surface-dots](https://github.com/snes19xx/surface-dots).

## Tests

```bash
for t in .config/quickshell/tests/*.test.sh; do bash "$t"; done
for t in .config/quickshell/tests/*.test.js; do node "$t"; done
python3 -m unittest discover -s .config/quickshell/tests
python3 -m unittest discover -s .config/niri/tests
```

## Credits

This setup is built on **[surface-dots](https://github.com/snes19xx/surface-dots)** by **Sandesh Bhandari ([@snes19xx](https://github.com/snes19xx))**, released under the MIT license. The Quickshell shell, its design, the themes, the cursors and the lock screen are his work. This repository adds the niri port and the ROG Flow Z13 support.

surface-dots asks to be cited along with the media sources it lists. Its credits are reproduced below, unchanged.

### surface-dots credits & acknowledgements

- [Everforest-GTK-Theme](https://github.com/Fausto-Korpsvart/Everforest-GTK-Theme) by Fausto-Korpsvart
- Topbar mode Rofi themes loosely based on @adi1090x's [type 7](https://github.com/adi1090x/rofi/blob/master/previews/launchers/type-7/5.png)
- `Pixeldots.qml` in sddm theme based on @mahaveergurjar's [Pixeldots](https://github.com/mahaveergurjar/sddm/tree/pixel)
- Colors: Modified from https://github.com/sainnhe/everforest
- VScode theme: Modified from Andrei Lucaci's [Everforest pro theme](https://marketplace.visualstudio.com/items?itemName=AndreiLucaci.everforest-pro)
- Kvantum theme based on [materia-everforest-kvantum](https://github.com/binEpilo/materia-everforest-kvantum)
- Dave Hoskins for [Hash without Sine](https://www.shadertoy.com/view/4djSRW)
- Some svgs are from [https://www.svgrepo.com/](https://www.svgrepo.com/) , I made some myself
- Thorium: https://thorium.rocks/ for the background visualizations in firefox custom new tab
- My design inspiration comes mainly from : [Microsoft design](https://microsoft.design/), [Material design](https://m3.material.io/blog/building-with-m3-expressive) and [calla](https://github.com/Stardust-kyun/calla). The typography and UI design used in the installer are my own original work, which I’ve also used in several of my other projects, including my website and the firefox extension.
- Big thanks to u/NoPsychology143 who gave me a giant list of bugs they encountered and I have attempted to resolve them in this update.

### surface-dots media sources

1. Photo by fffunction studio on [Unsplash](https://unsplash.com/photos/green-trees-near-mountains-during-daytime-IrWgzQ_Y_zg)
2. Photo by Brian McGowan on [Unsplash](https://unsplash.com/photos/astronaut-in-white-suit-in-grayscale-photography-I0fDR8xtApA)
3. Photo by Mimicry Hu on [Unsplash](https://unsplash.com/photos/aerial-photography-of-persons-on-plant-field-24tsXm7qGQE)
4. Photo by Bailey Zindel on [Unsplash](https://unsplash.com/photos/body-of-water-surrounded-by-trees-NRQV-hBF10M)
5. Photo by Jay Yu on [Unsplash](https://unsplash.com/photos/silhouette-of-trees-under-starry-night-atiSW3NHtUM)
6. Photo by Ben Dutton on [Unsplash](https://unsplash.com/photos/green-trees-FKrcPEZfoNU)
7. Photo by Richard Rhee on [Flickr](https://www.flickr.com/photos/rcrhee/15167206848/)
8. Photo by Cedric Chambaz on [Flickr](https://www.flickr.com/photos/cchambaz/2391578535/in/gallery-195423583@N07-72157720611385337/)
9. Photo by temo Berishvili on [Unsplash](https://www.pexels.com/photo/herd-of-animals-on-grass-field-near-mountains-1574843/)
10. Photo by Lucas Pezeta on [Unsplash](https://www.pexels.com/photo/cows-grazing-on-field-2331478/)
11. Photo by Andreas Strandman on [Unsplash](https://unsplash.com/photos/green-trees-near-body-of-water-during-daytime-sa5kZts9PGA)
12. All Rofi pictures were pulled from Pinterest; I don’t know the original owners.

#### Reuse note (from surface-dots)

Feel free to copy/steal whatever you want as long as you cite me and more importantly the listed media sources in the credits/references where applicable.
