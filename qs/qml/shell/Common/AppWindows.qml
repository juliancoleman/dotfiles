pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Brings an app's window forward. The compositor lets nobody but itself move the focus, so an app handed
// a link or asked to show a conversation stays where it was unless niri is told to go to it.
Singleton {
    id: root

    // Asked for while niri is still answering the one before.
    property var waiting: []
    // Segments too common to tell one app from another: "org.telegram.desktop".
    readonly property var plain: ["desktop", "app", "application", "client"]

    // What a desktop entry's app may call itself to the compositor.
    function namesFor(entry) {
        return entry ? [entry.id, entry.startupClass] : []
    }

    // Goes to the window of that app that was used last; does nothing when it has none (an app that is
    // only now starting takes the focus as its window appears).
    function raise(names) {
        const wanted = names.map(name => String(name || "").toLowerCase().replace(/\.desktop$/, ""))
            .filter(name => name !== "")
        if (wanted.length === 0)
            return
        waiting.push(wanted)
        if (!windows.running)
            windows.running = true
    }

    // Among niri's windows, the one to go to for these names: an exact name first, else the last part of
    // a dotted one ("md.obsidian.Obsidian" is "obsidian" on screen); the most recently used of them.
    function pick(list, wanted) {
        const lasts = wanted.map(name => name.slice(name.lastIndexOf(".") + 1))
            .filter(part => part !== "" && !plain.includes(part))
        const named = list.map(window => ({ window: window, id: String(window.app_id || "").toLowerCase() }))
        let found = named.filter(entry => wanted.includes(entry.id))
        if (found.length === 0)
            found = named.filter(entry => lasts.includes(entry.id))
        const used = window => {
            const at = window.focus_timestamp
            return at ? at.secs + at.nanos / 1e9 : 0
        }
        found.sort((a, b) => used(b.window) - used(a.window))
        return found.length > 0 ? found[0].window : null
    }

    Process {
        id: windows
        command: ["niri", "msg", "--json", "windows"]
        stdout: StdioCollector {
            onStreamFinished: {
                const asked = root.waiting
                root.waiting = []
                let list = []
                try {
                    list = JSON.parse(text) || []
                } catch (problem) {
                    list = []
                }
                for (const wanted of asked) {
                    const window = root.pick(list, wanted)
                    if (window && !window.is_focused)
                        Quickshell.execDetached(["niri", "msg", "action", "focus-window", "--id", String(window.id)])
                }
            }
        }
    }
}
