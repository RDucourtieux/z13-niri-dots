"""The Z13 chassis window light (0b05:18c6) follows the keyboard backlight.

Run: python3 -m unittest discover -s tests
"""
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "scripts"))

import lightbar as L


def pkt(*b):
    return bytes(list(b) + [0] * (64 - len(b)))


class Packets(unittest.TestCase):
    def test_every_packet_is_64_bytes_report_5d(self):
        for p in L.init_packets() + L.level_packets(2) + L.colour_packets((1, 2, 3)):
            self.assertEqual(len(p), 64)
            self.assertEqual(p[0], 0x5D)

    def test_init_includes_the_z13_dynamic_lighting_packet(self):
        self.assertIn(pkt(0x5D, 0xC0, 0x03, 0x01), L.init_packets())
        self.assertEqual(L.init_packets()[0], pkt(0x5D, 0xB9))

    def test_level_sets_brightness_0_to_3(self):
        self.assertEqual(L.level_packets(0), [pkt(0x5D, 0xBA, 0xC5, 0xC4, 0x00)])
        self.assertEqual(L.level_packets(3), [pkt(0x5D, 0xBA, 0xC5, 0xC4, 0x03)])
        self.assertEqual(L.level_packets(7), [pkt(0x5D, 0xBA, 0xC5, 0xC4, 0x03)])

    def test_colour_is_static_on_the_lightbar_zone_then_set_apply(self):
        self.assertEqual(L.colour_packets((255, 255, 255)), [
            pkt(0x5D, 0xB3, 0x01, 0x00, 0xFF, 0xFF, 0xFF, 0xEB, 0x00, 0x00),
            pkt(0x5D, 0xB5),
            pkt(0x5D, 0xB4),
        ])


class Changes(unittest.TestCase):
    def test_nothing_new_nothing_sent(self):
        self.assertEqual(L.changes((3, (255, 255, 255)), (3, (255, 255, 255))), (None, None))

    def test_level_change(self):
        self.assertEqual(L.changes((3, (9, 9, 9)), (1, (9, 9, 9))), (1, None))

    def test_colour_change(self):
        self.assertEqual(L.changes((3, (9, 9, 9)), (3, (1, 2, 3))), (None, (1, 2, 3)))

    def test_unknown_keyboard_values_keep_the_window_as_is(self):
        # keyboard detached: no brightness file, no keyboard Aura device
        self.assertEqual(L.changes((3, (9, 9, 9)), (None, None)), (None, None))

    def test_first_run_sends_what_is_known(self):
        self.assertEqual(L.changes((None, None), (2, (1, 2, 3))), (2, (1, 2, 3)))


class FindNode(unittest.TestCase):
    def make(self, root, name, hid_id, descriptor):
        d = os.path.join(root, name, "device")
        os.makedirs(d)
        with open(os.path.join(d, "uevent"), "w") as f:
            f.write("DRIVER=hid-generic\nHID_ID=%s\nHID_NAME=x\n" % hid_id)
        with open(os.path.join(d, "report_descriptor"), "wb") as f:
            f.write(descriptor)

    def test_picks_the_18c6_node_with_the_aura_report(self):
        with tempfile.TemporaryDirectory() as root:
            self.make(root, "hidraw4", "0003:00000B05:00001A30", b"\x85\x5d")
            self.make(root, "hidraw5", "0003:00000B05:000018C6", b"\x06\x31\xff\x85\x5a")
            self.make(root, "hidraw6", "0003:00000B05:000018C6", b"\x06\x31\xff\x85\x5d\x09")
            self.assertEqual(L.find_node(root), "/dev/hidraw6")

    def test_none_when_absent(self):
        with tempfile.TemporaryDirectory() as root:
            self.assertIsNone(L.find_node(root))


class ReadLevel(unittest.TestCase):
    def test_reads_clamps_and_survives_a_missing_file(self):
        with tempfile.TemporaryDirectory() as d:
            p = os.path.join(d, "brightness")
            with open(p, "w") as f:
                f.write("2\n")
            self.assertEqual(L.read_level(p), 2)
            with open(p, "w") as f:
                f.write("9\n")
            self.assertEqual(L.read_level(p), 3)
            self.assertIsNone(L.read_level(os.path.join(d, "missing")))


class Enabled(unittest.TestCase):
    """Panel setting lightbarFollow (quickshell lib/usersettings.json)."""
    def _with(self, text):
        d = tempfile.mkdtemp()
        p = os.path.join(d, "usersettings.json")
        if text is not None:
            with open(p, "w") as f:
                f.write(text)
        return L.enabled(p)

    def test_on_by_default_and_when_the_file_is_missing_or_broken(self):
        self.assertTrue(self._with(None))
        self.assertTrue(self._with("{broken"))
        self.assertTrue(self._with('{"other": 1}'))

    def test_follows_the_setting(self):
        self.assertFalse(self._with('{"lightbarFollow": false}'))
        self.assertTrue(self._with('{"lightbarFollow": true}'))


if __name__ == "__main__":
    unittest.main()
