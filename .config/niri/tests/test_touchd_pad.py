"""touchd's virtual touchpad must stay usable in tablet mode.

libinput suspends "internal" touchpads while the tablet-mode switch is on (keyboard
detached). With no udev integration property, it calls every touchpad internal unless
it is on Bluetooth (libinput 1.33, evdev_tag_touchpad / tp_pair_tablet_mode_switch).
Needs python-evdev and write access to /dev/uinput. Run: python3 -m unittest discover -s tests
"""
import os
import sys
import time
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "scripts", "touchd"))

try:
    import touchd
except ImportError:  # python-evdev missing
    touchd = None


def bus_of(name):
    """Bus id (hex string) of the input device called `name`, from /proc."""
    for block in open("/proc/bus/input/devices").read().split("\n\n"):
        if f'N: Name="{name}"' in block:
            return block.split("Bus=")[1][:4]
    return None


@unittest.skipUnless(touchd and os.access("/dev/uinput", os.W_OK), "needs python-evdev and /dev/uinput")
class VirtualTouchpad(unittest.TestCase):
    def test_touchpad_is_external_so_tablet_mode_keeps_it(self):
        pad = touchd.Pad(name="touchd touchpad (test)")
        try:
            time.sleep(0.2)
            self.assertEqual(bus_of("touchd touchpad (test)"), "0005")  # BUS_BLUETOOTH
        finally:
            pad.ui.close()


if __name__ == "__main__":
    unittest.main()
