"""Tests for scripts/touchd/touchlogic.py. Run: python3 -m unittest discover -s tests"""
import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "scripts", "touchd"))
import touchlogic as T  # noqa: E402

RES = (12, 11)            # Z13 touchscreen units/mm
SIZE = (3408, 2064)       # raw range


def mm(x, y):
    return (round(x * RES[0]), round(y * RES[1]))


def down(slot, tid, x, y):
    rx, ry = mm(x, y)
    return [(T.EV_ABS, T.ABS_MT_SLOT, slot), (T.EV_ABS, T.ABS_MT_TRACKING_ID, tid),
            (T.EV_ABS, T.ABS_MT_POSITION_X, rx), (T.EV_ABS, T.ABS_MT_POSITION_Y, ry)]


def move(slot, x, y):
    rx, ry = mm(x, y)
    return [(T.EV_ABS, T.ABS_MT_SLOT, slot), (T.EV_ABS, T.ABS_MT_POSITION_X, rx),
            (T.EV_ABS, T.ABS_MT_POSITION_Y, ry)]


def up(slot):
    return [(T.EV_ABS, T.ABS_MT_SLOT, slot), (T.EV_ABS, T.ABS_MT_TRACKING_ID, -1)]


def frame(*parts, touch=None):
    ev = [e for p in parts for e in p]
    if touch is not None:
        ev.append((T.EV_KEY, T.BTN_TOUCH, touch))
    return ev + [(T.EV_SYN, T.SYN_REPORT, 0)]


class Out:
    def __init__(self):
        self.ts, self.tp, self.actions = [], [], []
        self.taps = 0

    def touchscreen(self, events):
        self.ts.extend(events)

    def touchpad(self, fingers):
        self.tp.append(fingers)

    def action(self, name, fx, fy):
        self.actions.append(name)
        self.ends.append((round(fx, 3), round(fy, 3)))

    def on_keyboard(self, fx, fy):
        return self.keyboard_from is not None and fy >= self.keyboard_from

    def tap(self):
        self.taps += 1

    def right_click(self, fx, fy):
        self.clicks.append((round(fx, 3), round(fy, 3)))

    def tap3(self, fx, fy):
        self.menus.append((round(fx, 3), round(fy, 3)))

    clicks = None
    menus = None
    ends = None               # where the finger lifted, for each edge action
    keyboard_from = None      # fraction of the screen height where the keyboard starts


def engine(transform="Normal"):
    out = Out()
    out.clicks, out.menus, out.ends = [], [], []
    return T.Engine(out, size=SIZE, res=RES, transform=lambda: transform), out


def follow(view_width_mm):
    """Touchpad mm per screen mm so niri's view moves with the finger.
    Measured on the Z13 (2026-12-18): 6 mm of virtual touchpad moved the view
    90 logical px of a 1707 px wide screen -> 1707/15 mm of pad per screen width."""
    return (1707 / 15) / view_width_mm


def tracking_ids(events):
    return [v for (t, c, v) in events if t == T.EV_ABS and c == T.ABS_MT_TRACKING_ID]


class ThreeFingerTap(unittest.TestCase):
    """3 fingers down and up again, without moving: opens the window menu at their centre."""

    def three_down(self, e, t=0.0):
        e.frame(t, frame(down(0, 1, 100, 80), down(1, 2, 120, 80), down(2, 3, 140, 80), touch=1))

    def test_three_finger_tap_opens_menu(self):
        e, out = engine()
        self.three_down(e)
        e.frame(0.10, frame(up(0)))
        e.frame(0.12, frame(up(1)))
        e.frame(0.15, frame(up(2), touch=0))
        self.assertEqual(out.menus, [(round(120 / 284, 3), round(80 / (2064 / 11), 3))])
        self.assertEqual(out.tp, [])
        self.assertEqual(out.ts, [])

    def test_three_finger_tap_too_slow(self):
        e, out = engine()
        self.three_down(e)
        e.frame(0.30, frame(up(0)))
        e.frame(0.50, frame(up(1), up(2), touch=0))
        self.assertEqual(out.menus, [])

    def test_three_finger_swipe_is_not_a_tap(self):
        e, out = engine()
        self.three_down(e)
        e.frame(0.05, frame(move(0, 100, 100), move(1, 120, 100), move(2, 140, 100)))
        e.frame(0.10, frame(up(0), up(1), up(2), touch=0))
        self.assertEqual(out.menus, [])
        self.assertTrue(out.tp)

    def test_four_finger_tap_ignored(self):
        e, out = engine()
        e.frame(0.0, frame(down(0, 1, 100, 80), down(1, 2, 120, 80), down(2, 3, 140, 80),
                           down(3, 4, 160, 80), touch=1))
        e.frame(0.10, frame(up(0), up(1), up(2), up(3), touch=0))
        self.assertEqual(out.menus, [])

    def test_swipe_losing_a_finger_early_is_not_a_tap(self):
        # touchscreens drop a contact during fast swipes: the other two still travel
        e, out = engine()
        self.three_down(e)
        e.frame(0.03, frame(up(0)))
        e.frame(0.10, frame(move(1, 150, 80), move(2, 170, 80)))
        e.frame(0.20, frame(move(1, 180, 80), move(2, 200, 80)))
        e.frame(0.25, frame(up(1), up(2), touch=0))
        self.assertEqual(out.menus, [])

    def test_swipe_moving_in_its_last_frame_is_not_a_tap(self):
        e, out = engine()
        self.three_down(e)
        e.frame(0.03, frame(up(0)))
        e.frame(0.15, frame(move(1, 160, 80), move(2, 180, 80), up(1), up(2), touch=0))
        self.assertEqual(out.menus, [])

    def test_menu_needs_every_finger_up(self):
        e, out = engine()
        self.three_down(e)
        e.frame(0.10, frame(up(0)))
        self.assertEqual(out.menus, [])


class Taps(unittest.TestCase):
    """One-finger taps outside the keyboard are reported: kyo-osk opens only for
    a text field that a tap focused, not for one an app focused by itself."""

    def test_tap_is_reported_at_the_lift(self):
        e, out = engine()
        e.frame(0.00, frame(down(0, 5, 100, 100), touch=1))
        self.assertEqual(out.taps, 0)
        e.frame(0.08, frame(up(0), touch=0))
        self.assertEqual(out.taps, 1)

    def test_drag_is_not_a_tap(self):
        e, out = engine()
        e.frame(0.00, frame(down(0, 5, 100, 100), touch=1))
        e.frame(0.05, frame(move(0, 120, 100)))
        e.frame(0.10, frame(up(0), touch=0))
        self.assertEqual(out.taps, 0)

    def test_long_press_is_not_a_tap(self):
        e, out = engine()
        e.frame(0.00, frame(down(0, 5, 100, 100), touch=1))
        e.tick(T.LONG + 0.01)
        e.frame(T.LONG + 0.1, frame(up(0), touch=0))
        self.assertEqual(out.taps, 0)

    def test_two_finger_tap_is_not_a_tap(self):
        e, out = engine()
        e.frame(0.00, frame(down(0, 5, 100, 100), down(1, 6, 130, 100), touch=1))
        e.frame(0.05, frame(up(0), up(1), touch=0))
        self.assertEqual(out.taps, 0)

    def test_tap_on_the_keyboard_is_not_reported(self):
        e, out = engine()
        out.keyboard_from = 0.6
        e.frame(0.00, frame(down(0, 5, 100, 160), touch=1))
        e.frame(0.05, frame(up(0), touch=0))
        self.assertEqual(out.taps, 0)


class Forwarding(unittest.TestCase):
    def test_tap_is_forwarded_after_lift(self):
        e, out = engine()
        e.frame(0.00, frame(down(0, 5, 100, 100), touch=1))
        self.assertEqual(out.ts, [])                       # held back for now
        e.frame(0.03, frame(up(0), touch=0))
        self.assertEqual(tracking_ids(out.ts), [5, -1])
        self.assertEqual(out.tp, [])

    def test_one_finger_is_forwarded_once_it_moves(self):
        e, out = engine()
        e.frame(0.00, frame(down(0, 5, 100, 100), touch=1))
        e.tick(0.20)
        self.assertEqual(out.ts, [])                       # still finger: maybe a long press
        e.frame(0.21, frame(move(0, 101, 100)))
        self.assertEqual(out.ts, [])                       # jitter is not a move
        e.frame(0.22, frame(move(0, 110, 100)))
        self.assertEqual(tracking_ids(out.ts), [5])
        self.assertIn((T.EV_ABS, T.ABS_MT_POSITION_X, 110 * 12), out.ts)
        self.assertIsNone(e.deadline())

    def test_slow_tap_is_forwarded_after_lift(self):
        e, out = engine()
        e.frame(0.00, frame(down(0, 5, 100, 100), touch=1))
        e.tick(0.30)
        e.frame(0.30, frame(up(0), touch=0))
        self.assertEqual(tracking_ids(out.ts), [5, -1])
        self.assertEqual(out.clicks, [])

    def test_two_fingers_are_flushed_after_hold_time(self):
        e, out = engine()
        e.frame(0.00, frame(down(0, 1, 100, 80), touch=1))
        e.frame(0.02, frame(down(1, 2, 120, 80)))
        self.assertAlmostEqual(e.deadline(), T.HOLD)
        e.tick(0.06)
        self.assertEqual(tracking_ids(out.ts), [1, 2])

    def test_two_finger_scroll_reaches_apps(self):
        e, out = engine()
        e.frame(0.00, frame(down(0, 1, 100, 80), down(1, 2, 120, 80), touch=1))
        e.tick(0.06)
        e.frame(0.07, frame(move(0, 100, 90), move(1, 120, 90)))
        self.assertEqual(tracking_ids(out.ts), [1, 2])
        self.assertEqual(out.tp, [])


class LongPress(unittest.TestCase):
    def test_long_press_is_a_right_click_where_the_finger_is(self):
        e, out = engine()
        e.frame(0.00, frame(down(0, 5, 142, 43), touch=1))
        self.assertAlmostEqual(e.deadline(), T.LONG)
        e.frame(0.30, frame(move(0, 142.5, 43)))           # a little drift is fine
        e.tick(T.LONG)
        self.assertEqual(out.clicks, [(0.5, 0.229)])       # where it landed, in screen fractions
        self.assertEqual(out.ts, [])                       # the app never saw the touch
        e.frame(0.70, frame(move(0, 150, 60)))
        e.frame(0.80, frame(up(0), touch=0))
        self.assertEqual((out.ts, len(out.clicks)), ([], 1))
        e.frame(1.00, frame(down(0, 6, 50, 50), touch=1))
        e.frame(1.02, frame(up(0), touch=0))
        self.assertEqual(tracking_ids(out.ts), [6, -1])    # back to normal afterwards

    def test_long_press_where_the_kernel_skips_an_unchanged_coordinate(self):
        # The kernel keeps each slot's last position and does not resend a value that
        # did not change: a finger landing at the same height as the previous one in
        # that slot only gets a new X.
        e, out = engine()
        e.frame(0.00, frame(down(0, 5, 100, 100), touch=1))
        e.frame(0.03, frame(up(0), touch=0))
        rx, _ = mm(142, 100)
        e.frame(1.00, [(T.EV_ABS, T.ABS_MT_SLOT, 0), (T.EV_ABS, T.ABS_MT_TRACKING_ID, 6),
                       (T.EV_ABS, T.ABS_MT_POSITION_X, rx), (T.EV_KEY, T.BTN_TOUCH, 1),
                       (T.EV_SYN, T.SYN_REPORT, 0)])
        e.tick(1.00 + T.LONG)
        self.assertEqual(out.clicks, [(0.5, 0.533)])

    def test_long_press_follows_screen_rotation(self):
        e, out = engine("_90")
        e.frame(0.00, frame(down(0, 5, 0, 0), touch=1))   # panel top-left = screen top-right
        e.tick(T.LONG)
        self.assertEqual(out.clicks, [(1.0, 0.0)])

    def test_touch_on_keyboard_is_forwarded_at_once(self):
        e, out = engine()
        out.keyboard_from = 0.66
        e.frame(0.00, frame(down(0, 5, 100, 0.9 * 188), touch=1))
        self.assertEqual(tracking_ids(out.ts), [5])
        self.assertIsNone(e.deadline())

    def test_no_long_press_on_keyboard(self):
        e, out = engine()
        out.keyboard_from = 0.66
        e.frame(0.00, frame(down(0, 5, 100, 0.9 * 188), touch=1))
        e.tick(1.0)
        self.assertEqual(out.clicks, [])
        e.frame(1.1, frame(up(0), touch=0))
        self.assertEqual(tracking_ids(out.ts), [5, -1])

    def test_fast_overlapping_taps_on_keyboard_all_pass(self):
        e, out = engine()
        out.keyboard_from = 0.66
        e.frame(0.00, frame(down(0, 5, 100, 170), touch=1))
        e.frame(0.02, frame(down(1, 6, 140, 170)))
        e.frame(0.04, frame(up(0)))
        e.frame(0.06, frame(up(1), touch=0))
        self.assertEqual(tracking_ids(out.ts), [5, 6, -1, -1])
        self.assertEqual(out.tp, [])

    def test_three_fingers_typing_on_keyboard_stay_touches(self):
        e, out = engine()
        out.keyboard_from = 0.66
        e.frame(0.00, frame(down(0, 5, 100, 170), touch=1))
        e.frame(0.02, frame(down(1, 6, 140, 170)))
        e.frame(0.03, frame(down(2, 7, 180, 170)))
        e.frame(0.05, frame(move(2, 200, 170)))
        e.frame(0.06, frame(up(0), up(1), up(2), touch=0))
        self.assertEqual(tracking_ids(out.ts), [5, 6, 7, -1, -1, -1])
        self.assertEqual(out.tp, [])

    def test_long_press_still_works_above_keyboard(self):
        e, out = engine()
        out.keyboard_from = 0.66
        e.frame(0.00, frame(down(0, 5, 100, 50), touch=1))
        e.tick(1.0)
        self.assertEqual(len(out.clicks), 1)

    def test_second_finger_cancels_the_long_press(self):
        e, out = engine()
        e.frame(0.00, frame(down(0, 1, 100, 80), touch=1))
        e.frame(0.20, frame(down(1, 2, 120, 80)))
        e.tick(0.21)
        self.assertEqual(tracking_ids(out.ts), [1, 2])     # pinch / two-finger scroll
        e.tick(1.0)
        self.assertEqual(out.clicks, [])


class Gestures(unittest.TestCase):
    def three_down(self, e):
        e.frame(0.00, frame(down(0, 1, 100, 80), touch=1))
        e.frame(0.01, frame(down(1, 2, 120, 80)))
        e.frame(0.02, frame(down(2, 3, 140, 80)))

    def test_three_fingers_never_reach_apps(self):
        e, out = engine()
        self.three_down(e)
        e.frame(0.05, frame(move(0, 80, 80), move(1, 100, 80), move(2, 120, 80)))
        e.frame(0.08, frame(up(0), up(1), up(2), touch=0))
        self.assertEqual(out.ts, [])
        self.assertEqual(len(out.tp[0]), 3)                # fingers down where they started
        dx = out.tp[1][0][0] - out.tp[0][0][0]
        self.assertAlmostEqual(dx, -20 * follow(284), delta=0.05)  # moved left, at finger speed
        self.assertEqual(out.tp[-1], [])                   # and lifted

    def test_horizontal_swipe_keeps_finger_spacing(self):
        e, out = engine()
        self.three_down(e)
        e.frame(0.05, frame(move(0, 60, 82), move(1, 80, 82), move(2, 100, 82)))
        xs = [x for (x, _) in out.tp[1]]
        self.assertAlmostEqual(xs[1] - xs[0], 20, delta=0.2)   # fingers stay 2 cm apart
        dy = out.tp[1][0][1] - out.tp[0][0][1]
        self.assertAlmostEqual(dy, 2 * follow(284), delta=0.05)  # drift scaled like the swipe

    def test_vertical_swipe_is_not_slowed(self):
        e, out = engine()
        self.three_down(e)
        e.frame(0.05, frame(move(0, 100, 100), move(1, 120, 100), move(2, 140, 100)))
        dy = out.tp[1][0][1] - out.tp[0][0][1]
        self.assertAlmostEqual(dy, 20, delta=0.2)

    def test_four_finger_swipe_is_not_slowed(self):
        e, out = engine()
        self.three_down(e)
        e.frame(0.03, frame(down(3, 4, 160, 80)))
        e.frame(0.06, frame(move(0, 80, 80), move(1, 100, 80), move(2, 120, 80), move(3, 140, 80)))
        dx = out.tp[1][0][0] - out.tp[0][0][0]
        self.assertAlmostEqual(dx, -20, delta=0.2)

    def test_three_finger_tap_sends_nothing(self):
        e, out = engine()
        self.three_down(e)
        e.frame(0.05, frame(up(0), up(1), up(2), touch=0))
        self.assertEqual((out.ts, out.tp), ([], []))       # no middle click from a tap

    def test_third_finger_releases_touches_already_forwarded(self):
        e, out = engine()
        e.frame(0.00, frame(down(0, 1, 100, 80), down(1, 2, 120, 80), touch=1))
        e.tick(0.06)
        out.ts.clear()
        e.frame(0.10, frame(down(2, 3, 140, 80)))
        self.assertEqual(sorted(tracking_ids(out.ts)), [-1, -1])
        self.assertIn((T.EV_KEY, T.BTN_TOUCH, 0), out.ts)
        n = len(out.ts)
        e.frame(0.12, frame(move(0, 90, 80), move(1, 110, 80), move(2, 130, 80)))
        self.assertEqual(len(out.ts), n)                   # nothing more forwarded

    def test_lifting_a_finger_ends_the_gesture(self):
        e, out = engine()
        self.three_down(e)
        e.frame(0.05, frame(move(0, 80, 80), move(1, 100, 80), move(2, 120, 80)))
        e.frame(0.06, frame(up(2)))
        self.assertEqual(out.tp[-1], [])
        k = len(out.tp)
        e.frame(0.07, frame(move(0, 60, 80), move(1, 80, 80)))
        self.assertEqual((len(out.tp), out.ts), (k, []))   # rest swallowed
        e.frame(0.08, frame(up(0), up(1), touch=0))
        e.frame(0.50, frame(down(0, 9, 50, 50), touch=1))
        e.frame(0.52, frame(up(0), touch=0))
        self.assertEqual(tracking_ids(out.ts), [9, -1])    # back to normal afterwards

    def test_fourth_finger_before_start_makes_a_four_finger_swipe(self):
        e, out = engine()
        self.three_down(e)
        e.frame(0.03, frame(down(3, 4, 160, 80)))
        e.frame(0.06, frame(move(0, 100, 60), move(1, 120, 60), move(2, 140, 60), move(3, 160, 60)))
        self.assertEqual(len(out.tp[0]), 4)

    def test_touchpad_follows_screen_rotation(self):
        e, out = engine("_90")
        self.three_down(e)
        e.frame(0.05, frame(move(0, 100, 100), move(1, 120, 100), move(2, 140, 100)))  # raw +y
        dx = out.tp[1][0][0] - out.tp[0][0][0]
        dy = out.tp[1][0][1] - out.tp[0][0][1]
        self.assertAlmostEqual(dx, -20 * follow(2064 / 11), delta=0.05)  # leftward; screen is narrower
        self.assertAlmostEqual(dy, 0, delta=0.05)


class EdgeSwipes(unittest.TestCase):
    def swipe(self, e, x0, y0, x1, y1):
        e.frame(0.00, frame(down(0, 7, x0, y0), touch=1))
        e.frame(0.10, frame(move(0, x1, y1)))
        e.frame(0.15, frame(up(0), touch=0))

    def test_right_edge_swipe_left(self):
        e, out = engine()
        self.swipe(e, 283, 90, 250, 92)
        self.assertEqual(out.actions, ["right"])
        self.assertEqual(tracking_ids(out.ts), [7, -1])    # still reaches the app, as before

    def test_each_edge(self):
        for start, end, name in [((140, 187), (141, 150), "bottom"), ((140, 1), (141, 40), "top"),
                                 ((1, 90), (40, 91), "left")]:
            e, out = engine()
            self.swipe(e, *start, *end)
            self.assertEqual(out.actions, [name], name)

    def test_edge_action_says_where_the_finger_lifted(self):
        # the left edge clicks "back" there, in the window under the finger
        e, out = engine()
        self.swipe(e, 1, 90, 40, 91)
        self.assertEqual(out.actions, ["left"])
        self.assertEqual(out.ends, [(round(40 * RES[0] / SIZE[0], 3), round(91 * RES[1] / SIZE[1], 3))])  # mm / panel mm

    def test_left_edge_swipe_never_reaches_the_app(self):
        # forwarded, it dragged Zen's sidebar (a window drag area) and moved the window
        e, out = engine()
        e.frame(0.00, frame(down(0, 7, 1, 90), touch=1))
        e.frame(0.05, frame(move(0, 10, 90)))
        e.frame(0.10, frame(move(0, 40, 91)))
        e.frame(0.15, frame(up(0), touch=0))
        self.assertEqual(out.actions, ["left"])
        self.assertEqual(out.ts, [])
        self.assertEqual(out.taps, 0)

    def test_left_edge_tap_still_reaches_the_app(self):
        e, out = engine()
        e.frame(0.00, frame(down(0, 7, 1, 90), touch=1))
        e.frame(0.08, frame(up(0), touch=0))
        self.assertEqual(tracking_ids(out.ts), [7, -1])
        self.assertEqual(out.actions, [])

    def test_vertical_scroll_at_the_left_edge_reaches_the_app(self):
        e, out = engine()
        e.frame(0.00, frame(down(0, 7, 2, 90), touch=1))
        e.frame(0.05, frame(move(0, 3, 110)))
        self.assertEqual(tracking_ids(out.ts), [7])        # forwarded while the finger is down
        e.frame(0.10, frame(move(0, 3, 140)))
        e.frame(0.15, frame(up(0), touch=0))
        self.assertEqual(tracking_ids(out.ts), [7, -1])
        self.assertEqual(out.actions, [])

    def test_left_edge_drag_too_short_reaches_the_app_at_the_lift(self):
        e, out = engine()
        e.frame(0.00, frame(down(0, 7, 1, 90), touch=1))
        e.frame(0.05, frame(move(0, 10, 90)))
        e.frame(0.10, frame(up(0), touch=0))
        self.assertEqual(tracking_ids(out.ts), [7, -1])
        self.assertEqual(out.actions, [])

    def test_no_edge_action_from_keyboard(self):
        e, out = engine()
        out.keyboard_from = 0.66
        self.swipe(e, 283, 170, 250, 171)                  # right edge, inside the keyboard
        self.assertEqual(out.actions, [])
        self.assertEqual(tracking_ids(out.ts), [7, -1])

    def test_bottom_edge_swipe_still_works_without_keyboard(self):
        e, out = engine()
        out.keyboard_from = None
        self.swipe(e, 140, 187, 141, 150)
        self.assertEqual(out.actions, ["bottom"])

    def test_short_or_inner_swipes_do_nothing(self):
        e, out = engine()
        self.swipe(e, 283, 90, 278, 90)                    # too short
        self.swipe(e, 200, 90, 150, 90)                    # not from an edge
        self.assertEqual(out.actions, [])

    def test_edges_follow_rotation(self):
        e, out = engine("_90")
        self.swipe(e, 140, 1, 141, 40)                     # raw top edge, moving raw +y
        self.assertEqual(out.actions, ["right"])           # = right edge, moving left on screen


class Rotation(unittest.TestCase):
    def test_to_view(self):
        self.assertEqual(T.to_view(1, 2, "Normal"), (1, 2))
        self.assertEqual(T.to_view(0, -1, "_90"), (1, 0))
        self.assertEqual(T.to_view(1, 2, "_180"), (-1, -2))
        self.assertEqual(T.to_view(0, 1, "_270"), (1, 0))


if __name__ == "__main__":
    unittest.main()


class KeyboardBand(unittest.TestCase):
    """Where kyo-osk's keys are, from the files it and the taskbar write."""

    def setUp(self):
        import tempfile
        self.dir = tempfile.mkdtemp()
        self.alive = lambda pid: pid == 4242

    def write(self, name, text):
        with open(os.path.join(self.dir, name), "w") as f:
            f.write(text)

    def band(self, h=1066):
        return T.kyo_osk_band(self.dir, h, alive=self.alive)

    def test_keys_sit_above_the_taskbar(self):
        self.write("kyo-osk-height", "356"); self.write("kyo-osk.pid", "4242"); self.write("bar-bottom", "39")
        top, bottom = self.band()
        self.assertAlmostEqual(top, (1066 - 39 - 356) / 1066)
        self.assertAlmostEqual(bottom, (1066 - 39) / 1066)

    def test_no_taskbar_file_means_no_taskbar(self):
        self.write("kyo-osk-height", "356"); self.write("kyo-osk.pid", "4242")
        self.assertAlmostEqual(self.band()[1], 1.0)

    def test_hidden_missing_or_garbage_is_no_keyboard(self):
        self.write("kyo-osk.pid", "4242")
        self.assertIsNone(self.band())
        for text in ["0", "", "junk", "-5"]:
            self.write("kyo-osk-height", text)
            self.assertIsNone(self.band(), text)

    def test_stale_file_from_a_dead_keyboard_is_ignored(self):
        self.write("kyo-osk-height", "356")
        self.assertIsNone(self.band())                     # no pid file
        self.write("kyo-osk.pid", "999")                   # someone else / nobody
        self.assertIsNone(self.band())

    def test_pid_check_reads_the_process_name(self):
        with open(f"/proc/{os.getpid()}/comm") as f:
            me = f.read().strip()
        self.assertTrue(T.pid_is(os.getpid(), me))
        self.assertFalse(T.pid_is(os.getpid(), "kyo-osk"))
        self.assertFalse(T.pid_is(2 ** 22 + 7, "kyo-osk"))
