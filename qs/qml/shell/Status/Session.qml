pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// What logind says about this session's lock, heard by both processes. `locked` is logind's LockedHint,
// which the compositor keeps: true once a lock holds, and still true when the lock program has died, since
// the compositor keeps such a session locked. The shell's bar leaves and comes back by it; a lock that has
// just started reads it (`known`) to learn whether there is a dead one's place to take.
// `lockRequested` is logind's `Lock` signal: `loginctl lock-session`, which the key binding, the control
// center and the unit that runs before sleep all use. logind's `Unlock` is not listened for.
Singleton {
    id: session

    property bool locked: false
    // The first reading has arrived.
    property bool known: false
    signal lockRequested()

    // gdbus prints through stdio, which holds lines back in a pipe; stdbuf gives it a line at a time. It never
    // ends by itself, and a shell that is killed doesn't end it either, so setpriv has the kernel end it with
    // the shell (a parent-death signal), rather than one more being left behind at every restart.
    readonly property string listen: "id=${XDG_SESSION_ID:-$(loginctl show-user \"$(id -un)\" -p Display --value)};"
        + " path=$(busctl call org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager"
        + " GetSession s \"$id\" | cut -d'\"' -f2);"
        + " [ -n \"$path\" ] || exit 1;"
        + " busctl get-property org.freedesktop.login1 \"$path\" org.freedesktop.login1.Session LockedHint;"
        + " exec setpriv --pdeathsig TERM stdbuf -oL gdbus monitor --system --dest org.freedesktop.login1 --object-path \"$path\""

    Process {
        id: listener
        running: true
        command: ["sh", "-c", session.listen]
        stdout: SplitParser {
            onRead: line => {
                if (line === "b true" || line === "b false") {
                    session.locked = line === "b true"
                    session.known = true
                } else if (line.indexOf("org.freedesktop.login1.Session.Lock ") >= 0) {
                    session.lockRequested()
                } else if (line.indexOf("'LockedHint': <true>") >= 0) {
                    session.locked = true
                } else if (line.indexOf("'LockedHint': <false>") >= 0) {
                    session.locked = false
                }
            }
        }
        onExited: code => {
            console.warn("qs session: the logind listener ended, exit", code)
            again.restart()
        }
    }

    Timer {
        id: again
        interval: 2000
        onTriggered: listener.running = true
    }
}
