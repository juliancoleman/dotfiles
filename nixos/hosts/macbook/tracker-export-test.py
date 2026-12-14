"""Checks for tracker-export.py, against a made-up vault and calendar in a temporary folder.

Run: nix shell nixpkgs#python3 -c python3 tracker-export-test.py
"""

import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).with_name("tracker-export.py")
SETTINGS = {
    "statuses": [
        {"name": "Backlog", "type": "backlog"},
        {"name": "Waiting for a date", "type": "unstarted"},
        {"name": "Doing", "type": "started"},
        {"name": "Done", "type": "completed"},
        {"name": "Canceled", "type": "canceled"},
    ]
}
AWKWARD = 'He said "no": the `fourth` bülb, 灯; it\'s_fine'
OLD = 1_000_000_000  # an mtime no run can produce, so a rewrite shows


def issue(**properties):
    body = properties.pop("body", "")
    return "---\n" + "".join(f"{key.replace('_', '-')}: {value}\n" for key, value in properties.items()) + "---\n" + body


def fields(path):
    """An event file as {property name: unescaped value}, the first of each name winning."""
    raw = path.read_bytes()
    for line in raw.split(b"\r\n"):
        assert len(line) <= 75, f"{path.name}: a line of {len(line)} octets"
    found = {}
    for line in raw.decode().replace("\r\n ", "").split("\r\n"):
        name, _, value = line.partition(":")
        value = value.replace("\\n", "\n").replace("\\,", ",").replace("\\;", ";").replace("\\\\", "\\")
        found.setdefault(name, value)
    return found


class Export(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        root = Path(self.temp.name)
        self.issues = root / "vault" / "Tracker" / "Issues"
        self.settings = root / "vault" / "data.json"
        self.storage = root / "storage"
        self.calendar = self.storage / "collection-root" / "julian" / "calendar"
        self.issues.mkdir(parents=True)
        self.calendar.mkdir(parents=True)
        (self.calendar / ".Radicale.props").write_text('{"tag": "VCALENDAR"}')
        self.settings.write_text(json.dumps(SETTINGS))

    def tearDown(self):
        self.temp.cleanup()

    def put(self, identifier, **properties):
        (self.issues / f"{identifier}.md").write_text(issue(**properties), encoding="utf-8")

    def run_export(self, settings=None):
        done = subprocess.run(
            [sys.executable, str(SCRIPT), "--issues", str(self.issues), "--settings", str(settings or self.settings),
             "--storage", str(self.storage), "--collection", "julian/calendar"],
            capture_output=True, text=True,
        )
        self.assertEqual(done.returncode, 0, done.stderr)
        return done.stdout

    def events(self):
        return sorted(path.name for path in self.calendar.glob("*.ics"))

    def event(self, identifier):
        return fields(self.calendar / f"tracker-{identifier}.ics")

    def test_due_date_gives_an_all_day_event(self):
        self.put("HOME-1", title="Fix the light", status="Doing", due="2026-12-20",
                 body="Bring the **ladder**.\n\n- [ ] ask [[People/Ann|Ann]]\n- see [the shop](https://example.org)\n")
        self.run_export()
        event = self.event("HOME-1")
        self.assertEqual(event["UID"], "tracker-HOME-1@tracker")
        self.assertEqual(event["DTSTART;VALUE=DATE"], "20261220")
        self.assertEqual(event["DTEND;VALUE=DATE"], "20261221")
        self.assertEqual(event["SUMMARY"], "Fix the light")
        self.assertEqual(event["DESCRIPTION"], "HOME-1 in Doing\nBring the ladder.\nask Ann\nsee the shop")
        self.assertEqual(event["TRIGGER"], "PT9H")

    def test_due_time_gives_a_timed_event_at_that_time(self):
        self.put("HOME-2", title="Call", status="Doing", due="2026-12-20", due_time="14:30")
        self.run_export()
        event = self.event("HOME-2")
        self.assertEqual(event["DTSTART"], "20261220T143000")
        self.assertEqual(event["DTEND"], "20261220T150000")
        self.assertEqual(event["TRIGGER"], "PT0M")

    def test_completed_and_canceled_give_none_and_remove_the_earlier_event(self):
        self.put("HOME-3", title="Was done", status="Doing", due="2026-12-20")
        self.put("HOME-4", title="Was dropped", status="Waiting for a date", due="2026-12-21")
        self.run_export()
        self.assertEqual(self.events(), ["tracker-HOME-3.ics", "tracker-HOME-4.ics"])
        self.put("HOME-3", title="Was done", status="Done", due="2026-12-20", completed="2026-12-15T08:02")
        # The status type decides, even where `completed` was never written.
        self.put("HOME-4", title="Was dropped", status="Canceled", due="2026-12-21")
        self.run_export()
        self.assertEqual(self.events(), [])

    def test_a_deleted_issue_gives_none_and_comes_back_when_restored(self):
        self.put("HOME-13", title="Deleted", status="Doing", due="2026-12-20")
        self.run_export()
        self.assertEqual(self.events(), ["tracker-HOME-13.ics"])
        self.put("HOME-13", title="Deleted", status="Doing", due="2026-12-20", deleted="2026-12-14T16:00")
        self.run_export()
        self.assertEqual(self.events(), [])
        self.put("HOME-13", title="Deleted", status="Doing", due="2026-12-20")
        self.run_export()
        self.assertEqual(self.events(), ["tracker-HOME-13.ics"])

    def test_without_settings_completed_decides(self):
        self.put("HOME-5", title="Closed", status="Done", due="2026-12-20", completed="2026-12-15T08:02")
        self.put("HOME-6", title="Open", status="Done", due="2026-12-20")
        self.put("HOME-7", title="Empty completed", status="Doing", due="2026-12-20", completed="")
        self.run_export(settings=self.settings.with_name("missing.json"))
        self.assertEqual(self.events(), ["tracker-HOME-6.ics", "tracker-HOME-7.ics"])

    def test_a_status_the_settings_do_not_name_falls_back_to_completed(self):
        self.put("HOME-8", title="Closed", status="Parked", due="2026-12-20", completed="2026-12-15T08:02")
        self.put("HOME-9", title="Open", status="Parked", due="2026-12-20")
        self.run_export()
        self.assertEqual(self.events(), ["tracker-HOME-9.ics"])

    def test_no_due_gives_none(self):
        self.put("HOME-10", title="Some day", status="Doing")
        self.put("HOME-11", title="Unset", status="Doing", due="", labels="\n  - due: 2026-12-20")
        (self.issues / "HOME-12.md").write_text("due: 2026-12-20\nNo properties here.\n")
        self.run_export()
        self.assertEqual(self.events(), [])

    def test_awkward_titles_survive(self):
        self.put("HOME-13", title=json.dumps(AWKWARD, ensure_ascii=False), status="Doing", due="2026-12-20")
        self.put("HOME-14", title="'" + AWKWARD.replace("'", "''") + "'", status="Doing", due="2026-12-20")
        self.put("HOME-15", title="Plain: with a colon — ünïcode " + "灯" * 40, status="Doing", due="2026-12-20")
        self.run_export()
        self.assertEqual(self.event("HOME-13")["SUMMARY"], AWKWARD)
        self.assertEqual(self.event("HOME-14")["SUMMARY"], AWKWARD)
        self.assertEqual(self.event("HOME-15")["SUMMARY"], "Plain: with a colon — ünïcode " + "灯" * 40)

    def test_a_title_of_yes_stays_text(self):
        self.put("HOME-16", title="yes", status="Doing", due="2026-12-20")
        self.run_export()
        self.assertEqual(self.event("HOME-16")["SUMMARY"], "yes")

    def test_only_its_own_files_are_touched(self):
        foreign = self.calendar / "dentist.ics"
        foreign.write_bytes(b"BEGIN:VCALENDAR\r\nEND:VCALENDAR\r\n")
        os.utime(foreign, (OLD, OLD))
        (self.calendar / "board-0123456789abcdef.ics").write_text("old")
        (self.calendar / "board-fedcba9876543210.ics").write_text("old")
        self.put("HOME-17", title="Stays", status="Doing", due="2026-12-20")
        self.run_export()
        self.assertEqual(self.events(), ["dentist.ics", "tracker-HOME-17.ics"])
        self.assertEqual(foreign.read_bytes(), b"BEGIN:VCALENDAR\r\nEND:VCALENDAR\r\n")
        self.assertEqual(foreign.stat().st_mtime, OLD)
        self.assertEqual(sorted(p.name for p in self.calendar.iterdir() if p.name.startswith(".")), [".Radicale.props"])

    def test_a_second_run_rewrites_nothing_and_a_change_rewrites_one(self):
        self.put("HOME-18", title="Same", status="Doing", due="2026-12-20")
        self.put("HOME-19", title="Moves", status="Doing", due="2026-12-20", due_time="9:05")
        self.run_export()
        before = {}
        for path in self.calendar.glob("tracker-*.ics"):
            # A stamp from another day, as a file from an earlier run would carry.
            path.write_bytes(path.read_bytes().replace(b"DTSTAMP:2", b"DTSTAMP:1"))
            os.utime(path, (OLD, OLD))
            before[path.name] = path.read_bytes()
        self.assertIn("(0 written, 0 removed)", self.run_export())
        for path in self.calendar.glob("tracker-*.ics"):
            self.assertEqual(path.read_bytes(), before[path.name])
            self.assertEqual(path.stat().st_mtime, OLD)
        self.put("HOME-19", title="Moves", status="Doing", due="2026-12-22", due_time="9:05")
        self.assertIn("(1 written, 0 removed)", self.run_export())
        self.assertEqual((self.calendar / "tracker-HOME-18.ics").stat().st_mtime, OLD)
        self.assertEqual(self.event("HOME-19")["DTSTART"], "20261222T090500")
        self.assertTrue(self.event("HOME-19")["DTSTAMP"].startswith("2"))

    def test_a_missing_issues_folder_leaves_the_calendar_alone(self):
        self.put("HOME-20", title="Stays", status="Doing", due="2026-12-20")
        self.run_export()
        (self.calendar / "board-0123456789abcdef.ics").write_text("old")
        kept = self.events()
        (self.issues / "HOME-20.md").unlink()
        self.issues.rmdir()
        self.assertIn("calendar left untouched", self.run_export())
        self.assertEqual(self.events(), kept)

    def test_an_impossible_date_or_time_gives_none(self):
        self.put("HOME-21", title="February", status="Doing", due="2026-02-31")
        self.put("HOME-22", title="Late", status="Doing", due="2026-12-20", due_time="25:00")
        self.run_export()
        self.assertEqual(self.events(), [])


if __name__ == "__main__":
    unittest.main(verbosity=2)
