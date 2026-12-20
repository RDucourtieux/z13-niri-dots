"""The left edge swipe's "back": Zen gets Alt+Left, other apps the mouse back button.

Zen ignores the back button over its vertical tab sidebar (0 to ~290 px), where a
swipe from the left edge usually lifts. Run: python3 -m unittest discover -s tests
"""
import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "scripts", "touchd"))

try:
    import touchd
except ImportError:  # python-evdev missing
    touchd = None


@unittest.skipUnless(touchd, "needs python-evdev")
class BackCommand(unittest.TestCase):
    def test_zen_focused_gets_alt_left(self):
        self.assertEqual(touchd.back_command("zen"), ["wtype", "-M", "alt", "-k", "Left", "-m", "alt"])

    def test_other_apps_get_the_back_button(self):
        for app in ("steam", "org.gnome.Nautilus", "", None):
            self.assertIsNone(touchd.back_command(app), app)
