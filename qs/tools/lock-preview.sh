#!/bin/sh
# The lock screen's face in an ordinary window, for looking at a change without locking anything. It checks
# what is typed against PAM like the real one; a right password only says so in the log.
# QS_PREVIEW_SIZE=1080x1920 asks for a window of that size instead of 1280x720.
# Quickshell loads nothing from outside the folder its entry file is in, so this runs a copy of the tree
# with one more entry file in it.
set -eu
here=$(dirname "$(readlink -f "$0")")
copy=$(mktemp -d)
trap 'rm -rf "$copy"' EXIT
cp -R "$here/../qml/shell" "$copy/shell"
chmod -R u+w "$copy/shell"
# The shaders are baked when the package is built; here, by hand.
qsb=$(command -v qsb || echo "nix shell nixpkgs#qt6.qtshadertools -c qsb")
for shader in "$copy"/shell/Lock/*.frag; do
    $qsb --glsl "100 es,120,150" -o "$shader.qsb" "$shader"
done
cat > "$copy/shell/preview.qml" <<'QML'
import QtQuick
import Quickshell
import "."
import "Common"
import "Lock"

ShellRoot {
    Component.onCompleted: {
        Matugen.generates = false
        Theme.nightOnly = true
        Theme.dark = true
    }

    LockContext {
        id: shared
        checker: PamCheck {}
        onUnlocked: console.log("lock preview: the password was accepted")
    }

    FloatingWindow {
        readonly property var asked: (Quickshell.env("QS_PREVIEW_SIZE") || "1280x720").split("x")
        implicitWidth: Number(asked[0])
        implicitHeight: Number(asked[1])
        color: Theme.surface

        LockSurface {
            anchors.fill: parent
            context: shared
        }
    }
}
QML
quickshell -p "$copy/shell/preview.qml" "$@"
