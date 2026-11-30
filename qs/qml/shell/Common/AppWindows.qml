pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Brings an app's window forward. The compositor lets nobody but itself move the focus, and a window rule
// may send a new window to a workspace that is not the one in view; so an app handed a link, asked to show
// a conversation, or started to open a file stays out of sight unless niri is told to go to it.
Singleton {
    id: root

    // What is being looked for: { wanted, known, looks, fresh, existing }.
    property var jobs: []
    // How often niri is asked while a window is awaited, and for how many looks: about six seconds, the
    // slow side of an app starting cold.
    readonly property int every: 150
    readonly property int patience: 40
    // Segments too common to tell one app from another: "org.telegram.desktop".
    readonly property var plain: ["desktop", "app", "application", "client"]

    // What a desktop entry's app may call itself to the compositor: its id, the class it declares, the
    // program it runs.
    function namesFor(entry) {
        if (!entry)
            return []
        const program = entry.command.length > 0 ? String(entry.command[0]) : ""
        return [entry.id, entry.startupClass, program.slice(program.lastIndexOf("/") + 1)]
    }

    // Goes to the window of that app that was used last; does nothing when it has none.
    function raise(names) {
        add(names, { looks: 1, fresh: false, existing: true })
    }

    // After starting or handing something to an app: goes to the window it opens for it, wherever a
    // window rule puts that; `existing` goes to the one it already has meanwhile (an app that takes the
    // request into its running window opens no other).
    function follow(names, existing) {
        add(names, { looks: patience, fresh: true, existing: existing })
    }

    function add(names, job) {
        job.wanted = names.map(name => String(name || "").toLowerCase().replace(/\.desktop$/, ""))
            .filter(name => name !== "")
        if (job.wanted.length === 0)
            return
        job.known = null
        jobs = jobs.concat([job])
        if (!windows.running)
            windows.running = true
    }

    // "md.obsidian.Obsidian" is "obsidian" on screen, and "ghostty" is "com.mitchellh.ghostty": names
    // agree whole, or by the last part of a dotted one.
    function agrees(appId, wanted) {
        const id = String(appId || "").toLowerCase()
        const last = name => name.slice(name.lastIndexOf(".") + 1)
        const tail = last(id)
        return wanted.some(name => name === id
            || !plain.includes(tail) && tail === name
            || !plain.includes(last(name)) && (last(name) === id || last(name) === tail))
    }

    function used(window) {
        const at = window.focus_timestamp
        return at ? at.secs + at.nanos / 1e9 : 0
    }

    function focus(window) {
        if (!window.is_focused)
            Quickshell.execDetached(["niri", "msg", "action", "focus-window", "--id", String(window.id)])
    }

    // One look at niri's windows for every job; returns the jobs still waiting.
    function look(list) {
        const waiting = []
        for (const job of jobs) {
            const mine = list.filter(window => agrees(window.app_id, job.wanted))
            if (job.known === null) {
                job.known = list.map(window => window.id)
                if (job.existing && mine.length > 0)
                    focus(mine.sort((a, b) => used(b) - used(a))[0])
            } else {
                const opened = mine.filter(window => !job.known.includes(window.id))
                if (opened.length > 0) {
                    focus(opened.sort((a, b) => b.id - a.id)[0])
                    continue
                }
            }
            job.looks -= 1
            if (job.fresh && job.looks > 0)
                waiting.push(job)
        }
        return waiting
    }

    Process {
        id: windows
        command: ["niri", "msg", "--json", "windows"]
        stdout: StdioCollector {
            onStreamFinished: {
                let list = []
                try {
                    list = JSON.parse(text) || []
                } catch (problem) {
                    list = []
                }
                root.jobs = root.look(list)
                if (root.jobs.length > 0)
                    again.restart()
            }
        }
    }

    Timer {
        id: again
        interval: root.every
        onTriggered: windows.running = true
    }
}
