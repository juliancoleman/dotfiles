pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// The compositor's key bindings, read from niri's configuration, so that what the shell shows beside an
// action is the binding that exists and not a copy of it. Only bindings that spawn a command are kept,
// under that command.
Singleton {
    id: shortcuts

    readonly property string path: Quickshell.env("NIRI_CONFIG")
        || Quickshell.env("HOME") + "/.config/niri/config.kdl"
    // "loginctl lock-session" → ["Super", "Alt", "L"]
    property var bySpawn: ({})

    // The keys bound to spawning `command` (its words), or none.
    function keys(command) {
        return bySpawn[command.join(" ")] || []
    }

    function read(text) {
        const found = {}
        const bind = /^\s*([A-Za-z0-9_+]+)(?:\s+[^{]*)?\{\s*spawn((?:\s+"[^"]*")+)\s*;\s*\}/
        for (const line of text.split("\n")) {
            const match = bind.exec(line)
            if (!match)
                continue
            const words = match[2].trim().slice(1, -1).split(/"\s+"/)
            const spawned = words.join(" ")
            // niri's Mod is Super on a real session.
            if (!found[spawned])
                found[spawned] = match[1].split("+").map(key => key === "Mod" ? "Super" : key)
        }
        bySpawn = found
    }

    FileView {
        path: shortcuts.path
        watchChanges: true
        printErrors: false
        onLoaded: shortcuts.read(text())
        onFileChanged: reload()
    }
}
