"""Gesture logic of touchd, without any hardware access (tested by tests/test_touchlogic.py).

The real touchscreen is grabbed by touchd; every frame (events up to SYN_REPORT) goes
through Engine.frame():
  * 1-2 fingers  -> forwarded to the virtual touchscreen (apps: scroll, zoom, tap...).
                   New touches are held back HOLD seconds, so the first fingers of a
                   3-finger gesture never reach the app as a tap.
  * 1 still finger -> held back until it moves TAP_MM or lifts (then forwarded as is);
                   still there after LONG seconds -> right click where it landed, and
                   the app never sees that touch (like Windows' press and hold).
  * a finger landing on the on-screen keyboard (out.on_keyboard()) -> forwarded at
                   once: no hold, no long press, no edge action (fast typing).
  * 3-4 fingers  -> never reach apps; once they have moved START_MM they drive a
                   virtual touchpad, so niri runs its own touchpad gestures (the view
                   follows the fingers). A lift or extra finger ends the gesture.
  * 3 fingers down and lifted within TAP3 without moving START_MM -> out.tap3(fx, fy)
                   at their centre (touchd opens the window menu there).
  * 1-finger swipe from a screen edge -> action "bottom" / "right" / "top" / "left",
                   with where the finger lifted (still forwarded to the app, like lisgd did,
                   except from the left edge: held back while it heads right, so an app's
                   drag area there (Zen's sidebar) never moves the window under "back").
Positions handed to out.touchpad() are in mm, in screen (rotated) orientation.
"""

import os

EV_SYN, EV_KEY, EV_ABS = 0, 1, 3
SYN_REPORT = 0
BTN_TOUCH = 330
ABS_MT_SLOT, ABS_MT_POSITION_X, ABS_MT_POSITION_Y, ABS_MT_TRACKING_ID = 47, 53, 54, 57

HOLD = 0.05           # s a new touch is held back, waiting for more fingers
LONG = 0.5            # s a still finger must stay down to right click
TAP_MM = 3.0          # travel that makes a held finger a drag / scroll instead
START_MM = 6.0        # travel before a 3/4-finger gesture starts (also: no tap -> no middle click)
TAP3 = 0.35           # s from 3 fingers down to the last lift, for a 3-finger tap
EDGE_MM = 8.0         # width of the edge zones
EDGE_SWIPE_MM = 15.0  # minimum travel of an edge swipe
PAD_MM = (200.0, 140.0)  # virtual touchpad size; fingers start around its centre
# Horizontal 3-finger swipes are scaled by follow_scale() so the view moves with the
# finger. Measured on the Z13 (2026-12-18), with this virtual touchpad: 6 mm of pad
# travel moved niri's view 90 logical px of a 1707 px wide screen, whatever the speed
# -> ~114 mm of pad per screen width (niri's own 1200-unit constant predicted ~30 mm).
PAD_MM_PER_VIEW_WIDTH = 1707 / 15


def follow_scale(view_width_mm):
    return PAD_MM_PER_VIEW_WIDTH / view_width_mm

IDLE, HOLDING, PASS, GESTURE, DRAIN, EDGE = range(6)


def pid_is(pid, name):
    """True if process `pid` is alive and called `name`."""
    try:
        with open(f"/proc/{pid}/comm") as f:
            return f.read().strip() == name
    except OSError:
        return False


def _read_int(path):
    try:
        with open(path) as f:
            return int(f.read().strip())
    except (OSError, ValueError):
        return None


def kyo_osk_band(runtime, screen_h, alive=lambda pid: pid_is(pid, "kyo-osk")):
    """(top, bottom) of kyo-osk's keys, as fractions of the internal screen's height,
    or None when no keyboard is on screen.
    kyo-osk writes kyo-osk-height (logical px, 0 when hidden) and kyo-osk.pid; the
    height only counts if that pid is alive (a crashed keyboard leaves its file).
    It sits on top of the taskbar's reserved band, which the taskbar writes to
    bar-bottom (logical px; missing = no bar)."""
    height = _read_int(os.path.join(runtime, "kyo-osk-height"))
    pid = _read_int(os.path.join(runtime, "kyo-osk.pid"))
    if not height or height <= 0 or not screen_h or pid is None or not alive(pid):
        return None
    bar = max(0, _read_int(os.path.join(runtime, "bar-bottom")) or 0)
    bottom = 1 - bar / screen_h
    return (max(0.0, bottom - height / screen_h), bottom)


def to_view(dx, dy, transform):
    """Panel vector -> vector as seen on the rotated screen (niri transform names)."""
    if transform == "_90":
        return (-dy, dx)
    if transform == "_180":
        return (-dx, -dy)
    if transform == "_270":
        return (dy, -dx)
    return (dx, dy)


class Engine:
    def __init__(self, out, size, res, transform=lambda: "Normal"):
        """out: touchscreen(events), touchpad(fingers mm | []), action(edge, fx, fy) (fx, fy:
        where the finger lifted),
        on_keyboard(fx, fy) -> bool, right_click(fx, fy) (fx, fy: 0..1 of the rotated screen),
        tap() (a one-finger tap outside the keyboard just reached the apps),
        tap3(fx, fy) (a 3-finger tap, at the fingers' centre)
        size: raw (max_x, max_y); res: raw units per mm (x, y); transform(): niri transform."""
        self.out, self.res, self.transform = out, res, transform
        self.panel = (size[0] / res[0], size[1] / res[1])  # mm
        self.slot = 0
        self.ids = {}   # slot -> tracking id
        self.pos = {}   # slot -> [x, y] raw, last known (also for lifted slots)
        self.state = IDLE
        self.buf, self.buf_slot, self.until = [], 0, None
        self.t0, self.long_ok = 0.0, False
        self.sess_max, self.sess_start, self.last1 = 0, None, None
        self.kbd = False   # this session started on the on-screen keyboard
        self.g = None
        self.tap3 = None   # (fx, fy, start time) of a 3-finger tap waiting for the last lift

    # ---------- geometry ----------
    def _mm(self, p):
        return (p[0] / self.res[0], p[1] / self.res[1])

    def _view_point(self, p):
        """Raw point -> (x, y) mm on the rotated screen, and the screen size."""
        x, y = self._mm(p)
        w, h = self.panel
        t = self.transform()
        if t == "_90":
            return (h - y, x), (h, w)
        if t == "_180":
            return (w - x, h - y), (w, h)
        if t == "_270":
            return (y, w - x), (h, w)
        return (x, y), (w, h)

    def _frac(self, p):
        """Raw point -> (fx, fy), 0..1 across the rotated screen."""
        (x, y), (w, h) = self._view_point(p)
        return (min(1.0, max(0.0, x / w)), min(1.0, max(0.0, y / h)))

    def _moved(self, p):
        x0, y0 = self._mm(self.sess_start)
        x1, y1 = self._mm(p)
        return ((x1 - x0) ** 2 + (y1 - y0) ** 2) ** 0.5 >= TAP_MM

    def _centroid(self, slots):
        xs = [self.pos[s][0] for s in slots]
        ys = [self.pos[s][1] for s in slots]
        return (sum(xs) / len(xs), sum(ys) / len(ys))

    # ---------- public ----------
    def deadline(self):
        return self.until if self.state == HOLDING else None

    def tick(self, t):
        if self.state == HOLDING and t >= self.until:
            if self.long_ok and self.sess_max == 1 and len(self.ids) == 1:
                self._long_press()
            else:
                self._flush()
                self.state = PASS

    def frame(self, t, events):
        self.tick(t)
        before_slot, before = self.slot, set(self.ids)
        self._apply(events)
        n = len(self.ids)
        if n:
            self.sess_max = max(self.sess_max, n)
        if n == 1:
            self.last1 = self.pos[next(iter(self.ids))][:]

        if self.state == IDLE:
            if n == 0:
                self._forward(events, before_slot)
            elif n >= 3:
                self._start_gesture(t)
            elif n == 1 and self.out.on_keyboard(*self._frac(self.last1)):
                self.sess_max, self.sess_start, self.kbd = 1, self.last1[:], True
                self._forward(events, before_slot)
                self.state = PASS
            else:
                self.sess_max, self.sess_start = n, self.last1[:] if n == 1 else None
                self.long_ok = n == 1
                self.t0 = t
                self.state, self.buf, self.buf_slot = HOLDING, [events], before_slot
                self.until = t + (LONG if self.long_ok else HOLD)
        elif self.state == HOLDING:
            if n >= 3:
                self.buf = []
                self._start_gesture(t)
            else:
                self.buf.append(events)
                if n == 0:
                    self._flush()
                    if self.sess_max == 1:         # still and short: a tap
                        self.out.tap()
                    self._session_end()
                elif self.sess_max >= 2:           # pinch / 2-finger scroll: usual short hold
                    self.until = min(self.until, self.t0 + HOLD)
                    self.tick(t)
                elif self._moved(self.last1):      # a drag or a scroll, not a long press
                    if self._heading_right_from_left_edge():
                        self.state, self.until = EDGE, None
                    else:
                        self._flush()
                        self.state = PASS
        elif self.state == EDGE:
            if n >= 3:
                self.buf = []
                self._start_gesture(t)
            else:
                self.buf.append(events)
                if n == 0:
                    if self._edge(self.sess_start, self.last1) == "left":
                        self.buf = []              # the app never saw this touch
                        self.out.action("left", *self._frac(self.last1))
                        self.state = IDLE
                        self.sess_max, self.sess_start, self.last1 = 0, None, None
                    else:                          # too short after all: the app gets it now
                        self._flush()
                        self._session_end()
                elif n >= 2 or not self._heading_right_from_left_edge():
                    self._flush()
                    self.state = PASS
        elif self.state == PASS:
            if n >= 3 and not self.kbd:        # typing fast on the keyboard is not a gesture
                self._release(before)
                self._start_gesture(t)
            else:
                self._forward(events, before_slot)
                if n == 0:
                    self._session_end()
        elif self.state == GESTURE:
            self._gesture(t, n)
        elif self.state == DRAIN:
            if set(self.ids) - before or self._tap3_moved():   # not a tap after all
                self.tap3 = None
            if n == 0:
                self.state = IDLE
                self._tap3_end(t)

    # ---------- internals ----------
    def _apply(self, events):
        for (typ, code, val) in events:
            if typ != EV_ABS:
                continue
            if code == ABS_MT_SLOT:
                self.slot = val
            elif code == ABS_MT_TRACKING_ID:
                if val < 0:
                    self.ids.pop(self.slot, None)
                else:
                    self.ids[self.slot] = val
            elif code in (ABS_MT_POSITION_X, ABS_MT_POSITION_Y):
                # Kept after the lift: the kernel does not resend an unchanged value,
                # so the next touch in this slot may only report X or Y.
                self.pos.setdefault(self.slot, [0, 0])[code - ABS_MT_POSITION_X] = val

    def _forward(self, events, slot):
        self.out.touchscreen([(EV_ABS, ABS_MT_SLOT, slot)] + list(events))

    def _flush(self):
        if self.buf:
            self._forward([e for f in self.buf for e in f], self.buf_slot)
        self.buf, self.until = [], None

    def _release(self, slots):
        """Lift the touches the apps have already seen."""
        ev = []
        for s in sorted(slots):
            ev += [(EV_ABS, ABS_MT_SLOT, s), (EV_ABS, ABS_MT_TRACKING_ID, -1)]
        ev += [(EV_KEY, BTN_TOUCH, 0), (EV_SYN, SYN_REPORT, 0)]
        self.out.touchscreen(ev)

    def _long_press(self):
        """The held finger never reaches the app: right click instead, then wait for the lift."""
        self.out.right_click(*self._frac(self.sess_start))
        self.buf, self.until = [], None
        self.sess_max, self.sess_start, self.last1 = 0, None, None
        self.state = DRAIN

    def _session_end(self):
        self.state = IDLE
        kbd, self.kbd = self.kbd, False
        if not kbd and self.sess_max == 1 and self.sess_start and self.last1:
            edge = self._edge(self.sess_start, self.last1)
            if edge:
                self.out.action(edge, *self._frac(self.last1))
        self.sess_max, self.sess_start, self.last1 = 0, None, None

    def _heading_right_from_left_edge(self):
        """One finger that landed in the left edge zone and has moved mostly rightwards."""
        (x0, y0), _ = self._view_point(self.sess_start)
        (x1, y1), _ = self._view_point(self.last1)
        dx, dy = x1 - x0, y1 - y0
        return x0 <= EDGE_MM and dx > 0 and abs(dy) < dx

    def _edge(self, start, end):
        (x0, y0), (vw, vh) = self._view_point(start)
        (x1, y1), _ = self._view_point(end)
        dx, dy = x1 - x0, y1 - y0
        if y0 >= vh - EDGE_MM and -dy >= EDGE_SWIPE_MM and abs(dx) < -dy:
            return "bottom"
        if x0 >= vw - EDGE_MM and -dx >= EDGE_SWIPE_MM and abs(dy) < -dx:
            return "right"
        if y0 <= EDGE_MM and dy >= EDGE_SWIPE_MM and abs(dx) < dy:
            return "top"
        if x0 <= EDGE_MM and dx >= EDGE_SWIPE_MM and abs(dy) < dx:
            return "left"
        return None

    def _start_gesture(self, t):
        self.state = GESTURE
        self.sess_max, self.sess_start, self.last1 = 0, None, None
        self.tap3 = None
        slots = sorted(self.ids)
        self.g = {"slots": slots, "c0": self._centroid(slots), "started": False, "t": t,
                  "p0": {s: self.pos[s][:] for s in slots}}

    def _tap3_moved(self):
        """A finger of the gesture has travelled START_MM since it began (lifted ones
        keep their last position): a swipe that lost a contact, not a tap."""
        if not self.tap3:
            return False
        p0 = self.g["p0"]
        for s in p0:
            if s in self.pos:
                dx, dy = self._mm((self.pos[s][0] - p0[s][0], self.pos[s][1] - p0[s][1]))
                if (dx * dx + dy * dy) ** 0.5 >= START_MM:
                    return True
        return False

    def _tap3_start(self):
        """The fingers of a gesture that never moved start lifting: a 3-finger tap if
        they were 3 and all are up within TAP3."""
        g = self.g
        if len(g["slots"]) == 3:
            fx, fy = self._frac(self._centroid(g["slots"]))
            self.tap3 = (fx, fy, g["t"])

    def _tap3_end(self, t):
        tap, self.tap3 = self.tap3, None
        if tap and t - tap[2] <= TAP3:
            self.out.tap3(tap[0], tap[1])

    def _fingers(self, slots, moved=True):
        """Touchpad finger positions (mm, screen orientation) around the pad centre:
        each finger keeps its real spacing, the swipe itself is scaled by g["scale"]."""
        g, t = self.g, self.transform()
        c = self._centroid(slots)
        mx, my = to_view(*self._mm((c[0] - g["c0"][0], c[1] - g["c0"][1])), t)
        k = g["scale"] if moved else 0.0
        cx, cy = PAD_MM[0] / 2 + k * mx, PAD_MM[1] / 2 + k * my
        res = []
        for s in slots:
            sx, sy = to_view(*self._mm((self.pos[s][0] - c[0], self.pos[s][1] - c[1])), t)
            res.append((cx + sx, cy + sy))
        return res

    def _gesture(self, t, n):
        g = self.g
        if n == 0:
            if g["started"]:
                self.out.touchpad([])
            else:
                self._tap3_start()
                self._tap3_end(t)
            self.state = IDLE
            return
        if not g["started"]:
            if n > len(g["slots"]):          # 4th finger landing a little late
                g["slots"] = sorted(self.ids)
                g["c0"] = self._centroid(g["slots"])
                g["p0"] = {s: self.pos[s][:] for s in g["slots"]}
                return
            if n < len(g["slots"]):          # a finger left before anything happened
                self._tap3_start()
                self.state = DRAIN
                return
            c = self._centroid(g["slots"])
            dx, dy = self._mm((c[0] - g["c0"][0], c[1] - g["c0"][1]))
            if (dx * dx + dy * dy) ** 0.5 < START_MM:
                return
            # direction decided here; a horizontal 3-finger swipe follows the finger
            vx, vy = to_view(dx, dy, self.transform())
            horizontal = abs(vx) > abs(vy)
            g["scale"] = follow_scale(self._view_point((0, 0))[1][0]) if horizontal and n == 3 else 1.0
            # fingers down where the swipe started, then where they are now
            self.out.touchpad(self._fingers(g["slots"], moved=False))
            self.out.touchpad(self._fingers(g["slots"]))
            g["started"] = True
            return
        if n != len(g["slots"]) or set(self.ids) != set(g["slots"]):
            self.out.touchpad([])
            self.state = DRAIN
            return
        self.out.touchpad(self._fingers(g["slots"]))
