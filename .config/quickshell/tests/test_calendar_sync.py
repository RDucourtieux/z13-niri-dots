"""calendar_helper.py sync: lock, conflict copies, sync state.

Run (in .config/quickshell): python3 -m unittest discover -s tests -p 'test_*.py'
"""
import fcntl
import glob
import json
import os
import tempfile
import unittest

from calendar_fixtures import make, run, vevent


class Sync(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.tmp = self._tmp.name
        self.env = make(self.tmp, {"perso": [vevent("e1", "20261222T090000", "20261222T100000", "Old")]})
        self.ics = os.path.join(self.env["CALENDAR_ROOT"], "perso", "e1.ics")
        self.called = os.path.join(self.tmp, "called")
        self.notified = os.path.join(self.tmp, "notified")
        notify = os.path.join(self.tmp, "notify")
        with open(notify, "w") as f:
            f.write(f'#!/bin/sh\necho "$@" >> {self.notified}\n')
        os.chmod(notify, 0o755)
        self.env["CALENDAR_NOTIFY"] = notify

    def tearDown(self):
        self._tmp.cleanup()

    def fake(self, code=0, output="", rewrite=False):
        """Fake vdirsyncer: records the call, may rewrite e1.ics as Google would."""
        path = os.path.join(self.tmp, "vdirsyncer")
        body = f'#!/bin/sh\necho "$@" >> {self.called}\n'
        if rewrite:
            body += f"sed -i 's/^SUMMARY:.*/SUMMARY:Google/' {self.ics}\n"
        body += f"printf '%s\\n' '{output}'\nexit {code}\n"
        with open(path, "w") as f:
            f.write(body)
        os.chmod(path, 0o755)
        self.env["VDIRSYNCER"] = path

    def state(self):
        code, out = run(self.env, "status")
        self.assertEqual(code, 0, out)
        return out

    def conflicts(self):
        return glob.glob(os.path.join(os.path.dirname(self.env["CALENDAR_ROOT"]), "conflicts", "*"))

    def edit_locally(self):
        with open(self.ics) as f:
            s = f.read()
        with open(self.ics, "w") as f:
            f.write(s.replace("SUMMARY:Old", "SUMMARY:Mine"))

    def test_status_before_any_sync(self):
        self.assertEqual(self.state(), {})

    def test_sync_success_records_time(self):
        self.fake()
        code, out = run(self.env, "sync")
        self.assertEqual(code, 0, out)
        st = self.state()
        self.assertTrue(st["lastSuccess"])
        self.assertIsNone(st["lastError"])
        self.assertFalse(st["needsReconnect"])
        with open(self.called) as f:
            self.assertEqual(f.read().split(), ["sync"])

    def test_sync_failure_records_error(self):
        self.fake()
        run(self.env, "sync")
        first = self.state()["lastSuccess"]
        self.fake(code=1, output="error: Cannot connect to host")
        code, out = run(self.env, "sync")
        self.assertEqual(code, 1)
        st = self.state()
        self.assertIn("Cannot connect", st["lastError"])
        self.assertFalse(st["needsReconnect"])
        self.assertEqual(st["lastSuccess"], first)

    def test_sync_auth_error_needs_reconnect(self):
        for msg in ("oauthlib.oauth2.rfc6749.errors.InvalidGrantError: (invalid_grant) Token has been expired",
                    "Request failed: 401 Unauthorized"):
            self.fake(code=1, output=msg)
            run(self.env, "sync")
            self.assertTrue(self.state()["needsReconnect"], msg)
        self.fake()
        run(self.env, "sync")
        self.assertFalse(self.state()["needsReconnect"])

    def test_conflict_copy_kept(self):
        self.fake()
        run(self.env, "sync")                 # baseline
        self.edit_locally()                   # changed on the PC...
        self.fake(rewrite=True)               # ...and Google's version wins
        code, out = run(self.env, "sync")
        self.assertEqual(code, 0, out)
        copies = self.conflicts()
        self.assertEqual(len(copies), 1)
        with open(copies[0]) as f:
            self.assertIn("SUMMARY:Mine", f.read())
        self.assertEqual(self.state()["conflicts"], 1)
        with open(self.notified) as f:
            self.assertIn("1 change replaced by Google", f.read())

    def test_no_conflict_for_remote_only_change(self):
        self.fake()
        run(self.env, "sync")
        self.fake(rewrite=True)               # only Google changed it
        run(self.env, "sync")
        self.assertEqual(self.conflicts(), [])
        self.assertEqual(self.state().get("conflicts", 0), 0)
        self.assertFalse(os.path.exists(self.notified))

    def test_no_conflict_when_local_change_is_pushed(self):
        self.fake()
        run(self.env, "sync")
        self.edit_locally()
        run(self.env, "sync")                 # pushed, file unchanged by the sync
        self.assertEqual(self.conflicts(), [])

    def test_sync_is_exclusive(self):
        self.fake()
        state = self.env["CALENDAR_STATE"]
        os.makedirs(state, exist_ok=True)
        with open(os.path.join(state, "sync.lock"), "w") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            code, out = run(self.env, "sync")
        self.assertEqual((code, out), (0, {"skipped": True}))
        self.assertFalse(os.path.exists(self.called))


if __name__ == "__main__":
    unittest.main()
