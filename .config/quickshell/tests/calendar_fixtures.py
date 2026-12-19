"""Fake Google calendars (vdir + khal config) for the calendar helper tests."""
import json
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
HELPER = os.path.join(HERE, "..", "utils", "calendar_helper.py")
OWNER = "me@example.org"


def vevent(uid, start, end=None, summary="Event", extra=""):
    """start/end: 'YYYYMMDD' (all day) or 'YYYYMMDDTHHMMSS' (Europe/Paris)."""
    def prop(name, v):
        return f"{name};VALUE=DATE:{v}" if "T" not in v else f"{name};TZID=Europe/Paris:{v}"
    lines = ["BEGIN:VEVENT", f"UID:{uid}", "DTSTAMP:20261201T000000Z", prop("DTSTART", start)]
    if end:
        lines.append(prop("DTEND", end))
    lines.append(f"SUMMARY:{summary}")
    lines += [l for l in extra.strip().splitlines() if l]
    lines.append("END:VEVENT")
    return "\n".join(lines)


def make(tmp, events=None):
    """events: {calendar_dir: [vevent text, ...]}. Returns the env for the helper."""
    root = os.path.join(tmp, "google")
    for cal in ("perso", "feries"):
        os.makedirs(os.path.join(root, cal), exist_ok=True)
    for cal, evs in (events or {}).items():
        os.makedirs(os.path.join(root, cal), exist_ok=True)
        for ev in evs:
            uid = ev.split("UID:", 1)[1].split("\n", 1)[0].strip()
            with open(os.path.join(root, cal, uid + ".ics"), "w") as f:
                f.write("BEGIN:VCALENDAR\nVERSION:2.0\nPRODID:-//test//\n" + ev + "\nEND:VCALENDAR\n")
    conf = os.path.join(tmp, "calendars.json")
    with open(conf, "w") as f:
        json.dump({"owner": OWNER, "default": "perso", "calendars": {
            "perso": {"name": "Perso", "color": "#4285f4", "readOnly": False},
            "feries": {"name": "Jours fériés", "color": "#0b8043", "readOnly": True}}}, f)
    khal = os.path.join(tmp, "khal.conf")
    with open(khal, "w") as f:
        f.write(f"""[calendars]
[[google]]
path = {root}/*
type = discover
[sqlite]
path = {tmp}/khal.db
[locale]
timeformat = %H:%M
dateformat = %Y-%m-%d
longdateformat = %Y-%m-%d
datetimeformat = %Y-%m-%d %H:%M
longdatetimeformat = %Y-%m-%d %H:%M
local_timezone = Europe/Paris
default_timezone = Europe/Paris
""")
    token = os.path.join(tmp, "google_token")
    with open(token, "w") as f:
        f.write("{}")
    env = dict(os.environ, CALENDAR_TOKEN=token, CALENDAR_ROOT=root, CALENDAR_CONF=conf, KHAL_CONFIG=khal,
               CALENDAR_STATE=os.path.join(tmp, "state"), CALENDAR_NO_SYNC="1",
               VDIRSYNCER="/bin/true", CALENDAR_NOTIFY="/bin/true")
    return env


def run(env, *args, stdin=None):
    """Runs the helper: (exit code, parsed JSON stdout)."""
    p = subprocess.run([sys.executable, HELPER, *args], env=env, input=stdin,
                       capture_output=True, text=True, timeout=60)
    try:
        out = json.loads(p.stdout)
    except ValueError:
        out = {"_raw": p.stdout, "_err": p.stderr}
    return p.returncode, out
