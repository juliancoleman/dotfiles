.pragma library

// The issues of an Obsidian tracker folder, as the agenda's tasks. An issue is one note in
// `<tracker>/Issues`, named by its identifier (`HOME-12.md`), with its properties between two `---` lines
// at the top. The properties are read line by line, as the tracker's FORMAT.md describes for readers
// without a YAML library: `key: value` at the margin, the value plain to the end of the line, in double
// quotes with JSON's escapes, or in single quotes with `''` for a quote. Values are text; nothing here
// guesses a type, so a title of `yes` or `14:30` stays what was written.

// The properties the agenda reads. `deleted` is Cairn's soft delete: the note stays, and is no task.
var read = ["title", "status", "order", "completed", "deleted"]

// The line `command` prints between the notes' lines and the tracker's settings. No line of grep's can be
// it, since grep starts each with the note's name.
var settingsMark = "@settings"

// The command whose output `issues` reads: every line of every note in `folder` that opens or closes the
// properties or sets one of `read`, as grep prints them, `HOME-12.md:2:title: Fix the light`. The line
// number tells a `---` on the first line from one further down. `-a` keeps a note with stray bytes a
// text; the shell is there for the glob, which leaves out hidden files (a sync's unfinished copies).
// Then `settingsMark` and Cairn's settings, from the vault holding the folder: the nearest folder above it
// with an `.obsidian`, as Obsidian itself has it. The settings say which statuses are done.
function command(folder) {
    return ["sh", "-c", 'cd "$1" 2>/dev/null || exit 0\n'
            + 'grep -asHnE "$2" -- *.md\n'
            + 'd=$1\n'
            + 'while [ "${d%/*}" != "$d" ] && d=${d%/*} && [ -n "$d" ]; do\n'
            + '  [ -d "$d/.obsidian" ] || continue\n'
            + '  echo "$3"; cat -- "$d/.obsidian/plugins/cairn-tracker/data.json" 2>/dev/null; break\n'
            + 'done',
            "sh", folder, "^(---[[:space:]]*$|(" + read.join("|") + "):)", settingsMark]
}

// A property's value as text. A value in brackets is a list, which none of `read` can be.
function scalar(written) {
    const text = written.trim()
    const quote = text.charAt(0)
    if (text.length >= 2 && (quote === '"' || quote === "'") && text.charAt(text.length - 1) === quote) {
        const inner = text.slice(1, -1)
        if (quote === "'")
            return inner.replace(/''/g, "'")
        try {
            return JSON.parse(text)
        } catch (problem) {
            // An escape JSON does not have: shown as written rather than not at all.
            return inner
        }
    }
    return /^\[.*\]$/.test(text) ? "" : text
}

// A title is markdown (the tracker draws it so); the task list is plain text. Links keep their label,
// and the marks for emphasis and code go.
function plain(text) {
    return text.replace(/\[\[(?:[^\]|]*\|)?([^\]]*)\]\]/g, "$1").replace(/\[([^\]]*)\]\([^)]*\)/g, "$1")
        .replace(/[*_`]|==/g, "").replace(/\s+/g, " ").trim()
}

// The type of each status the settings name, by its name; null when the settings cannot be read.
function statusTypes(json) {
    let settings = null
    try {
        settings = JSON.parse(json)
    } catch (problem) {
        return null
    }
    if (!settings || !Array.isArray(settings.statuses))
        return null
    const types = {}
    for (const status of settings.statuses) {
        if (status && typeof status.name === "string" && typeof status.type === "string")
            types[status.name] = status.type
    }
    return types
}

// `completed`, `YYYY-MM-DDTHH:MM` or a day alone, in local time: { at (ms), day ("2026-12-14") }, or null.
// A day alone is its first moment, so it sorts after that day's timed ones.
function completion(text) {
    const parts = /^(\d{4})-(\d{2})-(\d{2})(?:[T ](\d{2}):(\d{2}))?/.exec(text.trim())
    if (!parts)
        return null
    const at = new Date(Number(parts[1]), Number(parts[2]) - 1, Number(parts[3]),
                        Number(parts[4] || 0), Number(parts[5] || 0)).getTime()
    return isFinite(at) ? { at: at, day: parts[1] + "-" + parts[2] + "-" + parts[3] } : null
}

// What the agenda lists, from what `command` printed: `open`, the issues whose status is one of `lanes`, in
// the order of `lanes`, then by `order` (absent counts as 0), then by the number in the identifier, as
// [{ key, title, lane }]; and `done`, every other issue that is done, latest first and by number within a
// moment, as [{ key, title, at, day }]. An issue is done when its status's type is `completed`; without
// the settings, or for a status they do not name, when it has `completed` at all, as FORMAT.md allows.
// Either way it must say when, in `completed`. `key` is the note's name, which never changes. A note that
// is not named as an issue, has no closed block of properties at its top, has no title, or is deleted is
// left out.
function issues(listing, lanes) {
    const lines = listing.split(/\r?\n/)
    const mark = lines.indexOf(settingsMark)
    const types = mark < 0 ? null : statusTypes(lines.slice(mark + 1).join("\n"))
    const notes = []
    let note = null
    // A note may have been written with Windows line ends.
    for (const row of mark < 0 ? lines : lines.slice(0, mark)) {
        // The first `.md:<n>:` ends the name, so a title that holds such text stays whole.
        const parts = /^(.*?\.md):(\d+):(.*)$/.exec(row)
        if (!parts)
            continue
        const line = parts[3].replace(/\s+$/, "")
        if (!note || note.name !== parts[1]) {
            note = { name: parts[1], open: parts[2] === "1" && line === "---", whole: false, values: {} }
            notes.push(note)
            continue
        }
        if (!note.open)
            continue
        if (line === "---") {
            note.open = false
            note.whole = true
            continue
        }
        const property = /^([A-Za-z0-9_-]+):(?:[ \t]+(.*))?$/.exec(line)
        if (property && read.indexOf(property[1]) >= 0 && note.values[property[1]] === undefined)
            note.values[property[1]] = scalar(property[2] || "")
    }
    const open = []
    const done = []
    for (const found of notes) {
        const identifier = /^.+-(\d+)\.md$/.exec(found.name)
        const title = (found.values.title || "").trim()
        if (!identifier || !found.whole || title === "" || (found.values.deleted || "").trim() !== "")
            continue
        const status = found.values.status || ""
        const lane = status === "" ? -1 : lanes.indexOf(status)
        const number = Number(identifier[1])
        if (lane >= 0) {
            const order = Number(found.values.order || 0)
            open.push({ key: found.name, title: plain(title), lane: lane, order: isFinite(order) ? order : 0,
                        number: number })
            continue
        }
        const completed = (found.values.completed || "").trim()
        const type = types && types[status] !== undefined ? types[status] : null
        const when = completion(completed)
        if (when && (type === null ? completed !== "" : type === "completed"))
            done.push({ key: found.name, title: plain(title), at: when.at, day: when.day, number: number })
    }
    const byName = (a, b) => a.key < b.key ? -1 : a.key > b.key ? 1 : 0
    open.sort((a, b) => a.lane - b.lane || a.order - b.order || a.number - b.number || byName(a, b))
    done.sort((a, b) => b.at - a.at || a.number - b.number || byName(a, b))
    return {
        open: open.map(issue => ({ key: issue.key, title: issue.title, lane: lanes[issue.lane] })),
        done: done.map(issue => ({ key: issue.key, title: issue.title, at: issue.at, day: issue.day }))
    }
}
