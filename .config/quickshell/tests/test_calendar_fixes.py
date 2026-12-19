"""calendar_helper.py: fixes from the final review (races, duplicate UIDs, ...).

Run (in .config/quickshell): python3 -m unittest discover -s tests -p 'test_*.py'
"""
import json
import os
import subprocess
import sys
import tempfile
import time
import unittest

from calendar_fixtures import HELPER, make, run, vevent


class Base(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.tmp = self._tmp.name

    def tearDown(self):
        self._tmp.cleanup()

    def slow_fake(self, env, seconds=1.5):
        """vdirsyncer that logs start/end times and takes a while."""
        log = os.path.join(self.tmp, "calls")
        path = os.path.join(self.tmp, "vdirsyncer")
        with open(path, "w") as f:
            f.write(f'#!/bin/sh\necho "start $(date +%s.%N)" >> {log}\nsleep {seconds}\n'
                    f'echo "end $(date +%s.%N)" >> {log}\n')
        os.chmod(path, 0o755)
        env["VDIRSYNCER"] = path
        return log

    def calls(self, log):
        try:
            with open(log) as f:
                return [l.split() for l in f.read().splitlines()]
        except OSError:
            return []


class Races(Base):
    def test_write_waits_for_a_running_sync(self):
        env = make(self.tmp, {"perso": [vevent("e1", "20261222T090000", "20261222T100000", "Old")]})
        log = self.slow_fake(env)
        sync = subprocess.Popen([sys.executable, HELPER, "sync"], env=env,
                                stdout=subprocess.DEVNULL)
        time.sleep(0.5)                                   # vdirsyncer is running
        code, out = run(env, "edit", "e1", stdin=json.dumps({"title": "New"}))
        done = time.time()
        sync.wait(10)
        self.assertEqual(code, 0, out)
        ends = [float(c[1]) for c in self.calls(log) if c[0] == "end"]
        self.assertTrue(ends and done >= ends[0], "the edit landed while vdirsyncer was running")

    def test_skipped_sync_runs_again_after_the_current_one(self):
        env = make(self.tmp)
        log = self.slow_fake(env, 1)
        first = subprocess.Popen([sys.executable, HELPER, "sync"], env=env,
                                 stdout=subprocess.DEVNULL)
        time.sleep(0.4)
        self.assertEqual(run(env, "sync"), (0, {"skipped": True}))
        first.wait(15)
        self.assertEqual([c[0] for c in self.calls(log)].count("start"), 2)


class DuplicateUids(Base):
    def setUp(self):
        super().setUp()
        ev = vevent("dup", "20261222T090000", "20261222T100000", "Repas")
        self.env = make(self.tmp, {"perso": [ev], "travail": [ev]})
        conf_path = self.env["CALENDAR_CONF"]
        with open(conf_path) as f:
            conf = json.load(f)
        conf["calendars"]["travail"] = {"name": "Travail", "readOnly": False}
        with open(conf_path, "w") as f:
            json.dump(conf, f)

    def path(self, cal):
        return os.path.join(self.env["CALENDAR_ROOT"], cal, "dup.ics")

    def test_each_copy_listed_with_its_calendar(self):
        code, evs = run(self.env, "events", "2026-12-22")
        self.assertEqual(code, 0, evs)
        self.assertEqual(sorted(e["calendar"] for e in evs), ["perso", "travail"])

    def test_delete_targets_the_given_calendar(self):
        self.assertEqual(run(self.env, "delete", "dup", "travail"), (0, {}))
        self.assertFalse(os.path.exists(self.path("travail")))
        self.assertTrue(os.path.exists(self.path("perso")))

    def test_ambiguous_uid_without_calendar_is_refused(self):
        self.assertEqual(run(self.env, "delete", "dup")[0], 1)
        self.assertTrue(os.path.exists(self.path("travail")))
        self.assertTrue(os.path.exists(self.path("perso")))

    def test_edit_targets_the_given_calendar(self):
        code, out = run(self.env, "edit", "dup", "travail", stdin=json.dumps({"title": "Pro"}))
        self.assertEqual(code, 0, out)
        with open(self.path("travail")) as f:
            self.assertIn("SUMMARY:Pro", f.read())
        with open(self.path("perso")) as f:
            self.assertIn("SUMMARY:Repas", f.read())


class Organizer(Base):
    def test_event_organised_by_one_of_my_calendars_is_editable(self):
        env = make(self.tmp, {"famille@group.calendar.google.com": [vevent(
            "g1", "20261222T090000", "20261222T100000", "Anniv",
            "ORGANIZER:mailto:famille@group.calendar.google.com")]})
        with open(env["CALENDAR_CONF"]) as f:
            conf = json.load(f)
        conf["calendars"]["famille@group.calendar.google.com"] = {"readOnly": False}
        with open(env["CALENDAR_CONF"], "w") as f:
            json.dump(conf, f)
        code, evs = run(env, "events", "2026-12-22")
        self.assertFalse(evs[0]["readOnly"])
        self.assertEqual(run(env, "edit", "g1", stdin=json.dumps({"title": "X"}))[0], 0)


class FoldedUid(Base):
    def test_long_folded_uid_is_found(self):
        uid = "040000008200E00074C5B7101A82E00800000000" + "A" * 60
        env = make(self.tmp, {"feries": [vevent(uid, "20261225", "20261226", "Long")]})
        with open(os.path.join(env["CALENDAR_ROOT"], "feries", "displayname"), "w") as f:
            f.write("Jours fériés")    # khal then names the calendar by it, not the folder
        path = os.path.join(env["CALENDAR_ROOT"], "feries", uid + ".ics")
        with open(path) as f:
            s = f.read()
        with open(path, "w") as f:   # fold the UID line as RFC 5545 does
            f.write(s.replace("UID:" + uid, "UID:" + uid[:60] + "\r\n " + uid[60:]))
        code, evs = run(env, "events", "2026-12-25")
        self.assertEqual(evs[0]["calendar"], "feries")
        self.assertTrue(evs[0]["readOnly"])


class MissingToken(Base):
    def test_no_token_means_reconnect_without_running_vdirsyncer(self):
        env = make(self.tmp)
        log = self.slow_fake(env, 0)
        env["CALENDAR_TOKEN"] = os.path.join(self.tmp, "absent")
        code, out = run(env, "sync")
        self.assertEqual(code, 1)
        self.assertEqual(self.calls(log), [])
        code, st = run(env, "status")
        self.assertTrue(st["needsReconnect"])


class Upcoming(Base):
    def test_upcoming_lists_events_with_their_date(self):
        today = time.strftime("%Y%m%d")
        env = make(self.tmp, {"perso": [vevent("u1", today + "T230000", today + "T233000", "Tard")],
                              "feries": [vevent("u2", today, None, "Fête")]})
        code, evs = run(env, "upcoming", "2")
        self.assertEqual(code, 0, evs)
        by = {e["uid"]: e for e in evs}
        self.assertEqual(by["u1"]["date"], time.strftime("%Y-%m-%d"))
        self.assertEqual(by["u1"]["start"], "23:00")
        self.assertFalse(by["u1"]["readOnly"])
        self.assertTrue(by["u2"]["readOnly"])


if __name__ == "__main__":
    unittest.main()
