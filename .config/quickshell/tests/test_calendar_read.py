"""calendar_helper.py: reading calendars and events.

Run (in .config/quickshell): python3 -m unittest discover -s tests -p 'test_*.py'
"""
import os
import tempfile
import unittest

from calendar_fixtures import make, run, vevent


class Read(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.tmp = self._tmp.name

    def tearDown(self):
        self._tmp.cleanup()

    def events(self, env, day):
        code, out = run(env, "events", day)
        self.assertEqual(code, 0, out)
        return out

    def test_calendars_lists_dirs_with_conf(self):
        env = make(self.tmp)
        code, out = run(env, "calendars")
        self.assertEqual(code, 0, out)
        by = {c["id"]: c for c in out}
        self.assertEqual(set(by), {"perso", "feries"})
        self.assertTrue(by["perso"]["default"])
        self.assertFalse(by["perso"]["readOnly"])
        self.assertTrue(by["feries"]["readOnly"])
        self.assertEqual(by["perso"]["name"], "Perso")
        self.assertEqual(by["perso"]["color"], "#4285f4")

    def test_google_rgba_colours_become_rgb(self):
        env = make(self.tmp)
        with open(os.path.join(env["CALENDAR_ROOT"], "feries", "color"), "w") as f:
            f.write("#9A9CFFFF")      # vdirsyncer metasync: #RRGGBBAA
        with open(env["CALENDAR_CONF"]) as f:
            conf = __import__("json").load(f)
        del conf["calendars"]["feries"]["color"]
        with open(env["CALENDAR_CONF"], "w") as f:
            __import__("json").dump(conf, f)
        code, out = run(env, "calendars")
        self.assertEqual({c["id"]: c["color"] for c in out}["feries"], "#9a9cff")

    def test_events_of_a_day(self):
        env = make(self.tmp, {"perso": [
            vevent("t1", "20261221T090000", "20261221T103000", "Réunion", "LOCATION:Bureau"),
            vevent("d1", "20261221", "20261222", "Congé")]})
        out = self.events(env, "2026-12-21")
        self.assertEqual([e["uid"] for e in out], ["d1", "t1"])
        d, t = out
        self.assertTrue(d["allDay"])
        self.assertIsNone(d["start"])
        self.assertIsNone(d["end"])
        self.assertEqual((t["start"], t["end"]), ("09:00", "10:30"))
        self.assertEqual(t["title"], "Réunion")
        self.assertEqual(t["location"], "Bureau")
        self.assertEqual(t["calendar"], "perso")
        self.assertFalse(t["readOnly"])
        self.assertFalse(t["recurring"])

    def test_all_day_only_on_its_day(self):
        env = make(self.tmp, {"perso": [vevent("d1", "20261221", "20261222", "Congé")]})
        self.assertEqual(self.events(env, "2026-12-22"), [])

    def test_recurring_is_read_only(self):
        env = make(self.tmp, {"perso": [vevent("r1", "20261201T180000", "20261201T190000",
                                               "Sport", "RRULE:FREQ=WEEKLY")]})
        out = self.events(env, "2026-12-08")
        self.assertEqual(len(out), 1)
        self.assertTrue(out[0]["recurring"])
        self.assertTrue(out[0]["readOnly"])

    def test_invitation_is_read_only(self):
        env = make(self.tmp, {"perso": [
            vevent("i1", "20261221T090000", "20261221T100000", "Invit",
                   "ORGANIZER;CN=Bob:mailto:other@example.org"),
            vevent("m1", "20261221T110000", "20261221T120000", "Mine",
                   "ORGANIZER:mailto:me@example.org")]})
        ro = {e["uid"]: e["readOnly"] for e in self.events(env, "2026-12-21")}
        self.assertEqual(ro, {"i1": True, "m1": False})

    def test_read_only_calendar(self):
        env = make(self.tmp, {"feries": [vevent("n1", "20261225", "20261226", "Noël")]})
        out = self.events(env, "2026-12-25")
        self.assertEqual(out[0]["calendar"], "feries")
        self.assertTrue(out[0]["readOnly"])

    def test_multi_day_is_read_only(self):
        env = make(self.tmp, {"perso": [vevent("v1", "20261221", "20261224", "Vacances")]})
        out = self.events(env, "2026-12-22")
        self.assertEqual(len(out), 1)
        self.assertTrue(out[0]["readOnly"])

    def test_days_of_month(self):
        env = make(self.tmp, {"perso": [
            vevent("a", "20261203T100000", "20261203T110000"),
            vevent("b", "20261221", "20261222"),
            vevent("r", "20261201T180000", "20261201T190000", "Sport", "RRULE:FREQ=WEEKLY")]})
        code, out = run(env, "days", "2026-12")
        self.assertEqual(code, 0, out)
        self.assertEqual(out, ["2026-12-01", "2026-12-03", "2026-12-08", "2026-12-15",
                               "2026-12-21", "2026-12-22", "2026-12-29"])

    def test_empty_root(self):
        env = make(self.tmp)
        env["CALENDAR_ROOT"] = os.path.join(self.tmp, "absent")
        self.assertEqual(run(env, "calendars"), (0, []))
        self.assertEqual(self.events(env, "2026-12-21"), [])

    def test_bad_arguments(self):
        env = make(self.tmp)
        code, out = run(env, "events", "demain")
        self.assertEqual(code, 1)
        self.assertIn("error", out)


if __name__ == "__main__":
    unittest.main()
