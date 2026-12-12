import QtQuick
import Quickshell
import Quickshell.Wayland
import "."
import "Common"
import "Lock"

// `qs-greeter`: the login screen, which is the lock screen's face asked by greetd instead of by a session's
// lock. It runs as the greeter's user inside a compositor that has nothing else in it and binds no keys;
// a password greetd accepts starts the session named in QS_GREETER_SESSION for QS_GREETER_USER, and this
// program ends. It has no settings of its own: QS_CONFIG_FILE points at a copy of the user's clock and
// theme settings, so the time reads here as it does after login.
ShellRoot {
    id: root

    function list(name) {
        try {
            return JSON.parse(Quickshell.env(name) || "[]")
        } catch (error) {
            console.warn("qs greeter:", name, "is not a JSON list")
            return []
        }
    }

    Component.onCompleted: {
        Matugen.generates = false
        Theme.nightOnly = true
        Theme.dark = true
    }

    LockContext {
        id: shared
        user: Quickshell.env("QS_GREETER_USER") || ""
        checker: GreetdCheck {
            session: root.list("QS_GREETER_SESSION")
            environment: root.list("QS_GREETER_ENVIRONMENT")
        }
    }

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: window

            required property var modelData

            screen: modelData
            color: Theme.surface
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.namespace: "qs-greeter"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }

            LockSurface {
                anchors.fill: parent
                context: shared
                caption: I18n.tr("Log in as %1").arg(shared.user)
                printWidth: Math.ceil(window.modelData.width * window.modelData.devicePixelRatio)
            }
        }
    }

    // As behind a lock: the screens go off after a minute with nobody there, and a laptop on battery sleeps.
    LockIdle {
        locked: true
    }
}
