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

    Component.onCompleted: {
        // The shell generates the wallpaper's palette; this process only reads what it cached.
        Matugen.generates = false
        // The lock writes on a darkened picture, in the Night inks whatever the appearance is.
        Theme.nightOnly = true
        Theme.dark = true
    }

    function lockNow() {
        if (lock.locked)
            return
        shared.reset()
        lock.locked = true
    }

    LockContext {
        id: shared
        checker: PamCheck {}
        onUnlocked: lock.locked = false
    }

    WlSessionLock {
        id: lock

        WlSessionLockSurface {
            id: locked
            color: Theme.surface

            LockSurface {
                anchors.fill: parent
                context: shared
                // Nothing until the surface has its screen; the face waits for a width before it asks for the picture.
                printWidth: locked.screen ? Math.ceil(locked.screen.width * locked.screen.devicePixelRatio) : 0
            }
        }
    }

    // The wallpaper as each screen's lock decodes it, kept at hand: a new lock finds it decoded and has its
    // picture in its first frame, where it would otherwise start on the bare page and fade it in.
    Variants {
        model: Quickshell.screens

        Image {
            required property var modelData
            visible: false
            source: Matugen.wallpaper !== "" ? "file://" + Matugen.wallpaper : ""
            sourceSize.width: Math.ceil(modelData.width * modelData.devicePixelRatio)
            // As the face asks for it: how it is to be fitted is part of what Qt remembers a decoding by.
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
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
