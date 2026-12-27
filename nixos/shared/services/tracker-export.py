"""Put the dated open issues of the Obsidian tracker on a Radicale calendar.

One-way: the issue notes are the source of truth. An issue with a `due` date (and
optionally a `due-time`) becomes an event on that day; its description becomes the
event's notes. Moving the date moves the event; closing, deleting or undating the
issue removes it.

Rules:
- Only events this script wrote are ever touched: files named `tracker-*.ics`, and
  the `board-*.ics` it wrote when the tasks were cards on a board, which it removes.
- An issue is open unless the plugin's settings give its status the type `completed`
  or `canceled`. Without the settings, or for a status they do not name, an issue
  with `completed` set is closed. An issue with `deleted` set (Cairn's soft delete;
  the note stays) counts as gone.
- An event edited on a phone is put back as the issue has it on the next run.
"""

import argparse
import datetime
import fcntl
import json
import os
import re
import sys
from pathlib import Path

PREFIX = "tracker-"
# What this script wrote before the tracker existed.
OLD_PREFIX = "board-"
CLOSED = ("completed", "canceled")
PROPERTY = re.compile(r"^([A-Za-z0-9_-]+):[ \t]*(.*)$")
DAY = re.compile(r"^(\d{4})-(\d{2})-(\d{2})$")
TIME = re.compile(r"^(\d{1,2}):(\d{2})$")


def plain(text):
    """Markdown down to what a calendar can show."""
    text = re.sub(r"\[\[(?:[^\]|]*\|)?([^\]]*)\]\]", r"\1", text)  # [[note|label]] -> label
    text = re.sub(r"\[([^\]]*)\]\([^)]*\)", r"\1", text)  # [label](url) -> label
    text = re.sub(r"[*_`]", "", text)
    return re.sub(r"\s+", " ", text).strip()


def scalar(value):
    """A property's value as text. Never as YAML: that makes 14:30 a number and yes a boolean."""
    value = value.strip()
    if len(value) >= 2 and value[0] == value[-1] == '"':
        try:
            return str(json.loads(value))
        except ValueError:
            return value[1:-1]
    if len(value) >= 2 and value[0] == value[-1] == "'":
        return value[1:-1].replace("''", "'")
    return value


def note(text):
    """An issue note as (properties, description). Lists are not needed here and are left out."""
    lines = text.lstrip("\ufeff").splitlines()
    if not lines or lines[0].rstrip() != "---":
        return {}, text
    properties = {}
    for index, line in enumerate(lines[1:], start=1):
        if line.rstrip() == "---":
            return properties, "\n".join(lines[index + 1 :])
        found = PROPERTY.match(line)
        if found and scalar(found.group(2)):
            properties[found.group(1)] = scalar(found.group(2))
    return {}, text  # the properties never close: not a note to trust


def status_types(settings):
    """Status name -> type, empty when the settings are missing or cannot be read."""
    try:
        statuses = json.loads(settings.read_text(encoding="utf-8"))["statuses"]
        return {status["name"]: status["type"] for status in statuses}
    except (OSError, ValueError, KeyError, TypeError):
        return {}


def is_open(properties, types):
    if properties.get("deleted"):
        return False
    kind = types.get(properties.get("status", ""))
    if kind is None:
        return "completed" not in properties
    return kind not in CLOSED


def escape(value):
    return value.replace("\\", "\\\\").replace(";", "\\;").replace(",", "\\,").replace("\n", "\\n")


def fold(line):
    """RFC 5545: lines of at most 75 octets, continued with a leading space."""
    data = line.encode()
    if len(data) <= 75:
        return line
    parts, limit = [], 75
    while data:
        cut = min(limit, len(data))
        while cut < len(data) and (data[cut] & 0xC0) == 0x80:  # never split inside a character
            cut -= 1
        parts.append(data[:cut].decode())
        data, limit = data[cut:], 74
    return "\r\n ".join(parts)


def event(identifier, properties, body):
    """The issue as (file name, calendar text), or None when it carries no date."""
    found = DAY.match(properties.get("due", ""))
    if not found:
        return None
    # The title is a property, not markdown: its backticks and underscores are the title's own.
    summary = re.sub(r"\s+", " ", properties.get("title", "")).strip()
    if not summary:
        return None
    at = TIME.match(properties.get("due-time", ""))
    try:
        day = datetime.date(*map(int, found.groups()))
        clock = datetime.time(int(at.group(1)), int(at.group(2))) if at else None
    except ValueError:
        return None  # the 31st of February, or 25:00
    # Named after the identifier, which never changes, so editing the issue moves its one event.
    uid = PREFIX + identifier
    notes = [re.sub(r"^- (\[[ xX]\] )?", "", line.strip()) for line in body.splitlines()]
    first = f"{identifier} in {properties.get('status', '')}".rstrip()
    description = "\n".join([first.removesuffix(" in")] + [plain(line) for line in notes if plain(line)])
    lines = [
        "BEGIN:VCALENDAR",
        "VERSION:2.0",
        "PRODID:-//home//tracker-export//EN",
        "BEGIN:VEVENT",
        f"UID:{uid}@tracker",
        "DTSTAMP:STAMP",
    ]
    if clock:
        start = datetime.datetime.combine(day, clock)
        lines += [f"DTSTART:{start:%Y%m%dT%H%M%S}", f"DTEND:{start + datetime.timedelta(minutes=30):%Y%m%dT%H%M%S}"]
        remind = "PT0M"
    else:
        lines += [f"DTSTART;VALUE=DATE:{day:%Y%m%d}", f"DTEND;VALUE=DATE:{day + datetime.timedelta(days=1):%Y%m%d}"]
        remind = "PT9H"  # nine in the morning of the day
    lines += [
        f"SUMMARY:{escape(summary)}",
        f"DESCRIPTION:{escape(description)}",
        "CATEGORIES:Tracker",
        "TRANSP:TRANSPARENT",
        "BEGIN:VALARM",
        "ACTION:DISPLAY",
        f"DESCRIPTION:{escape(summary)}",
        f"TRIGGER:{remind}",
        "END:VALARM",
        "END:VEVENT",
        "END:VCALENDAR",
    ]
    return f"{uid}.ics", "".join(fold(line) + "\r\n" for line in lines)


def stampless(text):
    return re.sub(r"DTSTAMP:[^\r\n]*", "DTSTAMP:", text)


def mirror(collection, lock_path, wanted):
    written = removed = 0
    stamp = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    with open(lock_path, "a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)  # the lock Radicale itself takes around storage access
        for name, text in wanted.items():
            target = collection / name
            # The stamp says when the event last changed; an unchanged event keeps its old one.
            # Compared as bytes: reading as text would turn the calendar's CRLF line ends into LF.
            if target.exists() and stampless(target.read_bytes().decode()) == stampless(text):
                continue
            temp = collection / f".Radicale.tmp-{name}"
            temp.write_text(text.replace("DTSTAMP:STAMP", f"DTSTAMP:{stamp}"), newline="")
            os.replace(temp, target)
            written += 1
        for existing in collection.glob(f"{PREFIX}*.ics"):
            if existing.name not in wanted:
                existing.unlink()
                removed += 1
        for existing in collection.glob(f"{OLD_PREFIX}*.ics"):
            existing.unlink()
            removed += 1
    return written, removed


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--issues", type=Path, required=True, help="the folder of issue notes")
    parser.add_argument("--settings", type=Path, required=True, help="the tracker plugin's data.json; may be missing")
    parser.add_argument("--storage", type=Path, required=True, help="Radicale filesystem_folder")
    parser.add_argument("--collection", required=True, help="calendar path, e.g. julian/calendar")
    args = parser.parse_args()

    collection = args.storage / "collection-root" / args.collection
    if not args.issues.is_dir():
        # A missing folder is a vault that has not synced yet, not a wish to clear the calendar.
        print(f"{args.issues} is not there; calendar left untouched")
        return
    if not (collection / ".Radicale.props").is_file():
        sys.exit(f"{collection} is not a Radicale collection")
    types = status_types(args.settings)

    wanted, dated, skipped = {}, 0, 0
    for path in sorted(args.issues.glob("*.md")):
        if not path.is_file():
            continue
        properties, body = note(path.read_text(encoding="utf-8", errors="replace"))
        made = event(path.stem, properties, body)
        if not made:
            continue
        dated += 1
        if not is_open(properties, types):
            skipped += 1
            continue
        wanted[made[0]] = made[1]
    written, removed = mirror(collection, args.storage / ".Radicale.lock", wanted)
    print(f"{dated} dated issues, {skipped} closed: {len(wanted)} on the calendar ({written} written, {removed} removed)")


if __name__ == "__main__":
    main()
