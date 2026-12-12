import QtQuick
import Quickshell
import Quickshell.Io
import ".."
import "../Status"

// What happens when nobody is there. After `display.screenOff` minutes without input the session locks and
// the screens go off; on a laptop it sleeps ten minutes later. While locked, the screens go off after a
// minute. Any input brings them back.
//
// A film or a call holds the first two off (the compositor's idle inhibitors, which `IdleWatch` honors), and
// so does `systemd-inhibit --what=idle` (logind's, asked for when the time is up and again every minute).
Scope {
    id: idle

    // The session is locked and the compositor has said so.
    required property bool locked
    signal lockRequested()

    readonly property int wait: ClockConfig.screenOffMinutes * 60
    readonly property int sleepAfter: 10 * 60
    readonly property int lockedWait: 60
    // Idle's own lock is under way; the screens go off once it holds.
    property bool darkening: false

    readonly property string login1: "busctl get-property org.freedesktop.login1 /org/freedesktop/login1"
        + " org.freedesktop.login1.Manager"
    readonly property string unlessHeld: login1 + " BlockInhibited | grep -q idle && exit 0; "
    // A laptop that runs with its lid closed while on power is docked or serving, by choice (logind's
    // HandleLidSwitchDocked and HandleLidSwitchExternalPower). Asleep it could only be woken by opening it,
    // since a USB keyboard does not wake it: so idle turns the screen off there and goes no further.
    readonly property string sleepUnlessDocked: unlessHeld + login1 + " LidClosed OnExternalPower"
        + " | xargs | grep -q 'b true b true' || systemctl suspend"

    function screens(on) {
        Quickshell.execDetached(["niri", "msg", "action", on ? "power-on-monitors" : "power-off-monitors"])
    }

    onLockedChanged: {
        if (locked && darkening) {
            darkening = false
            screens(false)
        }
    }

    IdleWatch {
        id: away
        // From the start, at the setting's default until the config is read: a config that cannot be read must
        // not mean a session that never locks.
        watching: true
        wait: idle.wait
        respectInhibitors: true
        onIsIdleChanged: {
            if (isIdle) {
                held.running = true
            } else {
                recheck.stop()
                idle.darkening = false
                idle.screens(true)
            }
        }
    }

    // Exit 0: nothing in logind holds idle off.
    Process {
        id: held
        command: ["sh", "-c", idle.login1 + " BlockInhibited | grep -q idle && exit 1; exit 0"]
        onExited: code => {
            if (!away.isIdle)
                return
            if (code !== 0) {
                recheck.restart()
                return
            }
            if (idle.locked) {
                idle.screens(false)
                return
            }
            idle.darkening = true
            idle.lockRequested()
            giveUp.restart()
        }
    }

    Timer {
        id: recheck
        interval: 60000
        onTriggered: if (away.isIdle) held.running = true
    }

    // A lock that does not come within three seconds should not leave the screens lit all night.
    Timer {
        id: giveUp
        interval: 3000
        onTriggered: {
            if (idle.darkening && away.isIdle) {
                idle.darkening = false
                idle.screens(false)
            }
        }
    }

    BatterySource {
        id: battery
    }

    IdleWatch {
        watching: battery.available
        wait: idle.wait + idle.sleepAfter
        respectInhibitors: true
        onIsIdleChanged: if (isIdle) Quickshell.execDetached(["sh", "-c", idle.sleepUnlessDocked])
    }

    // Locked by hand, the screens would otherwise stay lit until the idle time is up.
    IdleWatch {
        watching: idle.locked
        wait: idle.lockedWait
        respectInhibitors: false
        onIsIdleChanged: idle.screens(!isIdle)
    }
}
