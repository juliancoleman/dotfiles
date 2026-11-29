"""Put the dated cards of an Obsidian Kanban board on a Radicale calendar.

One-way: the board is the source of truth. A card whose first line carries a date,
`@{2026-12-05}` (and optionally a time, `@@{14:30}`), becomes an event on that day;
the lines indented under it become the event's notes. Moving the date moves the
event; finishing, deleting or undating the card removes it.

Rules:
- Only events this script wrote are ever touched: files named `board-*.ics`.
- Cards that are ticked, or that sit in a lane marked complete or in the archive,
  are not exported.
- An event edited on a phone is put back as the board has it on the next run.
"""

import argparse
import datetime
import fcntl
import hashlib
import os
import re
import sys
from pathlib import Path

PREFIX = "board-"
# The Kanban plugin writes `@{date}`, or `@[[date]]` when dates link to daily notes.
DATE = re.compile(r"@(?:\{|\[\[)(\d{4})-(\d{2})-(\d{2})(?:\}|\]\])")
TIME = re.compile(r"@@\{(\d{1,2}):(\d{2})\}")
CARD = re.compile(r"^- \[(?P<mark>[ xX])\] (?P<title>.*)$")
LANE = re.compile(r"^## +(?P<name>.+?)\s*$")


def plain(text):
    """Markdown down to what a calendar can show."""
    text = re.sub(r"\[\[(?:[^\]|]*\|)?([^\]]*)\]\]", r"\1", text)  # [[note|label]] -> label
    text = re.sub(r"\[([^\]]*)\]\([^)]*\)", r"\1", text)  # [label](url) -> label
    text = re.sub(r"[*_`]", "", text)
    return re.sub(r"\s+", " ", text).strip()


def cards(text):
    """Yield (lane, complete, ticked, title, notes) for every card on the board."""
    lane, complete, archive = "", False, False
    current = None
    for line in text.splitlines():
        if line.startswith("%% kanban:settings"):
            break
        if line.strip() == "***":  # everything below is the archive
            archive = True
            continue
        heading = LANE.match(line)
        if heading:
            if current:
                yield current
                current = None
            lane, complete = heading.group("name"), archive
            continue
        if line.strip() == "**Complete**":
            complete = True
            continue
        card = CARD.match(line)
        if card:
            if current:
                yield current
            current = (lane, complete, card.group("mark") != " ", card.group("title"), [])
        elif current and line[:1] in ("\t", " ") and line.strip():
            current[4].append(line.strip())
    if current:
        yield current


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


def event(lane, title, notes):
    """The card as (file name, calendar text), or None when it carries no date."""
    found = DATE.search(title)
    if not found:
        return None
    day = datetime.date(*map(int, found.groups()))
    at = TIME.search(title)
    summary = plain(TIME.sub("", DATE.sub("", title)))
    if not summary:
        return None
    # Named after the card's words, so changing its date moves the event instead of making a second one.
    uid = PREFIX + hashlib.sha1(summary.encode()).hexdigest()[:16]
    notes = [re.sub(r"^- (\[[ xX]\] )?", "", note) for note in notes]
    description = "\n".join([f"From the board ({lane})"] + [plain(note) for note in notes if plain(note)])
    lines = [
        "BEGIN:VCALENDAR",
        "VERSION:2.0",
        "PRODID:-//home//board-export//EN",
        "BEGIN:VEVENT",
        f"UID:{uid}@board",
        "DTSTAMP:STAMP",
    ]
    if at:
        start = datetime.datetime.combine(day, datetime.time(int(at.group(1)), int(at.group(2))))
        lines += [f"DTSTART:{start:%Y%m%dT%H%M%S}", f"DTEND:{start + datetime.timedelta(minutes=30):%Y%m%dT%H%M%S}"]
        remind = "PT0M"
    else:
        lines += [f"DTSTART;VALUE=DATE:{day:%Y%m%d}", f"DTEND;VALUE=DATE:{day + datetime.timedelta(days=1):%Y%m%d}"]
        remind = "PT9H"  # nine in the morning of the day
    lines += [
        f"SUMMARY:{escape(summary)}",
        f"DESCRIPTION:{escape(description)}",
        "CATEGORIES:Board",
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
    return written, removed


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--board", type=Path, required=True, help="the board note")
    parser.add_argument("--storage", type=Path, required=True, help="Radicale filesystem_folder")
    parser.add_argument("--collection", required=True, help="calendar path, e.g. julian/calendar")
    args = parser.parse_args()

    collection = args.storage / "collection-root" / args.collection
    if not args.board.is_file():
        # A missing note is a vault that has not synced yet, not a wish to clear the calendar.
        print(f"{args.board} is not there; calendar left untouched")
        return
    if not (collection / ".Radicale.props").is_file():
        sys.exit(f"{collection} is not a Radicale collection")
    text = args.board.read_text(encoding="utf-8")
    if "kanban-plugin" not in text:
        sys.exit(f"{args.board} is not a Kanban board; calendar left untouched")

    wanted, dated, skipped = {}, 0, 0
    for lane, complete, ticked, title, notes in cards(text):
        made = event(lane, title, notes)
        if not made:
            continue
        dated += 1
        if complete or ticked:
            skipped += 1
            continue
        wanted[made[0]] = made[1]
    written, removed = mirror(collection, args.storage / ".Radicale.lock", wanted)
    print(f"{dated} dated cards, {skipped} finished: {len(wanted)} on the calendar ({written} written, {removed} removed)")


if __name__ == "__main__":
    main()
