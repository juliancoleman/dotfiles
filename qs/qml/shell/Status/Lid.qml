pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Whether a laptop's lid is shut, as logind tells it (`LidClosed`, which announces its changes). With the
// lid shut the panel is dark and the keys are under it, so what is only for them goes: the backlight, the
// keyboard's light, the light sensor that steers both, and the built-in microphone, which Apple's hardware
// disconnects while the lid is closed. A machine without a lid reads false throughout.
Singleton {
    id: lid

    property bool closed: false
    // logind has answered once. Until then what depends on the lid waits, so a shell started with the lid shut
    // doesn't light the keys or read the sensor for the moment before it knows.
    property bool known: false

    // gdbus prints through stdio, which holds lines back in a pipe; stdbuf gives it a line at a time. setpriv
    // ends it with the shell, as in Session.
    readonly property string listen: "busctl get-property org.freedesktop.login1 /org/freedesktop/login1"
        + " org.freedesktop.login1.Manager LidClosed;"
        + " exec setpriv --pdeathsig TERM stdbuf -oL gdbus monitor --system --dest org.freedesktop.login1 --object-path /org/freedesktop/login1"

    Process {
        id: listener
        running: true
        command: ["sh", "-c", lid.listen]
        stdout: SplitParser {
            onRead: line => {
                if (line === "b true" || line.indexOf("'LidClosed': <true>") >= 0)
                    lid.closed = true
                else if (line === "b false" || line.indexOf("'LidClosed': <false>") >= 0)
                    lid.closed = false
                else
                    return
                lid.known = true
            }
        }
        onExited: code => {
            console.warn("qs lid: the logind listener ended, exit", code)
            again.restart()
        }
    }

    Timer {
        id: again
        interval: 2000
        onTriggered: listener.running = true
    }
}
