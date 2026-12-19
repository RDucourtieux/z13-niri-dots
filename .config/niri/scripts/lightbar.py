#!/usr/bin/env python3
"""Z13 (GZ302) chassis window light follows the keyboard: intensity and colour.

The window light is its own HID device (0b05:18c6, report 0x5d). asusd sets its
colour but not its intensity, so this talks to it directly (protocol from z13ctl,
https://dahui.github.io/z13ctl/protocol/). It follows:
  - intensity: asus::kbd_backlight (0-3, changed by the keyboard brightness keys)
  - colour: the keyboard's Aura colour in asusd (asusctl aura effect static -c ...)
and re-sends both after suspend. Off in the quickshell settings panel (Z13 section,
lightbarFollow): the light is switched off and the script exits. Needs the uaccess udev rule from
z13/install-lightbar.sh. Launched by cfg/autostart-surface.kdl, one instance.
"""
import fcntl
import glob
import json
import os
import re
import sys

KBD_LEVEL = "/sys/class/leds/asus::kbd_backlight/brightness"
HIDRAW_SYSFS = "/sys/class/hidraw"
WINDOW_HID_ID = "0003:00000B05:000018C6"
TICK_MS = 300
SETTINGS = os.path.expanduser("~/.config/quickshell/lib/usersettings.json")


def _pkt(*b):
    return bytes(list(b) + [0] * (64 - len(b)))


def init_packets():
    return [_pkt(0x5D, 0xB9),
            _pkt(0x5D, *b"ASUS Tech.Inc."),
            _pkt(0x5D, 0x05, 0x20, 0x31, 0x00, 0x1A),
            _pkt(0x5D, 0xC0, 0x03, 0x01),                    # Z13 dynamic lighting
            _pkt(0x5D, 0xBD, 0x01, 0xFF, 0x1F, 0xFF, 0xFF, 0xFF)]  # power on


def level_packets(level):
    return [_pkt(0x5D, 0xBA, 0xC5, 0xC4, max(0, min(3, level)))]


def colour_packets(rgb):
    r, g, b = rgb
    return [_pkt(0x5D, 0xB3, 0x01, 0x00, r, g, b, 0xEB, 0x00, 0x00),  # lightbar, static
            _pkt(0x5D, 0xB5),                                       # set
            _pkt(0x5D, 0xB4)]                                       # apply


def changes(last, cur):
    """(level, colour) to send: what is known now and differs from last sent."""
    level = cur[0] if cur[0] is not None and cur[0] != last[0] else None
    colour = cur[1] if cur[1] is not None and cur[1] != last[1] else None
    return level, colour


def find_node(sysfs=HIDRAW_SYSFS):
    for d in sorted(glob.glob(os.path.join(sysfs, "hidraw*"))):
        try:
            with open(os.path.join(d, "device", "uevent")) as f:
                if "HID_ID=" + WINDOW_HID_ID not in f.read().upper():
                    continue
            with open(os.path.join(d, "device", "report_descriptor"), "rb") as f:
                if b"\x85\x5d" in f.read():
                    return "/dev/" + os.path.basename(d)
        except OSError:
            continue
    return None


def read_level(path=KBD_LEVEL):
    try:
        with open(path) as f:
            return max(0, min(3, int(f.read().strip())))
    except (OSError, ValueError):
        return None


class Daemon:
    def __init__(self):
        from gi.repository import Gio, GLib
        self.GLib = GLib
        self.bus = Gio.bus_get_sync(Gio.BusType.SYSTEM)
        self.fd = None
        self.last = (None, None)
        self.kbd_path = None
        # after resume the light forgets: re-init and send everything again
        self.bus.signal_subscribe("org.freedesktop.login1", "org.freedesktop.login1.Manager",
                                  "PrepareForSleep", "/org/freedesktop/login1", None, 0,
                                  self._on_sleep)

    def _on_sleep(self, _c, _s, _p, _i, _sig, params):
        if not params.unpack()[0]:
            self.reset()

    def reset(self):
        if self.fd is not None:
            try:
                os.close(self.fd)
            except OSError:
                pass
        self.fd, self.last = None, (None, None)

    def keyboard_colour(self):
        GLib = self.GLib
        try:
            if self.kbd_path is None:
                xml = self.bus.call_sync("xyz.ljones.Asusd", "/xyz/ljones/aura",
                                         "org.freedesktop.DBus.Introspectable", "Introspect",
                                         None, GLib.VariantType("(s)"), 0, 2000).unpack()[0]
                nodes = [n for n in re.findall(r'<node name="([^"]+)"', xml) if n.startswith("1a30")]
                if not nodes:
                    return None
                self.kbd_path = "/xyz/ljones/aura/" + nodes[0]
            mode = self.bus.call_sync("xyz.ljones.Asusd", self.kbd_path,
                                      "org.freedesktop.DBus.Properties", "Get",
                                      GLib.Variant("(ss)", ("xyz.ljones.Aura", "LedModeData")),
                                      GLib.VariantType("(v)"), 0, 2000).unpack()[0]
            return tuple(mode[2])
        except Exception:
            self.kbd_path = None  # keyboard detached or asusd restarting
            return None

    def send(self, packets):
        if self.fd is None:
            node = find_node()
            if node is None:
                return False
            self.fd = os.open(node, os.O_WRONLY)
            packets = init_packets() + packets
        try:
            for p in packets:
                os.write(self.fd, p)
            return True
        except OSError:
            self.reset()  # node changed (USB reset after resume): reopen next tick
            return False

    def tick(self):
        cur = (read_level(), self.keyboard_colour())
        level, colour = changes(self.last, cur)
        packets = (colour_packets(colour) if colour else []) + \
                  (level_packets(level) if level is not None else [])
        if packets and self.send(packets):
            self.last = (cur[0] if cur[0] is not None else self.last[0],
                         cur[1] if cur[1] is not None else self.last[1])
        return True


def enabled(path=SETTINGS):
    """Panel setting "window light follows the keyboard" (lightbarFollow), on unless set to false."""
    try:
        with open(path) as f:
            return json.load(f).get("lightbarFollow", True) is not False
    except (OSError, ValueError, AttributeError):
        return True


def switch_off():
    """Setting off: the window light goes dark instead of keeping its last level."""
    node = find_node()
    if node is None:
        return
    fd = os.open(node, os.O_WRONLY)
    try:
        for p in init_packets() + level_packets(0):
            os.write(fd, p)
    finally:
        os.close(fd)


def main():
    if not enabled():
        try:
            switch_off()
        except OSError:
            pass
        return 0
    lock = open(os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/tmp"), "z13-lightbar.lock"), "w")
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        return 0
    d = Daemon()
    d.tick()
    d.GLib.timeout_add(TICK_MS, d.tick)
    d.GLib.MainLoop().run()


if __name__ == "__main__":
    sys.exit(main())
