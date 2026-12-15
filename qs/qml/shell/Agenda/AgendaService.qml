pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import ".."
import "../Common"
import "issues.js" as Issues

// What the calendar lists beside the month: the events of a CalDAV calendar and the issues of an Obsidian
// tracker folder. Each is off until the config names it (`agenda.calendar` with `agenda.user`,
// `agenda.tracker`).
//
// Events come from one REPORT for last month through the next twelve, asked with `expand`, so the server
// works out the repeats and the shell never reads a recurrence rule. curl reads the password from
// `calendar.key` beside the config file, so it is never in this process or on a command line. The last
// answer is kept on disk and shown until the server answers again: a server that is asleep empties nothing.
//
// Tasks are the tracker's issues, one note each in `<tracker>/Issues`: those whose status is one of
// `agenda.lanes`, and those done, with the day they were done on (`issues.js` reads them, and the tracker's
// settings for which statuses are done). A `FileView` reads and watches one file, and a folder of some
// hundred notes would need one each and something to list them, so the notes are read by one `grep` that
// prints only the lines the agenda uses, a few milliseconds for all of them. `gio monitor` (inotify
// underneath, from the glib already on the shell's PATH) says when: it prints a line whenever a note is
// added, changed, renamed or removed, and notices a folder that appears only later, so nothing is polled.
// The settings are not watched: they are read again with the notes, and as the calendar opens.
Singleton {
    id: root

    readonly property string calendarUrl: ClockConfig.agendaCalendar
    readonly property string user: ClockConfig.agendaUser
    readonly property var lanes: ClockConfig.agendaLanes
    readonly property bool hasCalendar: calendarUrl !== "" && user !== ""
    readonly property string issuesFolder: ClockConfig.agendaTracker === "" ? ""
        : ClockConfig.agendaTracker.replace(/^~(?=\/)/, Quickshell.env("HOME") || "") + "/Issues"
    readonly property bool hasTracker: issuesFolder !== ""
    readonly property bool enabled: hasCalendar || hasTracker
    readonly property string keyFile: ClockConfig.path.slice(0, ClockConfig.path.lastIndexOf("/") + 1) + "calendar.key"
    readonly property int requestTimeout: 10
    // Asked again when the calendar opens, if the last answer is older than this (ms), and on a timer.
    readonly property int freshFor: 60000
    readonly property int every: 600000
    // A day an event covers is listed at most this many days on, however long the event claims to be.
    readonly property int longestEvent: 400

    // "2026-12-05" → that day's events in reading order: [{ title, allDay, start, end }], times in ms.
    property var days: ({})
    // The issues in the chosen statuses, as `Issues.issues` gives them: [{ key, title, lane }] in order.
    property var tasks: []
    // The issues done, latest first: [{ key, title, at (ms), day ("2026-12-14") }].
    property var done: []
    property bool reading: false
    // A note changed, or the config did, while the notes were being read: what was read is not shown.
    property bool stale: false
    property real askedAt: 0
    property bool asking: false
    property bool storeLoaded: false
    // The answer kept on disk, as read at start: { calendar, events }.
    property var kept: null

    onCalendarUrlChanged: reset()
    onUserChanged: reset()
    onLanesChanged: readIssues()
    onIssuesFolderChanged: watch()
    Component.onCompleted: watch()

    function key(date) {
        const pad = n => (n < 10 ? "0" : "") + n
        return date.getFullYear() + "-" + pad(date.getMonth() + 1) + "-" + pad(date.getDate())
    }

    // Called as the calendar opens.
    function wake() {
        if (hasTracker)
            readIssues()
        if (Date.now() - askedAt > freshFor)
            refresh()
    }

    function reset() {
        days = ({})
        askedAt = 0
        restore()
        refresh()
    }

    // Until the server has answered, the answer kept from last time stands in, if it is this calendar's.
    function restore() {
        if (kept && kept.calendar === calendarUrl && Array.isArray(kept.events) && Object.keys(days).length === 0)
            file(kept.events)
    }

    function refresh() {
        if (!hasCalendar || asking)
            return
        asking = true
        askedAt = Date.now()
        const now = new Date()
        const from = new Date(now.getFullYear(), now.getMonth() - 1, 1)
        const to = new Date(now.getFullYear(), now.getMonth() + 13, 1)
        const stamp = date => date.toISOString().replace(/[-:]|\.\d+/g, "")
        const range = 'start="' + stamp(from) + '" end="' + stamp(to) + '"'
        const body = '<?xml version="1.0" encoding="utf-8"?>'
            + '<C:calendar-query xmlns:D="DAV:" xmlns:C="urn:ietf:params:xml:ns:caldav">'
            + '<D:prop><C:calendar-data><C:expand ' + range + '/></C:calendar-data></D:prop>'
            + '<C:filter><C:comp-filter name="VCALENDAR"><C:comp-filter name="VEVENT">'
            + '<C:time-range ' + range + '/></C:comp-filter></C:comp-filter></C:filter>'
            + '</C:calendar-query>'
        run(["curl", "-sf", "--max-time", String(requestTimeout), "--variable", "key@" + keyFile,
             "--expand-user", user + ":{{key:trim}}", "-X", "REPORT", "-H", "Depth: 1",
             "-H", "Content-Type: application/xml; charset=utf-8", "-d", body, calendarUrl],
            function (text) {
                // curl -f prints nothing when the request failed; what is shown stays as it is, and the
                // next time the calendar opens it asks again.
                if (text.indexOf("multistatus") < 0) {
                    root.asking = false
                    root.askedAt = 0
                    return
                }
                root.settle(root.parse(text))
            })
    }

    function unescapeXml(text) {
        return text.replace(/&#(x?)([0-9a-fA-F]+);/g, (whole, hex, code) => String.fromCharCode(parseInt(code, hex ? 16 : 10)))
            .replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&quot;/g, '"').replace(/&apos;/g, "'")
            .replace(/&amp;/g, "&")
    }

    // A date or date-time property as { at (ms), allDay, zone, wall }. A time written in a named zone is
    // read as this machine's wall clock until `settle` has asked `date` what it really is.
    function moment(field) {
        const parts = /^(\d{4})(\d{2})(\d{2})(?:T(\d{2})(\d{2})(\d{2})(Z?))?$/.exec(field.value.trim())
        if (!parts)
            return null
        const year = Number(parts[1]), month = Number(parts[2]) - 1, day = Number(parts[3])
        if (parts[4] === undefined)
            return { at: new Date(year, month, day).getTime(), allDay: true, zone: "", wall: "" }
        const hour = Number(parts[4]), minute = Number(parts[5]), second = Number(parts[6])
        if (parts[7] === "Z")
            return { at: Date.UTC(year, month, day, hour, minute, second), allDay: false, zone: "", wall: "" }
        const zone = field.params.TZID || ""
        return {
            at: new Date(year, month, day, hour, minute, second).getTime(),
            allDay: false,
            zone: /^[A-Za-z0-9_+\/-]+$/.test(zone) ? zone : "",
            wall: parts[1] + "-" + parts[2] + "-" + parts[3] + " " + parts[4] + ":" + parts[5] + ":" + parts[6]
        }
    }

    // "P1DT2H30M" in ms; 0 for anything else.
    function duration(text) {
        const parts = /^P(?:(\d+)W)?(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?)?$/.exec(text.trim())
        if (!parts)
            return 0
        const n = at => Number(parts[at] || 0)
        return ((((n(1) * 7 + n(2)) * 24 + n(3)) * 60 + n(4)) * 60 + n(5)) * 1000
    }

    // The events in a REPORT's answer: [{ title, allDay, start, end }], start and end as `moment`s.
    function parse(text) {
        const plain = unescapeXml(text).replace(/\r\n?/g, "\n").replace(/\n[ \t]/g, "")
        const found = []
        for (const block of plain.match(/BEGIN:VEVENT\n[\s\S]*?\nEND:VEVENT/g) || []) {
            const fields = {}
            // A reminder inside the event has a DESCRIPTION and a TRIGGER of its own.
            for (const line of block.replace(/BEGIN:VALARM\n[\s\S]*?END:VALARM\n?/g, "").split("\n")) {
                const colon = line.indexOf(":")
                if (colon < 0)
                    continue
                const head = line.slice(0, colon).split(";")
                const name = head[0].toUpperCase()
                if (fields[name])
                    continue
                const params = {}
                for (const param of head.slice(1)) {
                    const equals = param.indexOf("=")
                    if (equals > 0)
                        params[param.slice(0, equals).toUpperCase()] = param.slice(equals + 1).replace(/^"|"$/g, "")
                }
                fields[name] = { value: line.slice(colon + 1), params: params }
            }
            const start = fields.DTSTART ? moment(fields.DTSTART) : null
            if (!start || fields.STATUS && fields.STATUS.value.trim().toUpperCase() === "CANCELLED")
                continue
            let end = fields.DTEND ? moment(fields.DTEND) : null
            if (!end) {
                const length = fields.DURATION ? duration(fields.DURATION.value) : start.allDay ? 86400000 : 0
                end = { at: start.at + length, allDay: start.allDay, zone: "", wall: "" }
            }
            const title = fields.SUMMARY
                ? fields.SUMMARY.value.replace(/\\n/gi, " ").replace(/\\([\\;,])/g, "$1").trim() : ""
            found.push({ title: title, allDay: start.allDay, start: start, end: end })
        }
        return found
    }

    // Times written in a named zone are turned into real moments by `date`, which knows the zones; every
    // other time already is one. Then the events are filed under the days they cover.
    function settle(found) {
        const question = point => 'TZ="' + point.zone + '" ' + point.wall
        const points = []
        for (const event of found) {
            for (const point of [event.start, event.end]) {
                if (point.zone !== "")
                    points.push(point)
            }
        }
        const asked = points.map(question).filter((text, at, all) => all.indexOf(text) === at)
        if (asked.length === 0) {
            publish(found)
            return
        }
        run(["sh", "-c", 'for when; do date -d "$when" +%s 2>/dev/null || echo unknown; done', "sh"].concat(asked),
            function (text) {
                const answers = text.split("\n")
                for (const point of points) {
                    const answer = answers[asked.indexOf(question(point))]
                    const seconds = /^-?\d+$/.test(answer || "") ? Number(answer) : NaN
                    if (isFinite(seconds))
                        point.at = seconds * 1000
                }
                root.publish(found)
            })
    }

    function publish(found) {
        const flat = found.map(event => ({ title: event.title, allDay: event.allDay,
                                           start: event.start.at, end: Math.max(event.start.at, event.end.at) }))
        file(flat)
        asking = false
        if (storeLoaded)
            store.setText(JSON.stringify({ calendar: calendarUrl, events: flat }))
    }

    // An event is listed on every day it touches: a whole-day one on each of its days, a timed one from
    // the day it starts to the day it ends, not counting a day it ends on at midnight.
    function file(flat) {
        const next = {}
        for (const event of flat) {
            const first = new Date(event.start)
            const last = new Date(event.end > event.start ? event.end - 1 : event.end)
            let day = new Date(first.getFullYear(), first.getMonth(), first.getDate())
            for (let count = 0; day.getTime() <= last.getTime() && count < longestEvent; ++count) {
                const name = key(day)
                if (!next[name])
                    next[name] = []
                next[name].push(event)
                day = new Date(day.getFullYear(), day.getMonth(), day.getDate() + 1)
            }
        }
        for (const name in next) {
            next[name].sort((a, b) => a.allDay !== b.allDay ? (a.allDay ? -1 : 1)
                : a.start !== b.start ? a.start - b.start : a.title.localeCompare(b.title))
        }
        days = next
    }

    function readIssues() {
        if (reading) {
            stale = true
            return
        }
        // Asked of the folder, not of `hasTracker`: this also runs as the folder changes, before what is
        // bound to it has followed.
        if (issuesFolder === "") {
            if (tasks.length > 0)
                tasks = []
            if (done.length > 0)
                done = []
            return
        }
        reading = true
        stale = false
        run(Issues.command(issuesFolder), function (text) {
            root.reading = false
            if (root.stale) {
                root.readIssues()
                return
            }
            // Each list is drawn again only when it differs: most changes in the folder are not to it.
            const found = Issues.issues(text, root.lanes)
            if (JSON.stringify(found.open) !== JSON.stringify(root.tasks))
                root.tasks = found.open
            if (JSON.stringify(found.done) !== JSON.stringify(root.done))
                root.done = found.done
        })
    }

    // Watches the folder the config names now. The watcher in place is ended and the next one starts from
    // `again`, as it does when one ends by itself.
    function watch() {
        watcher.running = false
        again.restart()
        readIssues()
    }

    // `done` gets everything the command printed.
    function run(command, done) {
        const process = runner.createObject(root, { command: command })
        process.finished.connect(function (text) {
            process.destroy()
            done(text)
        })
        process.running = true
    }

    Timer {
        interval: root.every
        repeat: true
        running: root.hasCalendar
        triggeredOnStart: true
        onTriggered: root.refresh()
    }

    // The watch on the issues' folder. Once it is in place the notes are read again, for what changed
    // between the last reading and then. setpriv ends it with the shell, as in Status/Session.
    Process {
        id: watcher
        command: ["setpriv", "--pdeathsig", "TERM", "gio", "monitor", "-d", root.issuesFolder]
        stdout: SplitParser {
            onRead: gather.start()
        }
        onStarted: root.readIssues()
        onExited: code => {
            // `watch` has `again` running before it ends a watcher; one that ended by itself is worth a line.
            if (!again.running)
                console.warn("qs agenda: the watch on", root.issuesFolder, "ended, exit", code)
            again.restart()
        }
    }

    Timer {
        id: again
        interval: 2000
        onTriggered: watcher.running = root.hasTracker
    }

    // One change to a note is several lines from gio, and a sync is many notes: what arrives within this
    // time is one reading. Started, not restarted, so a long run of changes cannot put the reading off.
    Timer {
        id: gather
        interval: 200
        onTriggered: root.readIssues()
    }

    // The last answer, for the time before the server has answered and while it cannot.
    FileView {
        id: store
        path: (Quickshell.env("XDG_CACHE_HOME") || Quickshell.env("HOME") + "/.cache") + "/qs-agenda.json"
        printErrors: false
        atomicWrites: true
        onLoaded: {
            root.storeLoaded = true
            try {
                root.kept = JSON.parse(text())
            } catch (problem) {
                root.kept = null
            }
            root.restore()
        }
        onLoadFailed: root.storeLoaded = true
    }

    Component {
        id: runner

        Process {
            id: process
            signal finished(string text)
            stdout: StdioCollector {
                onStreamFinished: process.finished(text)
            }
        }
    }
}
