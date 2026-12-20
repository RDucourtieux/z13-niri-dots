#!/usr/bin/env python3
"""touchd — touch gestures for the Z13 under niri (session "niri (surface)").

Grabs the real touchscreen so that apps only see what touchlogic.Engine forwards:
  * a virtual touchscreen gets 1-2 finger input (scroll, zoom, tap...);
  * a virtual touchpad gets 3-4 finger swipes, which niri handles as its own
    touchpad gestures (columns, workspaces, overview — the view follows the fingers);
  * 1-finger swipes from a screen edge run ACTIONS;
  * a 1-finger press and hold becomes a right click, sent by a virtual absolute
    pointer (not on the on-screen keyboard, wvkbd or squeekboard, where a key must
    light up as soon as it is touched and repeat while held).
If touchd dies the grab goes away with it and the touchscreen works directly again.
Started (and restarted) by ../gestures.sh. Needs python-evdev, read access to the
touchscreen (udev rule 70-z13-touchscreen) and write access to /dev/uinput.
"""
import json
import os
import select
import signal
import subprocess
import sys
import threading
import time

import evdev
from evdev import AbsInfo, UInput
from evdev import ecodes as E

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import touchlogic as T  # noqa: E402

DEVICE = os.environ.get("TOUCHD_DEVICE", "/dev/input/z13-touchscreen")
OUTPUT = "eDP-1"
HOME = os.path.expanduser("~")
ACTIONS = {
    "bottom": [HOME + "/.config/niri/scripts/osk.sh"],      # on-screen keyboard
    "right": ["qs", "ipc", "call", "shell", "hub"],
    "top": ["qs", "ipc", "call", "shell", "z13"],
    "left": ["qs", "ipc", "call", "shell", "drawer"],
}
PAD_RES = 12  # virtual touchpad units per mm
OSK_STATE = os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/tmp"), "osk-visible")
OSK_HEIGHT = (400, 300)  # wvkbd height in logical px, portrait / landscape (-H / -L in ../osk.sh)
POINTER_MAX = 65535
TOOLS = {1: E.BTN_TOOL_FINGER, 2: E.BTN_TOOL_DOUBLETAP, 3: E.BTN_TOOL_TRIPLETAP, 4: E.BTN_TOOL_QUADTAP}


class Transform(threading.Thread):
    """niri transform of the internal screen (and the logical layout of every output),
    refreshed in the background."""

    def __init__(self):
        super().__init__(daemon=True)
        self.value = "Normal"
        self.outputs = {}   # name -> niri "logical" dict (x, y, width, height, ...)

    def poll(self):
        try:
            out = subprocess.run(["niri", "msg", "--json", "outputs"], capture_output=True, timeout=2).stdout
            outputs = {k: v["logical"] for k, v in json.loads(out).items() if v.get("logical")}
            self.value = outputs[OUTPUT]["transform"]
            self.outputs = outputs
        except Exception:
            pass

    def run(self):
        while True:
            self.poll()
            time.sleep(1.5)


class Pad:
    """Virtual touchpad fed with finger positions in mm."""

    def __init__(self, name="touchd touchpad"):
        self.w, self.h = round(T.PAD_MM[0] * PAD_RES), round(T.PAD_MM[1] * PAD_RES)
        ax, ay = AbsInfo(0, 0, self.w, 0, 0, PAD_RES), AbsInfo(0, 0, self.h, 0, 0, PAD_RES)
        caps = {
            E.EV_KEY: [E.BTN_LEFT, E.BTN_TOUCH] + list(TOOLS.values()),
            E.EV_ABS: [(E.ABS_X, ax), (E.ABS_Y, ay), (E.ABS_MT_SLOT, AbsInfo(0, 0, 4, 0, 0, 0)),
                       (E.ABS_MT_POSITION_X, ax), (E.ABS_MT_POSITION_Y, ay),
                       (E.ABS_MT_TRACKING_ID, AbsInfo(0, 0, 65535, 0, 0, 0))],
        }
        # Bluetooth bus: libinput then calls it an external touchpad and does not
        # suspend it in tablet mode (keyboard detached) like the Z13's own touchpad.
        # Only other effect: pointer acceleration, which niri's gestures do not use.
        self.ui = UInput(caps, name=name, bustype=E.BUS_BLUETOOTH, vendor=0x1, product=0x2,
                         input_props=[E.INPUT_PROP_POINTER, E.INPUT_PROP_BUTTONPAD])
        self.n, self.tid = 0, 0

    def _xy(self, x, y):
        return (min(self.w, max(0, round(x * PAD_RES))), min(self.h, max(0, round(y * PAD_RES))))

    def fingers(self, fs):
        w = self.ui.write
        if not fs:
            for i in range(self.n):
                w(E.EV_ABS, E.ABS_MT_SLOT, i)
                w(E.EV_ABS, E.ABS_MT_TRACKING_ID, -1)
            if self.n:
                w(E.EV_KEY, E.BTN_TOUCH, 0)
                w(E.EV_KEY, TOOLS[self.n], 0)
            self.n = 0
        else:
            fs = fs[:4]
            new = self.n == 0
            for i, (x, y) in enumerate(fs):
                px, py = self._xy(x, y)
                w(E.EV_ABS, E.ABS_MT_SLOT, i)
                if new:
                    self.tid = (self.tid + 1) % 65535
                    w(E.EV_ABS, E.ABS_MT_TRACKING_ID, self.tid)
                w(E.EV_ABS, E.ABS_MT_POSITION_X, px)
                w(E.EV_ABS, E.ABS_MT_POSITION_Y, py)
                if i == 0:
                    w(E.EV_ABS, E.ABS_X, px)
                    w(E.EV_ABS, E.ABS_Y, py)
            if new:
                self.n = len(fs)
                w(E.EV_KEY, E.BTN_TOUCH, 1)
                w(E.EV_KEY, TOOLS[self.n], 1)
        self.ui.syn()


class Pointer:
    """Virtual absolute pointer, only used to right click. niri spreads absolute pointers
    over the bounding box of all outputs (input/mod.rs, on_pointer_motion_absolute)."""

    def __init__(self, name="touchd pointer"):
        ax = AbsInfo(0, 0, POINTER_MAX, 0, 0, 0)
        caps = {E.EV_KEY: [E.BTN_LEFT, E.BTN_RIGHT, E.BTN_MIDDLE], E.EV_ABS: [(E.ABS_X, ax), (E.ABS_Y, ax)]}
        self.ui = UInput(caps, name=name)

    def right_click(self, x, y):
        """x, y: 0..1 across niri's global bounding box."""
        w = self.ui.write
        w(E.EV_ABS, E.ABS_X, round(min(1, max(0, x)) * POINTER_MAX))
        w(E.EV_ABS, E.ABS_Y, round(min(1, max(0, y)) * POINTER_MAX))
        self.ui.syn()
        time.sleep(0.02)   # let the client get the pointer enter first
        w(E.EV_KEY, E.BTN_RIGHT, 1)
        self.ui.syn()
        time.sleep(0.02)
        w(E.EV_KEY, E.BTN_RIGHT, 0)
        self.ui.syn()


def to_global(outputs, fx, fy):
    """(fx, fy) on the internal screen -> 0..1 across the bounding box of all outputs."""
    o = outputs.get(OUTPUT)
    if not o:
        return fx, fy
    x0 = min(v["x"] for v in outputs.values())
    y0 = min(v["y"] for v in outputs.values())
    x1 = max(v["x"] + v["width"] for v in outputs.values())
    y1 = max(v["y"] + v["height"] for v in outputs.values())
    gx = o["x"] + fx * o["width"]
    gy = o["y"] + fy * o["height"]
    return (gx - x0) / max(1, x1 - x0), (gy - y0) / max(1, y1 - y0)


class Squeekboard(threading.Thread):
    """Follows squeekboard's D-Bus Visible property, and knows its height."""

    BUS = ["--session", "--dest", "sm.puri.OSK0", "--object-path", "/sm/puri/OSK0"]

    def __init__(self):
        super().__init__(daemon=True)
        self.visible = False
        self.scale = (1.0, 1.0)   # gsettings sm.puri.Squeekboard, landscape / portrait

    def _read(self):
        try:
            out = subprocess.run(["gdbus", "call"] + self.BUS + ["--method", "org.freedesktop.DBus.Properties.Get",
                                 "sm.puri.OSK0", "Visible"], capture_output=True, text=True, timeout=2).stdout
            self.visible = "true" in out
        except Exception:
            self.visible = False
        try:
            self.scale = tuple(float(subprocess.run(
                ["gsettings", "get", "sm.puri.Squeekboard", f"scale-in-{k}-screen-orientation"],
                capture_output=True, text=True, timeout=2).stdout) for k in ("horizontal", "vertical"))
        except Exception:
            pass

    def run(self):
        while True:
            try:
                mon = subprocess.Popen(["gdbus", "monitor"] + self.BUS, stdout=subprocess.PIPE,
                                       stderr=subprocess.DEVNULL, stdin=subprocess.DEVNULL, text=True)
                self._read()
                for line in mon.stdout:
                    if "'Visible': <true>" in line:
                        self.visible = True
                    elif "'Visible': <false>" in line or "does not have an owner" in line:
                        self.visible = False
                    elif "is owned by" in line:
                        self._read()
            except Exception:
                pass
            self.visible = False
            time.sleep(5)

    def fraction(self, o):
        """Height of the keyboard / height of the screen, as squeekboard 1.43 sizes it
        (state.rs, get_preferred_height_and_arrangement) on the Z13: "wide" layout,
        a third of the height in landscape, 5/16 of the width in portrait."""
        if o["width"] > o["height"]:
            f = self.scale[0] / 3
        else:
            f = self.scale[1] * 5 / 16 * o["width"] / o["height"]
        return min(f, 2 / 3)


def osk_visible():
    try:
        with open(OSK_STATE) as f:
            return f.read().strip() == "on"
    except OSError:
        return False


class Out:
    def __init__(self, screen, pad, pointer, tr, squeek):
        self.screen, self.pad, self.pointer, self.tr, self.squeek = screen, pad, pointer, tr, squeek

    def touchscreen(self, events):
        for (t, c, v) in events:
            self.screen.write(t, c, v)

    def touchpad(self, fingers):
        self.pad.fingers(fingers)

    def long_press_ok(self, fx, fy):
        """No long press on the on-screen keyboard (bottom of the internal screen)."""
        o = self.tr.outputs.get(OUTPUT)
        if not o:
            return True
        kbd = 0.0
        if osk_visible():
            kbd = (OSK_HEIGHT[1] if o["width"] > o["height"] else OSK_HEIGHT[0]) / o["height"]
        if self.squeek.visible:
            kbd = max(kbd, self.squeek.fraction(o))
        return kbd == 0 or fy < 1 - kbd - 0.02   # small margin above the keys

    def right_click(self, fx, fy):
        gx, gy = to_global(self.tr.outputs, fx, fy)
        print(f"touchd: right click at {fx:.3f},{fy:.3f} of {OUTPUT} ({self.tr.value}) "
              f"-> {gx:.3f},{gy:.3f} of all outputs", flush=True)
        self.pointer.right_click(gx, gy)

    def action(self, edge):
        cmd = ACTIONS.get(edge)
        if cmd:
            subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                             stderr=subprocess.DEVNULL, start_new_session=True)


def main():
    dev = evdev.InputDevice(DEVICE)
    caps = dev.capabilities(absinfo=True)
    caps.pop(E.EV_SYN, None)
    screen = UInput(caps, name="touchd touchscreen", vendor=dev.info.vendor, product=dev.info.product,
                    version=dev.info.version, bustype=dev.info.bustype, input_props=dev.input_props())
    pad = Pad()
    pointer = Pointer()
    ax, ay = dev.absinfo(E.ABS_MT_POSITION_X), dev.absinfo(E.ABS_MT_POSITION_Y)
    tr = Transform()
    tr.poll()
    tr.start()
    squeek = Squeekboard()
    squeek.start()
    engine = T.Engine(Out(screen, pad, pointer, tr, squeek), size=(ax.max, ay.max),
                      res=(ax.resolution or 12, ay.resolution or 11), transform=lambda: tr.value)

    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    time.sleep(0.3)   # let niri pick up the virtual devices before input moves to them
    dev.grab()
    print(f"touchd: {dev.name} grabbed", flush=True)

    frame = []
    try:
        while True:
            dl = engine.deadline()
            timeout = None if dl is None else max(0.0, dl - time.monotonic())
            ready, _, _ = select.select([dev.fd], [], [], timeout)
            now = time.monotonic()
            if not ready:
                engine.tick(now)
                continue
            for ev in dev.read():
                if ev.type == E.EV_SYN and ev.code == E.SYN_DROPPED:
                    frame = []
                    continue
                frame.append((ev.type, ev.code, ev.value))
                if ev.type == E.EV_SYN and ev.code == E.SYN_REPORT:
                    engine.frame(now, frame)
                    frame = []
    finally:
        try:
            dev.ungrab()
        except OSError:
            pass


if __name__ == "__main__":
    main()
