"""z13-fnkeys: the Fn keys of the Z13 keyboard that the kernel drops.

Run: python3 -m unittest discover -s z13/fnkeys
"""
import importlib.util
import os
import tempfile
import unittest

_path = os.path.join(os.path.dirname(__file__), "z13-fnkeys.py")
_spec = importlib.util.spec_from_file_location("fnkeys", _path)
F = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(F)


def rep(*b, size=64):
    return bytes(list(b) + [0] * (size - len(b)))


class Reports(unittest.TestCase):
    """Reports captured on the GZ302EA keyboard (hid debugfs, 2026-12-20)."""

    def test_fn_f12_is_report_3_byte_88(self):
        # descriptor says 1-bit "Wireless Radio Button": the kernel reads 0, never a press
        self.assertEqual(F.action_for(rep(0x03, 0x88, size=6)), "airplane")

    def test_fn_esc_and_fn_f10(self):
        self.assertEqual(F.action_for(rep(0x5A, 0x4E, size=6)), "fnlock")
        self.assertEqual(F.action_for(rep(0x5A, 0x6B, size=6)), "touchpad")

    def test_releases_and_other_keys_do_nothing(self):
        for r in (rep(0x5A, 0x00, size=6), rep(0x5A, 0x38, size=6), rep(0x5A, 0xC7, size=6),
                  rep(0x5D, 0x0A), rep(0x5A, 0xEC, 0x02), b"", b"\x03"):
            self.assertIsNone(F.action_for(r))


class FnLock(unittest.TestCase):
    def test_feature_report(self):
        # 1 = F1-F12 without Fn (the keyboard's default), 0 = media keys without Fn
        self.assertEqual(F.fnlock_report("fkeys"), rep(0x5A, 0xD0, 0x4E, 0x01))
        self.assertEqual(F.fnlock_report("media"), rep(0x5A, 0xD0, 0x4E, 0x00))

    def test_toggle(self):
        self.assertEqual(F.toggled("fkeys"), "media")
        self.assertEqual(F.toggled("media"), "fkeys")

    def test_saved_state_defaults_to_fkeys(self):
        with tempfile.TemporaryDirectory() as d:
            p = os.path.join(d, "fnlock")
            self.assertEqual(F.load_fnlock(p), "fkeys")
            F.save_fnlock(p, "media")
            self.assertEqual(F.load_fnlock(p), "media")
            with open(p, "w") as f:
                f.write("garbage")
            self.assertEqual(F.load_fnlock(p), "fkeys")


class Airplane(unittest.TestCase):
    def test_any_radio_on_blocks_all_else_unblocks(self):
        self.assertEqual(F.airplane_command(["0", "0"]), "block")
        self.assertEqual(F.airplane_command(["1", "0"]), "block")
        self.assertEqual(F.airplane_command(["1", "1"]), "unblock")
        self.assertEqual(F.airplane_command([]), "unblock")


class Sysfs(unittest.TestCase):
    def _fake_hidraw(self, root, name, devpath):
        os.makedirs(os.path.join(root, "devices", devpath))
        d = os.path.join(root, "class", name)
        os.makedirs(d)
        os.symlink(os.path.join(root, "devices", devpath), os.path.join(d, "device"))

    def test_finds_interface_0_of_the_keyboard(self):
        with tempfile.TemporaryDirectory() as root:
            self._fake_hidraw(root, "hidraw0", "3-4/3-4:1.0/0003:0B05:1A30.000D")
            self._fake_hidraw(root, "hidraw2", "3-4/3-4:1.2/0003:0B05:1A30.000F")
            self._fake_hidraw(root, "hidraw5", "3-5/3-5:1.0/0003:0B05:18C6.0006")
            self.assertEqual(F.find_hidraw(os.path.join(root, "class")), "/dev/hidraw0")

    def test_none_when_the_keyboard_is_detached(self):
        with tempfile.TemporaryDirectory() as root:
            self._fake_hidraw(root, "hidraw5", "3-5/3-5:1.0/0003:0B05:18C6.0006")
            self.assertIsNone(F.find_hidraw(os.path.join(root, "class")))

    def test_finds_the_keyboard_touchpad_input(self):
        with tempfile.TemporaryDirectory() as root:
            for n, name in (("input52", "ASUSTeK Computer Inc. GZ302EA-Keyboard"),
                            ("input54", "ASUSTeK Computer Inc. GZ302EA-Keyboard Touchpad"),
                            ("input60", "touchd touchpad")):
                os.makedirs(os.path.join(root, n))
                with open(os.path.join(root, n, "name"), "w") as f:
                    f.write(name + "\n")
            self.assertEqual(F.find_touchpad(root), os.path.join(root, "input54"))


if __name__ == "__main__":
    unittest.main()
