pragma Singleton

import Quickshell

// Whether this session has the shell's lock screen and idle timer (`qs-lock`, the process `lock.qml` is;
// Home Manager's `programs.qs.lock` says so through QS_LOCK). The screen-off time is theirs to act on, so
// the setting is offered only then, and the keyboard backlight rests with the screen only then.
Singleton {
    readonly property bool installed: Quickshell.env("QS_LOCK") === "1"
}
