pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import "../Common"
import "../Control"

// Opens a file, a folder or a link from the shell in the app the system names for it, started the way the
// launcher starts apps, and brings that app forward.
// - A file in an Obsidian vault opens in Obsidian when Obsidian can show it.
// - A text file of a type nobody claimed goes where plain text goes, so every source file reaches the editor.
Singleton {
    id: root

    readonly property string home: Quickshell.env("HOME")
    readonly property string terminal: "ghostty"
    // The vaults Obsidian knows, as it records them itself; read when something is opened.
    readonly property string vaultList: home + "/.config/obsidian/obsidian.json"
    // What Obsidian shows without a plugin.
    readonly property var obsidianShows: ["md", "canvas", "base", "pdf",
        "png", "jpg", "jpeg", "gif", "bmp", "svg", "webp", "avif",
        "mp3", "wav", "m4a", "ogg", "3gp", "flac", "mp4", "webm", "ogv", "mov", "mkv"]
    property var waiting: []

    // The default app for a target, by its type: a link's scheme or a file's content. A text file without
    // one (`$2` says the shell reads it as text) gets plain text's.
    readonly property string resolver: 'case "$1" in /*) mime=$(xdg-mime query filetype "$1" 2>/dev/null) ;;'
        + ' *) mime="x-scheme-handler/${1%%:*}" ;; esac\n'
        + 'app=$(xdg-mime query default "$mime" 2>/dev/null)\n'
        + 'if [ -z "$app" ]; then case "$2$mime" in 1*|text/*) app=$(xdg-mime query default text/plain 2>/dev/null) ;; esac; fi\n'
        + 'printf "%s\\n" "$app"\n'

    function vaults() {
        try {
            const known = JSON.parse(recorded.text()).vaults || {}
            return Object.keys(known).map(id => String(known[id].path || "").replace(/\/+$/, ""))
                .filter(path => path !== "")
        } catch (problem) {
            return []
        }
    }

    function inVault(path) {
        return vaults().some(vault => path.startsWith(vault + "/"))
    }

    // `file` as FileSearch describes one: { path, ext, isDir }.
    function openFile(file) {
        if (!file.isDir && obsidianShows.includes(file.ext) && inVault(file.path))
            open("obsidian://open?path=" + encodeURIComponent(file.path), false)
        else
            open(file.path, FileSearch.kindOf(file) === "text")
    }

    // `target`: an absolute path or a link. `textual`: a file the shell reads as text.
    function open(target, textual) {
        waiting.push({ target: target, textual: !!textual })
        next()
    }

    function next() {
        if (resolve.running || waiting.length === 0)
            return
        resolve.asked = waiting[0]
        waiting = waiting.slice(1)
        resolve.command = ["sh", "-c", resolver, "sh", resolve.asked.target, resolve.asked.textual ? "1" : "0"]
        resolve.running = true
    }

    // Starts a desktop entry's app, with something to open or (`target` empty) by itself, in a scope of its
    // own (Control/RunningApps), and goes to the window that results. A terminal app opens in the terminal:
    // that is always a new window, so no terminal already open is taken for it.
    function start(entry, target) {
        const program = entry.command.length > 0 ? String(entry.command[0]) : ""
        const hosted = entry.runInTerminal || program.slice(program.lastIndexOf("/") + 1) === terminal
        const context = {
            command: ["systemd-run", "--user", "--scope", "--collect", "--quiet", "--slice=app.slice",
                "--unit=" + RunningApps.scopeName(entry.id), "--"]
                .concat(entry.runInTerminal ? [terminal, "-e"] : [], entry.command, target === "" ? [] : [target])
        }
        if (entry.workingDirectory)
            context.workingDirectory = entry.workingDirectory
        Quickshell.execDetached(context)
        AppWindows.follow(hosted ? [terminal] : AppWindows.namesFor(entry), !hosted)
    }

    Process {
        id: resolve
        property var asked: null
        stdout: StdioCollector {
            onStreamFinished: {
                const id = text.trim().replace(/\.desktop$/, "")
                const entry = id !== "" ? DesktopEntries.byId(id) : null
                if (entry) {
                    root.start(entry, resolve.asked.target)
                } else {
                    // Nothing the shell knows how to start: left to the system.
                    Quickshell.execDetached(["xdg-open", resolve.asked.target])
                }
                root.next()
            }
        }
    }

    FileView {
        id: recorded
        path: root.vaultList
        blockLoading: true
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
    }
}
