#!/usr/bin/env python3
"""Calendar helper: the overlay's only door to the Google calendars.

The calendars are a local copy kept in sync with Google by vdirsyncer
(~/.local/share/calendars/google/<calendar>/*.ics); khal reads it (it expands
recurrences). Every command prints JSON on stdout; on error, {"error": "..."} and
exit code 1.

  calendars                 -> [{id, name, color, default, readOnly}]
  days YYYY-MM              -> ["YYYY-MM-DD", ...] days with at least one event
  events YYYY-MM-DD         -> [{uid, calendar, title, start, end, allDay,
                                 location, recurring, readOnly}]
  upcoming DAYS             -> same, from today on, each with its "date"
  add        (JSON on stdin: {calendar?, title, date, start?, end?, allDay,
              location?})   -> {uid}
  edit UID [CALENDAR]  (same fields, all optional) -> {uid}
  delete UID [CALENDAR]     -> {}   (CALENDAR needed when the UID is in several)
  sync                      -> {} (or {"skipped": true} if one is running)
  status                    -> last sync state, {} before the first one
Writes go straight to the .ics files, then a sync starts in the background
(CALENDAR_NO_SYNC=1 to skip it). Every sync (timer included) goes through
`sync`: Google wins conflicts in vdirsyncer, so a local version it overwrites is
copied to <root>/../conflicts/ first and the user is notified.

Paths can be overridden (tests): CALENDAR_ROOT, CALENDAR_CONF, KHAL_CONFIG,
CALENDAR_STATE, VDIRSYNCER.
"""
import calendar as _calendar
import datetime as dt
import json
import os
import re
import subprocess
import sys

HOME = os.path.expanduser("~")


def env_path(name, default):
    return os.path.expanduser(os.environ.get(name) or default)


ROOT = env_path("CALENDAR_ROOT", "~/.local/share/calendars/google")
CONF = env_path("CALENDAR_CONF", "~/.config/calendar/calendars.json")
KHAL_CONFIG = env_path("KHAL_CONFIG", "~/.config/khal/config")
STATE = env_path("CALENDAR_STATE", "~/.cache/calendar")

KHAL_FIELDS = ["uid", "calendar", "title", "start-date", "start-time", "end-date",
               "end-time", "all-day", "location", "repeat-pattern", "organizer"]


class Fail(Exception):
    pass


# ---------- local configuration and files ----------

def load_conf():
    try:
        with open(CONF) as f:
            conf = json.load(f)
    except (OSError, ValueError):
        conf = {}
    conf.setdefault("owner", "")
    conf.setdefault("default", None)
    conf.setdefault("calendars", {})
    return conf


def calendar_dirs():
    try:
        return sorted(d for d in os.listdir(ROOT)
                      if not d.startswith(".") and os.path.isdir(os.path.join(ROOT, d)))
    except OSError:
        return []


def _meta(cal_id, name):
    """vdirsyncer metadata file (displayname, color) in the calendar folder."""
    try:
        with open(os.path.join(ROOT, cal_id, name)) as f:
            return f.read().strip()
    except OSError:
        return ""


_UID = re.compile(r"^UID:(.+?)\s*$", re.M)


def unfold(text):
    """RFC 5545 line unfolding (long UIDs are folded over several lines)."""
    return re.sub(r"\r?\n[ \t]", "", text)


def uid_index():
    """{uid: [paths]} over every .ics of every calendar. Google keeps the same
    UID in each calendar invited to an event, so a UID can have several files."""
    index = {}
    for cal in calendar_dirs():
        folder = os.path.join(ROOT, cal)
        for name in sorted(os.listdir(folder)):
            if not name.endswith(".ics"):
                continue
            path = os.path.join(folder, name)
            try:
                with open(path, encoding="utf-8") as f:
                    m = _UID.search(unfold(f.read()))
            except OSError:
                continue
            if m:
                index.setdefault(m.group(1), []).append(path)
    return index


def khal_names():
    """{khal calendar name: folder}: khal names a discovered calendar after its
    displayname file, else its folder."""
    names = {}
    for d in calendar_dirs():
        names.setdefault(_meta(d, "displayname") or d, d)
        names.setdefault(d, d)
    return names


def folder_of(path):
    return os.path.basename(os.path.dirname(path))


def find_event(uid, calendar=None):
    """(path, icalendar.Calendar) of the event, or None. Fails when the UID is in
    several calendars and none (or an unknown one) is given."""
    import icalendar
    paths = uid_index().get(uid, [])
    if calendar:
        paths = [p for p in paths if folder_of(p) == calendar]
    if not paths:
        return None
    if len(paths) > 1:
        raise Fail("event is in several calendars: say which one")
    with open(paths[0], "rb") as f:
        return paths[0], icalendar.Calendar.from_ical(f.read())


def organizer_email(value):
    v = str(value or "").strip()
    m = re.search(r"\(([^()]*@[^()]*)\)\s*$", v)
    if m:
        v = m.group(1)
    if v.lower().startswith("mailto:"):
        v = v[7:]
    return v.strip().lower()


def is_invitation(organizer, conf):
    """Organised by someone else: not the account, nor one of its own calendars
    (Google sets ORGANIZER to the calendar id for a secondary calendar)."""
    email = organizer_email(organizer)
    if not email:
        return False
    mine = {str(conf.get("owner", "")).strip().lower()}
    mine.update(c.lower() for c, v in conf["calendars"].items() if not v.get("readOnly"))
    return email not in mine


def calendar_read_only(cal_id, conf):
    return bool(conf["calendars"].get(cal_id, {}).get("readOnly", False))


def is_read_only(cal_id, vevent, conf):
    """Whether the panel must not edit this event (icalendar VEVENT)."""
    if calendar_read_only(cal_id, conf) or "RRULE" in vevent or "RDATE" in vevent:
        return True
    if is_invitation(vevent.get("ORGANIZER"), conf):
        return True
    start = vevent.get("DTSTART")
    end = vevent.get("DTEND")
    if start is not None and end is not None:
        s, e = start.dt, end.dt
        if isinstance(s, dt.datetime):
            return (e - dt.timedelta(microseconds=1)).date() != s.date() if e > s else False
        return (e - s).days > 1
    return False


# ---------- khal ----------

def khal_days(first, ndays):
    """One list of events (dicts) per day, from khal."""
    cmd = ["khal", "-c", KHAL_CONFIG, "list"]
    for f in KHAL_FIELDS:
        cmd += ["--json", f]
    cmd += [first.isoformat(), f"{ndays}d"]
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=60)
    except (OSError, subprocess.TimeoutExpired) as e:
        raise Fail(f"khal failed: {e}")
    if p.returncode != 0:
        raise Fail("khal failed: " + (p.stderr.strip().splitlines() or ["?"])[-1])
    days = []
    for line in p.stdout.splitlines():
        line = line.strip()
        if line.startswith("["):
            days.append(json.loads(line))
    return days


def parse_date(text, fmt):
    try:
        return dt.datetime.strptime(text, fmt).date()
    except (TypeError, ValueError):
        raise Fail(f"bad date: {text!r}")


def rgb(color):
    """'#RRGGBB' from Google's '#RRGGBBAA' (QML would read 8 digits as #AARRGGBB)."""
    m = re.fullmatch(r"#([0-9a-fA-F]{6})(?:[0-9a-fA-F]{2})?", (color or "").strip())
    return "#" + m.group(1).lower() if m else ""


def cmd_calendars(_args):
    conf = load_conf()
    dirs = calendar_dirs()
    default = conf.get("default")
    if default not in dirs:
        default = next((d for d in dirs if not calendar_read_only(d, conf)), None)
    out = []
    for d in dirs:
        c = conf["calendars"].get(d, {})
        out.append({"id": d,
                    "name": c.get("name") or _meta(d, "displayname") or d,
                    "color": rgb(c.get("color") or _meta(d, "color")),
                    "default": d == default,
                    "readOnly": calendar_read_only(d, conf)})
    return out


def to_event(raw, conf, index, names):
    paths = index.get(raw.get("uid", ""), [])
    folder = names.get(raw.get("calendar", ""))
    here = [p for p in paths if folder_of(p) == folder] if folder else []
    if len(here) == 1:
        cal = folder
    elif len(paths) == 1:
        cal = folder_of(paths[0])
    else:
        cal = folder or raw.get("calendar", "")
    ambiguous = len(here) != 1 and len(paths) > 1
    all_day = raw.get("all-day") == "True"
    recurring = bool(raw.get("repeat-pattern"))
    multi_day = raw.get("start-date") != raw.get("end-date")
    return {"uid": raw.get("uid", ""),
            "calendar": cal,
            "title": raw.get("title", ""),
            "start": None if all_day else raw.get("start-time") or None,
            "end": None if all_day else raw.get("end-time") or None,
            "allDay": all_day,
            "location": raw.get("location", ""),
            "recurring": recurring,
            "readOnly": (calendar_read_only(cal, conf) or recurring or multi_day or ambiguous
                         or is_invitation(raw.get("organizer"), conf))}


def cmd_events(args):
    if len(args) != 1:
        raise Fail("usage: events YYYY-MM-DD")
    day = parse_date(args[0], "%Y-%m-%d")
    if not calendar_dirs():
        return []
    conf, index, names = load_conf(), uid_index(), khal_names()
    raws = [r for d in khal_days(day, 1) for r in d]
    events = [to_event(r, conf, index, names) for r in raws]
    events.sort(key=lambda e: (not e["allDay"], e["start"] or "", e["title"].lower()))
    return events


def cmd_days(args):
    if len(args) != 1:
        raise Fail("usage: days YYYY-MM")
    first = parse_date(args[0] + "-01", "%Y-%m-%d") if re.fullmatch(r"\d{4}-\d{2}", args[0] or "") \
        else parse_date(args[0], "%Y-%m")
    if not calendar_dirs():
        return []
    n = _calendar.monthrange(first.year, first.month)[1]
    days = khal_days(first, n)
    if len(days) == n:  # khal prints one line per day of the range
        return [(first + dt.timedelta(i)).isoformat() for i, evs in enumerate(days) if evs]
    # fallback: start dates only (should not happen)
    return sorted({r["start-date"] for d in days for r in d
                   if r.get("start-date", "").startswith(args[0])})


# ---------- writing ----------

TZ = "Europe/Paris"


def read_form(stdin):
    try:
        form = json.loads(stdin.read() or "{}")
    except ValueError:
        raise Fail("bad input: JSON expected")
    if not isinstance(form, dict):
        raise Fail("bad input: JSON object expected")
    return form


def parse_time(text):
    if not isinstance(text, str) or not re.fullmatch(r"\d{1,2}:\d{2}", text):
        raise Fail(f"bad time: {text!r}")
    h, m = map(int, text.split(":"))
    if h > 23 or m > 59:
        raise Fail(f"bad time: {text!r}")
    return dt.time(h, m)


def validate(form):
    """{title, date, start, end, allDay, location} -> checked values."""
    title = str(form.get("title") or "").strip()
    if not title:
        raise Fail("title required")
    day = parse_date(form.get("date"), "%Y-%m-%d")
    all_day = bool(form.get("allDay"))
    start = end = None
    if not all_day:
        start, end = parse_time(form.get("start")), parse_time(form.get("end"))
        if end <= start:
            raise Fail("end must be after start")
    return {"title": title, "date": day, "start": start, "end": end, "allDay": all_day,
            "location": str(form.get("location") or "").strip()}


def set_times(ev, v):
    from zoneinfo import ZoneInfo
    for k in ("DTSTART", "DTEND", "DURATION"):
        if k in ev:
            del ev[k]
    if v["allDay"]:
        ev.add("DTSTART", v["date"])
        ev.add("DTEND", v["date"] + dt.timedelta(days=1))
    else:
        tz = ZoneInfo(TZ)
        ev.add("DTSTART", dt.datetime.combine(v["date"], v["start"], tz))
        ev.add("DTEND", dt.datetime.combine(v["date"], v["end"], tz))


def set_text(ev, key, value):
    if key in ev:
        del ev[key]
    if value:
        ev.add(key, value)


def now_utc():
    return dt.datetime.now(dt.timezone.utc).replace(microsecond=0)


def write_ics(path, cal):
    tmp = os.path.join(os.path.dirname(path), "." + os.path.basename(path) + ".tmp")
    with open(tmp, "wb") as f:
        f.write(cal.to_ical())
    os.replace(tmp, path)


def start_sync():
    if os.environ.get("CALENDAR_NO_SYNC"):
        return
    subprocess.Popen([sys.executable, os.path.abspath(__file__), "sync"],
                     stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                     stderr=subprocess.DEVNULL, start_new_session=True)


def first_vevent(cal):
    for c in cal.walk("VEVENT"):
        return c
    raise Fail("no event in file")


class write_lock:
    """Held around every write of an .ics: no file changes while vdirsyncer runs,
    so a sync's before/after difference is vdirsyncer's own (conflict copies)."""
    def __enter__(self):
        import fcntl
        import time
        os.makedirs(STATE, exist_ok=True)
        self.f = open(os.path.join(STATE, "sync.lock"), "w")
        deadline = time.monotonic() + WRITE_WAIT
        while True:
            try:
                fcntl.flock(self.f, fcntl.LOCK_EX | fcntl.LOCK_NB)
                return self
            except OSError:
                if time.monotonic() > deadline:
                    self.f.close()
                    raise Fail("sync in progress, try again")
                time.sleep(0.2)

    def __exit__(self, *exc):
        self.f.close()
        return False


WRITE_WAIT = float(os.environ.get("CALENDAR_WRITE_WAIT") or 30)


def editable(uid, calendar=None):
    found = find_event(uid, calendar)
    if not found:
        raise Fail(f"unknown event: {uid}")
    path, cal = found
    cal_id = os.path.basename(os.path.dirname(path))
    if is_read_only(cal_id, first_vevent(cal), load_conf()) or \
            len(list(cal.walk("VEVENT"))) > 1:  # several VEVENTs = recurrence exceptions
        raise Fail("read-only event: edit it from Google Calendar")
    return path, cal


def cmd_add(args, stdin=sys.stdin):
    with write_lock():
        out = _add(args, stdin)
    start_sync()
    return out


def _add(_args, stdin):
    import icalendar
    import uuid
    form = read_form(stdin)
    conf = load_conf()
    cal_id = form.get("calendar") or next((c["id"] for c in cmd_calendars([]) if c["default"]), None)
    if not cal_id or cal_id not in calendar_dirs():
        raise Fail(f"unknown calendar: {cal_id}")
    if calendar_read_only(cal_id, conf):
        raise Fail("read-only calendar")
    v = validate(form)
    uid = f"{uuid.uuid4()}@kyo"
    cal = icalendar.Calendar()
    cal.add("PRODID", "-//kyo//calendar_helper.py//")
    cal.add("VERSION", "2.0")
    ev = icalendar.Event()
    ev.add("UID", uid)
    ev.add("DTSTAMP", now_utc())
    ev.add("CREATED", now_utc())
    set_text(ev, "SUMMARY", v["title"])
    set_text(ev, "LOCATION", v["location"])
    set_times(ev, v)
    cal.add_component(ev)
    cal.add_missing_timezones()
    write_ics(os.path.join(ROOT, cal_id, uid + ".ics"), cal)
    return {"uid": uid}


def current_form(ev):
    s, e = ev["DTSTART"].dt, ev.get("DTEND")
    all_day = not isinstance(s, dt.datetime)
    form = {"title": str(ev.get("SUMMARY", "")), "location": str(ev.get("LOCATION", "")),
            "allDay": all_day}
    if all_day:
        form["date"] = s.isoformat()
        form["start"], form["end"] = "09:00", "10:00"
    else:
        from zoneinfo import ZoneInfo
        tz = ZoneInfo(TZ)
        s = s.astimezone(tz) if s.tzinfo else s
        end = e.dt if e is not None else s + dt.timedelta(hours=1)
        end = end.astimezone(tz) if end.tzinfo else end
        form["date"] = s.date().isoformat()
        form["start"], form["end"] = s.strftime("%H:%M"), end.strftime("%H:%M")
    return form


def cmd_edit(args, stdin=sys.stdin):
    if len(args) not in (1, 2):
        raise Fail("usage: edit UID [CALENDAR]")
    with write_lock():
        out = _edit(args, stdin)
    start_sync()
    return out


def _edit(args, stdin):
    path, cal = editable(*args)
    form = read_form(stdin)
    ev = first_vevent(cal)
    merged = current_form(ev)
    merged.update({k: form[k] for k in ("title", "date", "start", "end", "allDay", "location")
                   if k in form})
    v = validate(merged)
    set_text(ev, "SUMMARY", v["title"])
    set_text(ev, "LOCATION", v["location"])
    set_times(ev, v)
    seq = int(ev.get("SEQUENCE", 0)) + 1
    for k in ("SEQUENCE", "LAST-MODIFIED", "DTSTAMP"):
        if k in ev:
            del ev[k]
    ev.add("SEQUENCE", seq)
    ev.add("LAST-MODIFIED", now_utc())
    ev.add("DTSTAMP", now_utc())
    cal.add_missing_timezones()
    write_ics(path, cal)
    return {"uid": args[0]}


def cmd_delete(args, stdin=None):
    if len(args) not in (1, 2):
        raise Fail("usage: delete UID [CALENDAR]")
    with write_lock():
        path, _cal = editable(*args)
        os.remove(path)
    start_sync()
    return {}


# ---------- sync ----------

VDIRSYNCER = os.environ.get("VDIRSYNCER") or "vdirsyncer"
NOTIFY = os.environ.get("CALENDAR_NOTIFY") or "notify-send"
AUTH_ERRORS = re.compile(r"invalid_grant|\b401\b|unauthori[sz]ed|invalid_client|"
                         r"token has been (expired|revoked)", re.I)


def snapshot():
    """{path: (sha256, bytes)} of every local .ics."""
    import hashlib
    snap = {}
    for cal in calendar_dirs():
        folder = os.path.join(ROOT, cal)
        for name in os.listdir(folder):
            if name.endswith(".ics"):
                path = os.path.join(folder, name)
                try:
                    with open(path, "rb") as f:
                        data = f.read()
                except OSError:
                    continue
                snap[path] = (hashlib.sha256(data).hexdigest(), data)
    return snap


def read_json(path, default):
    try:
        with open(path) as f:
            return json.load(f)
    except (OSError, ValueError):
        return default


def write_json(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".tmp"
    with open(tmp, "w") as f:
        json.dump(data, f, ensure_ascii=False)
    os.replace(tmp, path)


def now_local():
    return dt.datetime.now().astimezone().isoformat(timespec="seconds")


TOKEN = env_path("CALENDAR_TOKEN", "~/.local/share/vdirsyncer/google_token")
MAX_ROUNDS = 3


def cmd_sync(_args, stdin=None):
    """One sync at a time. A sync asked while one runs leaves sync.pending, and
    the running one goes round again, so a write is always pushed promptly."""
    import fcntl
    os.makedirs(STATE, exist_ok=True)
    pending = os.path.join(STATE, "sync.pending")
    lock = open(os.path.join(STATE, "sync.lock"), "w")
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        open(pending, "w").close()
        return {"skipped": True}
    for _ in range(MAX_ROUNDS):
        if os.path.exists(pending):
            os.remove(pending)
        sync_round()
        if not os.path.exists(pending):
            break
    return {}


def sync_round():
    last_path, status_path = os.path.join(STATE, "last.json"), os.path.join(STATE, "sync.json")
    status = read_json(status_path, {})
    if not os.path.exists(TOKEN):
        # never let the timer start an interactive authorisation
        status.update(lastError="not connected to Google", lastErrorAt=now_local(),
                      needsReconnect=True)
        status.setdefault("lastSuccess", None)
        write_json(status_path, status)
        raise Fail("sync failed: not connected to Google")
    last = read_json(last_path, None)
    before = snapshot()
    try:
        p = subprocess.run([VDIRSYNCER, "sync"], capture_output=True, text=True, timeout=600)
        code, output = p.returncode, (p.stdout + "\n" + p.stderr)
    except (OSError, subprocess.TimeoutExpired) as e:
        code, output = 1, str(e)
    after = snapshot()

    # Local edits since the previous sync that this sync replaced: keep a copy.
    copies = 0
    if last is not None:
        conflicts = os.path.join(os.path.dirname(ROOT), "conflicts")
        stamp = dt.datetime.now().strftime("%Y%m%d-%H%M%S")
        for path, (sha, data) in before.items():
            changed_locally = last.get(path) != sha
            replaced = path not in after or after[path][0] != sha
            if changed_locally and replaced:
                os.makedirs(conflicts, exist_ok=True)
                cal = os.path.basename(os.path.dirname(path))
                with open(os.path.join(conflicts, f"{stamp}-{cal}-{os.path.basename(path)}"), "wb") as f:
                    f.write(data)
                copies += 1
    if copies:
        status["conflicts"], status["conflictsAt"] = copies, now_local()
        msg = f"{copies} change{'s' if copies > 1 else ''} replaced by Google — copy kept"
        try:
            subprocess.run([NOTIFY, "Calendar", msg], timeout=10,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        except (OSError, subprocess.TimeoutExpired):
            pass

    if code == 0:
        status.update(lastSuccess=now_local(), lastError=None, needsReconnect=False)
        write_json(last_path, {path: sha for path, (sha, _d) in after.items()})
    else:
        lines = [l.strip() for l in output.splitlines() if l.strip()]
        status.update(lastError=(lines[-1] if lines else f"exit {code}")[:200],
                      lastErrorAt=now_local(),
                      needsReconnect=bool(AUTH_ERRORS.search(output)))
        status.setdefault("lastSuccess", None)
    write_json(status_path, status)
    if code != 0:
        raise Fail("sync failed: " + status["lastError"])


def cmd_status(_args, stdin=None):
    return read_json(os.path.join(STATE, "sync.json"), {})


def cmd_upcoming(args, stdin=None):
    """Events from today on, for the dashboard cards: events + their date."""
    if len(args) != 1 or not args[0].isdigit() or not 1 <= int(args[0]) <= 366:
        raise Fail("usage: upcoming DAYS")
    if not calendar_dirs():
        return []
    today = dt.date.today()
    conf, index, names = load_conf(), uid_index(), khal_names()
    out = []
    for i, day in enumerate(khal_days(today, int(args[0]))):
        evs = [to_event(r, conf, index, names) for r in day]
        evs.sort(key=lambda e: (not e["allDay"], e["start"] or "", e["title"].lower()))
        for e in evs:
            e["date"] = (today + dt.timedelta(i)).isoformat()
            out.append(e)
    return out


COMMANDS = {"calendars": cmd_calendars, "days": cmd_days, "events": cmd_events,
            "upcoming": cmd_upcoming,
            "add": cmd_add, "edit": cmd_edit, "delete": cmd_delete,
            "sync": cmd_sync, "status": cmd_status}


def main(argv):
    if not argv or argv[0] not in COMMANDS:
        print(json.dumps({"error": "usage: " + " | ".join(sorted(COMMANDS))}))
        return 1
    try:
        out = COMMANDS[argv[0]](argv[1:])
    except Fail as e:
        print(json.dumps({"error": str(e)}, ensure_ascii=False))
        return 1
    print(json.dumps(out, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
