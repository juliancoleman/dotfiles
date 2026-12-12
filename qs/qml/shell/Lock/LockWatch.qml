import QtQuick
import Quickshell
import Quickshell.Io

// Hears logind ask for the lock. `loginctl lock-session` (the key binding, the control center, and the unit
// that runs before sleep) makes logind send the session a `Lock` signal; that signal is the one way in.
// Also reads, once at start, whether the session is already locked: the compositor keeps a session locked
// when its lock program dies, and tells logind so (`LockedHint`), which is how a restarted lock knows to
// take the dead one's place. logind's `Unlock` is not listened for: only the password unlocks.
Scope {
    id: watch

    signal lockRequested()

    // gdbus prints through stdio, which holds lines back in a pipe; stdbuf gives it a line at a time.
    readonly property string listen: "id=${XDG_SESSION_ID:-$(loginctl show-user \"$(id -un)\" -p Display --value)};"
        + " path=$(busctl call org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager"
        + " GetSession s \"$id\" | cut -d'\"' -f2);"
        + " [ -n \"$path\" ] || exit 1;"
        + " exec stdbuf -oL gdbus monitor --system --dest org.freedesktop.login1 --object-path \"$path\""

    Process {
        id: listener
        running: true
        command: ["sh", "-c", watch.listen]
        stdout: SplitParser {
            onRead: line => {
                if (line.indexOf("org.freedesktop.login1.Session.Lock ") >= 0)
                    watch.lockRequested()
            }
        }
        onExited: code => {
            console.warn("qs lock: the logind listener ended, exit", code)
            again.restart()
        }
    }

    Timer {
        id: again
        interval: 2000
        onTriggered: listener.running = true
    }

    Process {
        running: true
        command: ["busctl", "get-property", "org.freedesktop.login1", "/org/freedesktop/login1/session/auto",
                  "org.freedesktop.login1.Session", "LockedHint"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (text.trim() === "b true")
                    watch.lockRequested()
            }
        }
    }
}
