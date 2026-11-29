import QtQuick
import Quickshell
import Quickshell.Io
import "."
import "Common"
import "Launcher"
import "Settings"
import "Status"

ShellRoot {
    id: shell

    // Asked for by `qs-shell ipc call calendar toggle`; the bar on that output answers.
    signal calendarRequested(string screenName)

    // Work that goes on with no panel open: saved refresh rates go back on, the screen and the keyboard
    // backlights follow the light sensor, and hypridle's listeners follow the screen-off setting.
    Component.onCompleted: {
        Displays.refresh()
        AutoBrightness.discover()
        KeyboardBacklight.discover()
        Idle.sync()
    }

    Variants {
        model: Quickshell.screens

        delegate: ClockBar {
            id: bar
            modelData: modelData

            Connections {
                target: shell
                function onCalendarRequested(screenName) {
                    if (screenName === bar.modelData.name)
                        bar.toggleCalendar()
                }
            }
        }
    }

    // Niri binds Super+Space to `qs-shell ipc call launcher toggle`.
    IpcHandler {
        target: "launcher"

        function toggle(): void {
            LauncherState.toggle()
        }

        function open(): void {
            LauncherState.open()
        }

        function close(): void {
            LauncherState.close()
        }
    }

    // Niri binds Super+Comma to `qs-shell ipc call settings toggle`.
    IpcHandler {
        target: "settings"

        function toggle(): void {
            SettingsState.toggle()
        }
    }

    // The calendar opens or closes on the bar of the output niri has focused.
    IpcHandler {
        target: "calendar"

        function toggle(): void {
            FocusedOutput.find(name => shell.calendarRequested(name))
        }
    }

    // Niri binds the brightness and media keys to `qs-shell ipc call status <function>`.
    IpcHandler {
        target: "status"

        function next(): void {
            Media.next()
        }

        function previous(): void {
            Media.previous()
        }

        function playPause(): void {
            Media.playPause()
        }

        function brightnessUp(): void {
            Brightness.step(1)
        }

        function brightnessDown(): void {
            Brightness.step(-1)
        }

        function keyboardBrightnessUp(): void {
            KeyboardBacklight.step(1)
        }

        function keyboardBrightnessDown(): void {
            KeyboardBacklight.step(-1)
        }

        function doNotDisturb(): void {
            ClockConfig.toggleDoNotDisturb()
        }
    }
}
