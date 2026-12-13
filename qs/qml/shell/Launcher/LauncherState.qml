pragma Singleton

import QtQuick
import Quickshell
import "../Common"

// Whether the launcher is open and on which output: it opens from the bar on the output niri has focused.
Singleton {
    id: root

    property bool opened: false
    property bool locating: false
    property string screenName: ""

    function toggle() {
        if (opened)
            close()
        else
            open()
    }

    // What the launcher was asked and what it did goes to the shell's log (`qs-shell log`), one line a step:
    // a launch that did not happen can then be told from one that was never asked for.
    function note(what) {
        console.info("qs launcher", new Date().toLocaleTimeString(Qt.locale("C"), "HH:mm:ss.zzz"), what)
    }

    function open() {
        if (opened || locating) {
            note("asked to open while " + (opened ? "open" : "finding its screen"))
            return
        }
        locating = true
        FocusedOutput.find(function (name) {
            locating = false
            screenName = name
            opened = true
            note("opened on " + (name || "no screen"))
        })
    }

    function close() {
        if (opened)
            note("closed")
        opened = false
    }
}
