"""Fn+F9 (the Z13 sends Super+P) cycles the screens like Win+P.

Run: python3 -m unittest discover -s tests
"""
import importlib.util
import os
import unittest

_path = os.path.join(os.path.dirname(__file__), "..", "scripts", "display-mode.py")
_spec = importlib.util.spec_from_file_location("display_mode", _path)
D = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(D)


def out(on):
    """niri msg --json outputs entry: current_mode is null when the output is off."""
    return {"current_mode": 0 if on else None}


class CurrentMode(unittest.TestCase):
    def test_no_external_screen(self):
        self.assertIsNone(D.current_mode({"eDP-1": out(True)}))

    def test_everything_on_is_extend(self):
        self.assertEqual(D.current_mode({"eDP-1": out(True), "DP-1": out(True)}), "extend")

    def test_laptop_off_is_external_only(self):
        self.assertEqual(D.current_mode({"eDP-1": out(False), "DP-1": out(True)}), "external")

    def test_externals_off_is_laptop_only(self):
        self.assertEqual(D.current_mode({"eDP-1": out(True), "DP-1": out(False)}), "laptop")


class Cycle(unittest.TestCase):
    def test_order_like_win_p(self):
        self.assertEqual(D.next_mode("extend"), "external")
        self.assertEqual(D.next_mode("external"), "laptop")
        self.assertEqual(D.next_mode("laptop"), "extend")

    def test_commands_turn_screens_on_before_any_goes_off(self):
        outs = {"eDP-1": out(True), "DP-1": out(False), "HDMI-A-1": out(False)}
        self.assertEqual(D.commands("external", outs), [
            ("DP-1", "on"), ("HDMI-A-1", "on"), ("eDP-1", "off")])
        self.assertEqual(D.commands("laptop", outs), [
            ("eDP-1", "on"), ("DP-1", "off"), ("HDMI-A-1", "off")])
        self.assertEqual(D.commands("extend", outs), [
            ("eDP-1", "on"), ("DP-1", "on"), ("HDMI-A-1", "on")])


class Guard(unittest.TestCase):
    def test_laptop_comes_back_when_no_external_screen_is_lit(self):
        self.assertTrue(D.needs_rescue({"eDP-1": out(False)}))
        self.assertTrue(D.needs_rescue({"eDP-1": out(False), "DP-1": out(False)}))
        self.assertFalse(D.needs_rescue({"eDP-1": out(False), "DP-1": out(True)}))
        self.assertFalse(D.needs_rescue({"eDP-1": out(True)}))


if __name__ == "__main__":
    unittest.main()
