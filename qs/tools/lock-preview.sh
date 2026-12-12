#!/bin/sh
# The lock screen's face in an ordinary window, for looking at a change without locking anything. It checks
# what is typed against PAM like the real one; a right password only says so in the log.
# Quickshell loads nothing from outside the folder its entry file is in, so this runs a copy of the tree
# with one more entry file in it.
set -eu
here=$(dirname "$(readlink -f "$0")")
copy=$(mktemp -d)
trap 'rm -rf "$copy"' EXIT
cp -R "$here/../qml/shell" "$copy/shell"
chmod -R u+w "$copy/shell"
cat > "$copy/shell/preview.qml" <<'QML'
import QtQuick
import Quickshell
import "."
import "Common"
import "Lock"

ShellRoot {
    Component.onCompleted: Matugen.generates = false

    LockContext {
        id: shared
        onUnlocked: console.log("lock preview: the password was accepted")
    }

    FloatingWindow {
        implicitWidth: 1280
        implicitHeight: 720
        color: Theme.surface

        LockSurface {
            anchors.fill: parent
            context: shared
        }
    }
}
QML
quickshell -p "$copy/shell/preview.qml" "$@"
