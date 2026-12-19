#!/usr/bin/env python3
"""touchd — touch gestures for the Z13 under niri (session "niri (surface)").

Grabs the real touchscreen so that apps only see what touchlogic.Engine forwards:
  * a virtual touchscreen gets 1-2 finger input (scroll, zoom, tap...);
  * a virtual touchpad gets 3-4 finger swipes, which niri handles as its own
    touchpad gestures (columns, workspaces, overview — the view follows the fingers);
  * 1-finger swipes from a screen edge run ACTIONS.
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
TOOLS = {1: E.BTN_TOOL_FINGER, 2: E.BTN_TOOL_DOUBLETAP, 3: E.BTN_TOOL_TRIPLETAP, 4: E.BTN_TOOL_QUADTAP}


class Transform(threading.Thread):
    """niri transform of the internal screen, refreshed in the background."""

    def __init__(self):
        super().__init__(daemon=True)
        self.value = "Normal"

    def poll(self):
        try:
            out = subprocess.run(["niri", "msg", "--json", "outputs"], capture_output=True, timeout=2).stdout
            self.value = json.loads(out)[OUTPUT]["logical"]["transform"]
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


class Out:
    def __init__(self, screen, pad):
        self.screen, self.pad = screen, pad

    def touchscreen(self, events):
        for (t, c, v) in events:
            self.screen.write(t, c, v)

    def touchpad(self, fingers):
        self.pad.fingers(fingers)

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
    ax, ay = dev.absinfo(E.ABS_MT_POSITION_X), dev.absinfo(E.ABS_MT_POSITION_Y)
    tr = Transform()
    tr.poll()
    tr.start()
    engine = T.Engine(Out(screen, pad), size=(ax.max, ay.max),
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
