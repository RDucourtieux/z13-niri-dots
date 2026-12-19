"""calendar_helper.py: add / edit / delete.

Run (in .config/quickshell): python3 -m unittest discover -s tests -p 'test_*.py'
"""
import json
import os
import tempfile
import unittest

from calendar_fixtures import make, run, vevent


class Write(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.tmp = self._tmp.name

    def tearDown(self):
        self._tmp.cleanup()

    def files(self, env, cal="perso"):
        d = os.path.join(env["CALENDAR_ROOT"], cal)
        return sorted(os.listdir(d))

    def read(self, env, name, cal="perso"):
        with open(os.path.join(env["CALENDAR_ROOT"], cal, name)) as f:
            return f.read()

    def add(self, env, **form):
        return run(env, "add", stdin=json.dumps(form))

    def test_add_timed_event(self):
        env = make(self.tmp)
        code, out = self.add(env, title="Dentiste", date="2026-12-22", start="14:00",
                             end="15:00", allDay=False)
        self.assertEqual(code, 0, out)
        self.assertEqual(self.files(env), [out["uid"] + ".ics"])
        code, evs = run(env, "events", "2026-12-22")
        self.assertEqual([(e["uid"], e["title"], e["start"], e["end"]) for e in evs],
                         [(out["uid"], "Dentiste", "14:00", "15:00")])
        ics = self.read(env, out["uid"] + ".ics")
        self.assertIn("DTSTART;TZID=Europe/Paris:20261222T140000", ics)
        self.assertIn("DTSTAMP:", ics)

    def test_add_all_day(self):
        env = make(self.tmp)
        code, out = self.add(env, title="Congé", date="2026-12-22", allDay=True)
        self.assertEqual(code, 0, out)
        ics = self.read(env, out["uid"] + ".ics")
        self.assertIn("DTSTART;VALUE=DATE:20261222", ics)
        self.assertIn("DTEND;VALUE=DATE:20261223", ics)

    def test_add_keeps_unicode_title(self):
        env = make(self.tmp)
        title = 'Réunion "été"\nsuite'
        code, out = self.add(env, title=title, date="2026-12-22", start="09:00",
                             end="10:00", allDay=False, location="Café, 2e étage")
        self.assertEqual(code, 0, out)
        code, evs = run(env, "events", "2026-12-22")
        self.assertEqual(evs[0]["title"], title)
        self.assertEqual(evs[0]["location"], "Café, 2e étage")

    def test_add_goes_to_chosen_or_default_calendar(self):
        env = make(self.tmp, {"travail": []})
        code, out = self.add(env, title="A", date="2026-12-22", allDay=True, calendar="travail")
        self.assertEqual(code, 0, out)
        self.assertEqual(len(self.files(env, "travail")), 1)
        self.assertEqual(self.files(env), [])

    def test_add_rejects_read_only_calendar(self):
        env = make(self.tmp)
        code, out = self.add(env, title="X", date="2026-12-22", allDay=True, calendar="feries")
        self.assertEqual(code, 1)
        self.assertIn("read-only calendar", out["error"])
        self.assertEqual(self.files(env, "feries"), [])

    def test_add_rejects_unknown_calendar(self):
        env = make(self.tmp)
        code, out = self.add(env, title="X", date="2026-12-22", allDay=True, calendar="nope")
        self.assertEqual(code, 1)

    def test_add_rejects_end_before_start(self):
        env = make(self.tmp)
        code, out = self.add(env, title="X", date="2026-12-22", start="15:00", end="14:00",
                             allDay=False)
        self.assertEqual(code, 1)
        self.assertEqual(self.files(env), [])

    def test_add_rejects_empty_title_and_bad_input(self):
        env = make(self.tmp)
        self.assertEqual(self.add(env, title="  ", date="2026-12-22", allDay=True)[0], 1)
        self.assertEqual(self.add(env, title="X", date="22/12", allDay=True)[0], 1)
        self.assertEqual(run(env, "add", stdin="pas du json")[0], 1)
        self.assertEqual(self.files(env), [])

    def test_edit_keeps_unknown_properties(self):
        env = make(self.tmp, {"perso": [vevent(
            "e1", "20261222T090000", "20261222T100000", "Old",
            "DESCRIPTION:Notes\nSEQUENCE:2\nBEGIN:VALARM\nACTION:DISPLAY\n"
            "DESCRIPTION:Rappel\nTRIGGER:-PT10M\nEND:VALARM")]})
        code, out = run(env, "edit", "e1", stdin=json.dumps({"title": "New"}))
        self.assertEqual(code, 0, out)
        ics = self.read(env, "e1.ics")
        self.assertIn("SUMMARY:New", ics)
        self.assertIn("DESCRIPTION:Notes", ics)
        self.assertIn("BEGIN:VALARM", ics)
        self.assertIn("SEQUENCE:3", ics)
        self.assertIn("LAST-MODIFIED:", ics)
        self.assertIn("DTSTART;TZID=Europe/Paris:20261222T090000", ics)

    def test_edit_moves_to_all_day_and_back(self):
        env = make(self.tmp, {"perso": [vevent("e1", "20261222T090000", "20261222T100000")]})
        code, out = run(env, "edit", "e1", stdin=json.dumps({"allDay": True, "date": "2026-12-23"}))
        self.assertEqual(code, 0, out)
        self.assertIn("DTSTART;VALUE=DATE:20261223", self.read(env, "e1.ics"))
        code, out = run(env, "edit", "e1", stdin=json.dumps(
            {"allDay": False, "start": "08:00", "end": "08:30"}))
        self.assertEqual(code, 0, out)
        ics = self.read(env, "e1.ics")
        self.assertIn("DTSTART;TZID=Europe/Paris:20261223T080000", ics)
        self.assertIn("DTEND;TZID=Europe/Paris:20261223T083000", ics)

    def test_edit_and_delete_refuse_read_only(self):
        env = make(self.tmp, {
            "perso": [vevent("r1", "20261201T180000", "20261201T190000", "Sport", "RRULE:FREQ=WEEKLY"),
                      vevent("i1", "20261222T090000", "20261222T100000", "Inv",
                             "ORGANIZER:mailto:other@example.org")],
            "feries": [vevent("n1", "20261225", "20261226", "Noël")]})
        for uid, cal in (("r1", "perso"), ("i1", "perso"), ("n1", "feries")):
            before = self.read(env, uid + ".ics", cal)
            self.assertEqual(run(env, "edit", uid, stdin=json.dumps({"title": "X"}))[0], 1, uid)
            self.assertEqual(run(env, "delete", uid)[0], 1, uid)
            self.assertEqual(self.read(env, uid + ".ics", cal), before)

    def test_delete_removes_file(self):
        env = make(self.tmp, {"perso": [vevent("e1", "20261222T090000", "20261222T100000")]})
        self.assertEqual(run(env, "delete", "e1"), (0, {}))
        self.assertEqual(self.files(env), [])
        self.assertEqual(run(env, "events", "2026-12-22"), (0, []))

    def test_edit_or_delete_unknown_uid(self):
        env = make(self.tmp)
        self.assertEqual(run(env, "delete", "nope")[0], 1)
        self.assertEqual(run(env, "edit", "nope", stdin="{}")[0], 1)


if __name__ == "__main__":
    unittest.main()
