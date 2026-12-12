import QtQuick
import Quickshell
import Quickshell.Wayland
import "."
import "Common"
import "Lock"
import "Status"

// `qs-lock`: the lock screen and the idle timer, a process of their own beside the shell. A shell that is
// restarted or has crashed takes neither with it, and the process that holds the password does nothing
// else. The session is locked by the compositor (ext-session-lock-v1): if this process dies the session
// stays locked, and the next one takes the lock over (Status/Session tells it the session is locked).
// Nothing here unlocks but a password PAM accepted (Lock/LockContext); there is no IPC handler in this
// process on purpose.
ShellRoot {
    id: root

    // The shell generates the wallpaper's palette; this process only reads what it cached.
    Component.onCompleted: Matugen.generates = false

    function lockNow() {
        if (lock.locked)
            return
        shared.reset()
        lock.locked = true
    }

    LockContext {
        id: shared
        onUnlocked: lock.locked = false
    }

    WlSessionLock {
        id: lock

        WlSessionLockSurface {
            color: Theme.surface

            LockSurface {
                anchors.fill: parent
                context: shared
            }
        }
    }

    Connections {
        target: Session
        function onLockRequested() {
            root.lockNow()
        }
        // Once, at start: a session found locked has lost its lock program, and this one takes its place.
        function onKnownChanged() {
            if (Session.locked)
                root.lockNow()
        }
    }

    LockIdle {
        locked: lock.locked && lock.secure
        onLockRequested: root.lockNow()
    }
}
