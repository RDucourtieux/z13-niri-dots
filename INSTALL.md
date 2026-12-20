# Installation guide

This guide is for people who have never installed someone else's dotfiles. It goes one step at a time, says what each command does, and how to undo it.

> This setup is built on [surface-dots](https://github.com/snes19xx/surface-dots) by [@snes19xx](https://github.com/snes19xx), Hyprland dotfiles for Surface laptops (MIT). The shell and the look come from there. This repository ports it to niri on the ROG Flow Z13.

## Contents

- [Before you start](#before-you-start)
- [Quick install (if you know what you're doing)](#quick-install)
- [Step by step](#step-by-step)
  - [1. Install the packages](#1-install-the-packages)
  - [2. Download the dotfiles](#2-download-the-dotfiles)
  - [3. Back up your current config](#3-back-up-your-current-config)
  - [4. Link the configs](#4-link-the-configs)
  - [5. Choose your keyboard layout](#5-choose-your-keyboard-layout)
  - [6. Set up the Z13 hardware](#6-set-up-the-z13-hardware)
  - [7. Log in](#7-log-in)
- [Your first minutes](#your-first-minutes)
- [Optional extras](#optional-extras)
- [Updating](#updating)
- [Troubleshooting](#troubleshooting)
- [Uninstalling](#uninstalling)

## Before you start

**What this is**
- Config files for [niri](https://github.com/YaLTeR/niri) (the window manager) and [Quickshell](https://quickshell.org) (the bar, launcher, panels and lock screen).
- A few small scripts that set up the Z13 hardware: touchscreen gestures, light bar, power key, lid and speakers.

**What this isn't**
- Not an automatic installer. You run each step yourself, so you always know what changed.
- It doesn't install drivers or a kernel, and doesn't partition anything. Your system must already boot and work.

**You need**
- An **ASUS ROG Flow Z13 (2025, GZ302)**. It was tested on a GZ302EA. The niri and shell parts may work on other machines, but the hardware scripts won't.
- An **Arch-based distribution**: Arch, CachyOS, EndeavourOS… It was tested on CachyOS with kernel 7.3.
- An internet connection, and your user password for `sudo`.

> [!TIP]
> Commands go in a terminal. Copy them one block at a time. Lines that start with `#` are comments and do nothing.

## Quick install

If you're used to dotfiles, here's everything in one go. Otherwise, skip to [Step by step](#step-by-step).

```bash
sudo pacman -S --needed git base-devel niri xwayland-satellite xdg-desktop-portal-gnome \
  alacritty nautilus micro capitaine-cursors asusctl power-profiles-daemon iio-sensor-proxy keyd
git clone https://github.com/RDucourtieux/z13-niri-dots.git ~/z13-niri-dots
cd ~/z13-niri-dots
./z13/install-deps.sh && ./z13/fonts.sh && sudo pacman -S --needed rust && ./z13/install-osk.sh   # needs paru, see step 1
mkdir -p ~/config-backup
for d in niri quickshell hypr rofi xkb swappy; do [ -e ~/.config/$d ] && mv ~/.config/$d ~/config-backup/; done
for d in niri quickshell hypr rofi xkb swappy; do ln -s ~/z13-niri-dots/.config/$d ~/.config/$d; done
./z13/install-gestures.sh && ./z13/install-lightbar.sh && ./z13/install-panel-power.sh
./z13/install-power-key.sh && ./z13/install-lid-holdoff.sh && ./z13/install-fnkeys.sh
niri validate
```

Then pick your keyboard layout ([step 5](#5-choose-your-keyboard-layout)), log out and choose the **Niri** session.

## Step by step

### 1. Install the packages

**The base**: niri, plus the apps the shortcuts open (Alacritty terminal, Nautilus files, micro editor), the cursor theme and the Z13 services:

```bash
sudo pacman -S --needed git base-devel niri xwayland-satellite xdg-desktop-portal-gnome \
  alacritty nautilus micro capitaine-cursors asusctl power-profiles-daemon iio-sensor-proxy keyd
```

**An AUR helper.** A few packages only exist in the AUR, the community repository. The scripts use [paru](https://github.com/Morganamilo/paru). Check whether you have it:

```bash
paru --version
```

If you get "command not found", install it (CachyOS users: `sudo pacman -S paru` is enough):

```bash
git clone https://aur.archlinux.org/paru-bin.git /tmp/paru-bin
cd /tmp/paru-bin && makepkg -si
cd ~
```

### 2. Download the dotfiles

```bash
git clone https://github.com/RDucourtieux/z13-niri-dots.git ~/z13-niri-dots
cd ~/z13-niri-dots
```

The repository is about 130 MB. Everything that follows assumes it lives in `~/z13-niri-dots`.

Now install the shell's dependencies and fonts:

```bash
./z13/install-deps.sh     # Quickshell, wallpaper daemon, launcher, clipboard, screenshots, fonts…
./z13/fonts.sh            # Google fonts used by the shell, into ~/.local/share/fonts/surface
sudo pacman -S --needed rust && ./z13/install-osk.sh   # kyo-osk, the on-screen keyboard for tablet mode
```

### 3. Back up your current config

The next step replaces six folders in `~/.config`. This moves the ones you already have to `~/config-backup`, so nothing is lost:

```bash
mkdir -p ~/config-backup
for d in niri quickshell hypr rofi xkb swappy; do
  [ -e ~/.config/$d ] && mv ~/.config/$d ~/config-backup/
done
ls ~/config-backup
```

The last command lists what was moved. It's fine if it's empty.

### 4. Link the configs

Instead of copying files, we create links: `~/.config/niri` will point to `~/z13-niri-dots/.config/niri`, and so on. That way, a `git pull` in the repository updates everything at once.

```bash
for d in niri quickshell hypr rofi xkb swappy; do
  ln -s ~/z13-niri-dots/.config/$d ~/.config/$d
done
ls -l ~/.config | grep z13-niri-dots
```

You should see six lines ending in `-> /home/<you>/z13-niri-dots/.config/...`.

> [!NOTE]
> `hypr` is linked even though this setup runs niri: the volume, brightness, media, screenshot and wallpaper scripts, and the wallpapers, still live in `.config/hypr/`. It holds no Hyprland config.

### 5. Choose your keyboard layout

The config uses a custom layout called `kyo`: a US keyboard where AltGr adds an acute accent, the Copilot key a grave one, and both together a circumflex. **If you don't type on a US layout, change it now**, otherwise your keys will be wrong at the first login.

Replace `fr` with your layout code (`de`, `es`, `gb`, `us`…):

```bash
sed -i 's/layout "kyo"/layout "fr"/' ~/z13-niri-dots/.config/niri/cfg/input.kdl
```

Then check that niri accepts the config:

```bash
niri validate
```

It must end with `config is valid`. If not, the message tells you which file and line are wrong.

### 6. Set up the Z13 hardware

Each script below sets up one thing, asks for your password (it writes system files) and checks that it worked. Run the ones you want. They're independent.

```bash
./z13/install-gestures.sh      # touchscreen gestures
./z13/install-lightbar.sh      # light bar follows the keyboard backlight
./z13/install-panel-power.sh   # eco mode can lower the screen's power use
./z13/install-power-key.sh     # power key suspends cleanly (no suspend loop)
./z13/install-lid-holdoff.sh   # back to sleep after 5 s if woken with the lid closed
./z13/install-fnkeys.sh        # Fn+F12 airplane mode, Fn+Esc Fn lock, Fn+F10 touchpad
./z13/install-bt-audio.sh      # Bluetooth headphones/DAC back with sound after sleep (no sudo)
```

What each one writes:

| Script | System file |
| --- | --- |
| `install-gestures.sh` | `/etc/udev/rules.d/70-z13-touchscreen.rules` (also installs `python-evdev`) |
| `install-lightbar.sh` | `/etc/udev/rules.d/70-z13-lightbar.rules` |
| `install-panel-power.sh` | `/etc/udev/rules.d/70-z13-panel-power.rules` |
| `install-power-key.sh` | `/etc/systemd/logind.conf.d/z13-power-key.conf` |
| `install-lid-holdoff.sh` | `/etc/systemd/logind.conf.d/z13-lid-holdoff.conf` |
| `install-fnkeys.sh` | `/etc/systemd/system/z13-fnkeys.service` and `/usr/local/lib/z13/z13-fnkeys.py` (the kernel drops these three keys; the service reads them on the keyboard itself) |
| `install-bt-audio.sh` | Nothing in the system: a user service, `~/.config/systemd/user/bt-a2dp-guard.service` and `~/.local/lib/z13/bt-a2dp-guard.sh`. Some Bluetooth audio devices (e.g. HiBy W4) come back from sleep connected over Bluetooth LE only: "connected", but with no sound. The service then connects their classic audio profile (A2DP). Log: `journalctl --user -u bt-a2dp-guard` |

Two more fixes have no script yet:

```bash
# Right speaker silent after waking up: reloads the amplifier driver when it fails
sudo install -Dm755 z13/etc/systemd/system-sleep/z13-cs35l41-fix /usr/lib/systemd/system-sleep/z13-cs35l41-fix

# keyd: makes the ROG key (Fn+Space) open the Z13 panel, and, with the "kyo"
# layout, turns the Copilot key into the accent key.
# Careful: this replaces any /etc/keyd/default.conf you already have.
sudo install -Dm644 z13/etc/keyd/default.conf /etc/keyd/default.conf
sudo systemctl enable --now keyd
sudo keyd reload   # if keyd was already running
```

### 7. Log in

- **You have a login screen** (SDDM, GDM, ly…): log out, pick the **Niri** session (often in a menu at a corner of the screen) and log in.
- **You boot to a text console**: log in, then type `niri-session`.

## Your first minutes

`Mod` is the **Windows key** (Super).

| Shortcut | What it does |
| --- | --- |
| `Mod + Shift + Esc` | **shows every shortcut** |
| `Mod + Space` | app launcher |
| `Mod + Return` | terminal (Alacritty) |
| `Mod + S` | hub: quick settings, sound, notifications |
| `Mod + /` or the ROG key | Z13 panel |
| `Mod + Q` | close the window |
| `Mod + ← / →` (or `H` / `L`) | move between windows |
| `Mod + ↑ / ↓` | move between workspaces |
| `Mod + 1…9` | go to workspace 1…9 |
| `Mod + F` | maximize the window |
| `Mod + O` | overview of all windows |
| `Mod + Shift + S` | screenshot of an area |
| `Mod + Alt + L` | lock the screen |
| `Mod + Shift + Q` | power menu (log out, restart, shut down) |
| `Mod + Alt + K` | on-screen keyboard |
| `Mod + Alt + R` | lock or unlock screen rotation |

niri arranges windows in **columns that scroll sideways**: a new window opens to the right of the current one, nothing gets squeezed. The [niri introduction](https://github.com/YaLTeR/niri/wiki/Getting-Started) explains the idea in a few minutes.

**Things to adapt** (all in `~/z13-niri-dots/.config/niri/cfg/`, niri reloads them as soon as you save):
- `keybinds.kdl`: the apps behind the shortcuts. `Mod + B` opens the Zen browser (`paru -S zen-browser-bin`), so change it to `firefox` or your browser.
- `display.kdl`: screen resolution and scaling (2560x1600 at 180 Hz, scale 1.5).
- `autostart-surface.kdl`: what starts with the session.

## Optional extras

- **Login screen matching the lock screen** (SDDM only): `sudo ./sddm/install-surface.sh`
- **Saturnian cursors**: `./cursor/install.sh`, then set `xcursor-theme "Saturnian-Night"` in `cfg/misc.kdl`.
- **Google Calendar in the hub**: follow `z13/calendar/GUIDE.md`, then run `./z13/install-calendar.sh`.
- **Fingerprint unlock**: `sudo pacman -S fprintd`, then `fprintd-enroll`.

The light theme is disabled for now: it hasn't been checked on niri yet.

## Updating

```bash
cd ~/z13-niri-dots
git pull
```

Thanks to the links, the new config is live right away. If something you changed yourself conflicts, git will tell you: `git stash`, `git pull`, then `git stash pop` puts your changes back on top.

## Troubleshooting

**Black screen, or no bar after logging in**
Press `Mod + Return` to open a terminal (or `Ctrl + Alt + F3` for a text console), then:
```bash
niri validate     # is the niri config valid?
qs log            # the shell's log, if it is running
qs                # otherwise, starts the shell by hand and prints its errors
```

**My keys type the wrong letters**
The `kyo` layout is still active: go back to [step 5](#5-choose-your-keyboard-layout).

**`Mod + Return` does nothing**
Alacritty isn't installed (`sudo pacman -S alacritty`), or change the terminal in `keybinds.kdl`.

**Gestures or the light bar don't work**
Run the matching script from [step 6](#6-set-up-the-z13-hardware) again and read its last line, then restart the computer. The light bar also needs asusd: `systemctl status asusd`.

**Quickshell warns it was "built against" another Qt version**
Your system updated Qt but not Quickshell. Reinstall it once the distribution ships a rebuild (`sudo pacman -Syu`).

**I want my old desktop back**
At the login screen, pick your previous session. Your old config is in `~/config-backup` (see below).

## Uninstalling

```bash
# Remove the links and put your old config back
for d in niri quickshell hypr rofi xkb swappy; do
  [ -L ~/.config/$d ] && rm ~/.config/$d
done
mv ~/config-backup/* ~/.config/ 2>/dev/null

# Remove the Z13 system files you installed
sudo rm -f /etc/udev/rules.d/70-z13-{touchscreen,lightbar,panel-power}.rules \
  /etc/systemd/logind.conf.d/z13-{power-key,lid-holdoff}.conf \
  /usr/lib/systemd/system-sleep/z13-cs35l41-fix
sudo systemctl disable --now z13-fnkeys.service 2>/dev/null
sudo rm -f /etc/systemd/system/z13-fnkeys.service /usr/local/lib/z13/z13-fnkeys.py
sudo udevadm control --reload && sudo systemctl reload systemd-logind
systemctl --user disable --now bt-a2dp-guard.service 2>/dev/null
rm -f ~/.config/systemd/user/bt-a2dp-guard.service ~/.local/lib/z13/bt-a2dp-guard.sh
```

If you copied the keyd file, also run `sudo systemctl disable --now keyd && sudo rm /etc/keyd/default.conf`. Finally, `rm -rf ~/z13-niri-dots` deletes the repository.
