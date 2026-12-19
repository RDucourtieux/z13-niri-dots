#!/usr/bin/env python3
"""Fn+F9 (the Z13 keyboard sends Super+P): cycle the screens, like Win+P.

  extend -> external only -> laptop only -> extend

niri cannot mirror outputs, so there is no "duplicate". Each press shows a
notification. In "external only" a guard runs in the background: if the external
screen goes away while the laptop screen is off, the laptop screen comes back on.
Bound to Mod+P in ~/.config/niri/cfg/shell-surface.kdl.
"""
import json
import os
import subprocess
import sys
import time

LAPTOP = "eDP-1"
ORDER = ["extend", "external", "laptop"]
LABELS = {"extend": "Extend", "external": "External screen only", "laptop": "Laptop screen only"}


def is_on(o):
    return o.get("current_mode") is not None


def externals(outs):
    return sorted(n for n in outs if n != LAPTOP)


def current_mode(outs):
    """extend / external / laptop, or None without an external screen."""
    ext = externals(outs)
    if not ext:
        return None
    laptop_on = LAPTOP in outs and is_on(outs[LAPTOP])
    ext_on = any(is_on(outs[n]) for n in ext)
    if laptop_on and not ext_on:
        return "laptop"
    if ext_on and not laptop_on:
        return "external"
    return "extend"


def next_mode(mode):
    return ORDER[(ORDER.index(mode) + 1) % len(ORDER)] if mode in ORDER else "extend"


def commands(mode, outs):
    """(output, on|off) in order: what stays lit is switched on first."""
    want = {n: (n == LAPTOP and mode != "external") or (n != LAPTOP and mode != "laptop")
            for n in [LAPTOP] + externals(outs)}
    on = [(n, "on") for n, v in want.items() if v]
    off = [(n, "off") for n, v in want.items() if not v]
    return on + off


def needs_rescue(outs):
    """Laptop screen off and no external screen lit: nothing would show."""
    laptop_off = LAPTOP in outs and not is_on(outs[LAPTOP])
    return laptop_off and not any(is_on(outs[n]) for n in externals(outs))


def outputs():
    return json.loads(subprocess.run(["niri", "msg", "--json", "outputs"],
                                     capture_output=True, text=True, check=True).stdout)


def notify(body):
    subprocess.run(["notify-send", "-a", "Display", "-i", "video-display",
                    "-h", "string:x-canonical-private-synchronous:display-mode",
                    "Screens", body], check=False)


def guard():
    while True:
        time.sleep(2)
        try:
            outs = outputs()
        except (subprocess.CalledProcessError, ValueError):
            continue
        if needs_rescue(outs):
            subprocess.run(["niri", "msg", "output", LAPTOP, "on"], check=False)
            return
        if current_mode(outs) != "external":
            return


def main():
    if sys.argv[1:] == ["--guard"]:
        guard()
        return
    outs = outputs()
    mode = current_mode(outs)
    if mode is None:
        notify("No external screen connected")
        return
    new = next_mode(mode)
    for name, state in commands(new, outs):
        subprocess.run(["niri", "msg", "output", name, state], check=False)
    notify(LABELS[new])
    if new == "external":
        subprocess.Popen([sys.executable, os.path.abspath(__file__), "--guard"],
                         start_new_session=True)


if __name__ == "__main__":
    main()
