.pragma library

// The issues of an Obsidian tracker folder, as the agenda's tasks. An issue is one note in
// `<tracker>/Issues`, named by its identifier (`HOME-12.md`), with its properties between two `---` lines
// at the top. The properties are read line by line, as the tracker's FORMAT.md describes for readers
// without a YAML library: `key: value` at the margin, the value plain to the end of the line, in double
// quotes with JSON's escapes, or in single quotes with `''` for a quote. Values are text; nothing here
// guesses a type, so a title of `yes` or `14:30` stays what was written.

// The properties the agenda reads. `deleted` is Cairn's soft delete: the note stays, and is no task.
var read = ["title", "status", "order", "deleted"]

// The command whose output `tasks` reads: every line of every note in `folder` that opens or closes the
// properties or sets one of `read`, as grep prints them, `HOME-12.md:2:title: Fix the light`. The line
// number tells a `---` on the first line from one further down. `-a` keeps a note with stray bytes a
// text; the shell is there for the glob, which leaves out hidden files (a sync's unfinished copies).
function command(folder) {
    return ["sh", "-c", 'cd "$1" 2>/dev/null && exec grep -asHnE "$2" -- *.md', "sh", folder,
            "^(---[[:space:]]*$|(" + read.join("|") + "):)"]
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

// The titles of the issues whose status is one of `lanes`, in the order of `lanes`, then by `order`
// (absent counts as 0), then by the number in the identifier. `listing` is what `command` printed. A note
// that is not named as an issue, has no closed block of properties at its top, has no title, or is
// deleted is left out.
function tasks(listing, lanes) {
    const notes = []
    let note = null
    // A note may have been written with Windows line ends.
    for (const row of listing.split(/\r?\n/)) {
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
    const issues = []
    for (const found of notes) {
        const identifier = /^.+-(\d+)\.md$/.exec(found.name)
        const title = (found.values.title || "").trim()
        const status = found.values.status || ""
        const lane = status === "" ? -1 : lanes.indexOf(status)
        if (!identifier || !found.whole || title === "" || lane < 0 || (found.values.deleted || "").trim() !== "")
            continue
        const order = Number(found.values.order || 0)
        issues.push({ title: title, lane: lane, order: isFinite(order) ? order : 0,
                      number: Number(identifier[1]), name: found.name })
    }
    issues.sort((a, b) => a.lane - b.lane || a.order - b.order || a.number - b.number
        || (a.name < b.name ? -1 : a.name > b.name ? 1 : 0))
    return issues.map(issue => plain(issue.title))
}
