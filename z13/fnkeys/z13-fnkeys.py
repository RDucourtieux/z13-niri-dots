#!/usr/bin/env python3
"""Fn keys of the ROG Flow Z13 (GZ302EA) keyboard that never reach the desktop.

The keyboard (USB 0b05:1a30, interface 0) sends them, but the kernel loses them:
  - Fn+F12 (airplane): report 0x03 byte 0x88. The HID descriptor calls report 3 a
    1-bit "Wireless Radio Button", so hid-input always reads 0 and KEY_RFKILL never
    fires. Here: rfkill block all / unblock all.
  - Fn+Esc (Fn lock): hid-asus turns it into KEY_FN_ESC, which keyd cannot pass on
    (code above 255), and nothing tells the keyboard to swap its row. Here: feature
    report 5a d0 4e <1|0> (1 = F1-F12 without Fn, the default; 0 = media keys
    without Fn), kept across reboots and sent again when the keyboard comes back.
  - Fn+F10 (touchpad): KEY_F21 reaches niri, but niri can only switch off every
    touchpad (touchd's virtual one too). Here: the keyboard touchpad's input
    device is inhibited (sysfs), nothing else.

hidraw gets a copy of every report, so the kernel and keyd keep working as before.
Each action is written to /run/z13-fnkeys/osd for the shell's OSD (ThemeOSD.qml).
Runs as root (z13-fnkeys.service, installed by z13/install-fnkeys.sh).
"""
import fcntl
import glob
import os
import subprocess
import sys
import time

HIDRAW_SYSFS = "/sys/class/hidraw"
INPUT_SYSFS = "/sys/class/input"
RFKILL_SYSFS = "/sys/class/rfkill"
STATE = "/var/lib/z13-fnkeys/fnlock"
OSD = "/run/z13-fnkeys/osd"
TOUCHPAD_NAME = "ASUSTeK Computer Inc. GZ302EA-Keyboard Touchpad"


def action_for(report):
    """Key press in a raw report -> airplane / fnlock / touchpad, else None."""
    if len(report) < 2:
        return None
    if report[0] == 0x03 and report[1] == 0x88:
        return "airplane"
    if report[0] == 0x5A:
        return {0x4E: "fnlock", 0x6B: "touchpad"}.get(report[1])
    return None


def fnlock_report(mode):
    buf = bytearray(64)
    buf[0:4] = bytes([0x5A, 0xD0, 0x4E, 1 if mode == "fkeys" else 0])
    return bytes(buf)


def toggled(mode):
    return "media" if mode == "fkeys" else "fkeys"


def load_fnlock(path=STATE):
    try:
        with open(path) as f:
            v = f.read().strip()
    except OSError:
        return "fkeys"
    return v if v in ("fkeys", "media") else "fkeys"


def save_fnlock(path, mode):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as f:
        f.write(mode + "\n")


def airplane_command(soft_states):
    """rfkill soft states ("0" = radio on): any radio on -> block, else unblock."""
    return "block" if any(s.strip() == "0" for s in soft_states) else "unblock"


def find_hidraw(sysfs=HIDRAW_SYSFS):
    for d in sorted(glob.glob(os.path.join(sysfs, "hidraw*"))):
        p = os.path.realpath(os.path.join(d, "device"))
        if ":0B05:1A30." in p.upper() and ":1.0/" in p:
            return "/dev/" + os.path.basename(d)
    return None


def find_touchpad(sysfs=INPUT_SYSFS):
    for d in sorted(glob.glob(os.path.join(sysfs, "input*"))):
        try:
            with open(os.path.join(d, "name")) as f:
                if f.read().strip() == TOUCHPAD_NAME:
                    return d
        except OSError:
            pass
    return None


# --- actions (root) ---

def osd(text):
    try:
        os.makedirs(os.path.dirname(OSD), exist_ok=True)
        with open(OSD, "w") as f:
            f.write(f"{text} {time.monotonic():.3f}\n")
        os.chmod(OSD, 0o644)
    except OSError as e:
        print("osd:", e, file=sys.stderr, flush=True)


def send_fnlock(fd, mode):
    report = fnlock_report(mode)
    HIDIOCSFEATURE = (3 << 30) | (len(report) << 16) | (ord("H") << 8) | 0x06
    fcntl.ioctl(fd, HIDIOCSFEATURE, report)


def do_airplane():
    states = []
    for d in glob.glob(os.path.join(RFKILL_SYSFS, "rfkill*")):
        try:
            with open(os.path.join(d, "soft")) as f:
                states.append(f.read())
        except OSError:
            pass
    cmd = airplane_command(states)
    subprocess.run(["rfkill", cmd, "all"], check=False)
    osd("airplane " + ("on" if cmd == "block" else "off"))


def do_touchpad():
    d = find_touchpad()
    if not d:
        return
    path = os.path.join(d, "inhibited")
    with open(path) as f:
        off = f.read().strip() == "1"
    with open(path, "w") as f:
        f.write("0" if off else "1")
    osd("touchpad " + ("on" if off else "off"))


def serve(node):
    mode = load_fnlock()
    fd = os.open(node, os.O_RDWR)
    try:
        send_fnlock(fd, mode)
        print(f"{node}: Fn lock {mode}", flush=True)
        while True:
            act = action_for(os.read(fd, 64))
            try:
                if act == "airplane":
                    do_airplane()
                elif act == "touchpad":
                    do_touchpad()
                elif act == "fnlock":
                    mode = toggled(mode)
                    send_fnlock(fd, mode)
                    save_fnlock(STATE, mode)
                    osd("fnlock " + mode)
            except OSError as e:
                if act == "fnlock":
                    raise
                print(f"{act}:", e, file=sys.stderr, flush=True)
    finally:
        os.close(fd)


def main():
    while True:
        node = find_hidraw()
        if node:
            try:
                serve(node)
            except OSError as e:  # keyboard detached, suspend...
                print(f"{node}: {e}", flush=True)
        time.sleep(2)


if __name__ == "__main__":
    main()
