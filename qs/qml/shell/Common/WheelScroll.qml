import QtQuick

// Wheel and touchpad scrolling for a Flickable, the same in every list of the shell. Declare it inside the
// Flickable (a ListView or a GridView is one) and name that Flickable as `view`.
// - A mouse wheel moves one fixed step per notch, glided. Wayland also reports a notch as a 15-pixel
//   delta; taken as a finger's movement, a wheel crawls.
// - A touchpad moves with the fingers. Wayland touchpads report no kinetic phase, so Qt would stop dead
//   when they lift; the speed is tracked and handed to flick() once the deltas stop arriving.
WheelHandler {
    id: handler

    required property Flickable view
    // A sideways scroller takes a touchpad's horizontal swipe, and a mouse wheel since it has no other
    // axis; a vertical touchpad swipe passes through to whatever scrolls around it.
    property bool horizontal: false
    // What one notch of a mouse wheel moves: three rows of a list.
    property real notch: Theme.px(120)

    property real velocity: 0
    property real lastWheel: 0
    // Where a wheel's glide is headed.
    property real aim: 0
    readonly property real position: horizontal ? view.contentX : view.contentY
    readonly property real limit: Math.max(0, horizontal ? view.contentWidth - view.width : view.contentHeight - view.height)

    target: null
    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

    function place(to) {
        const next = Math.max(0, Math.min(limit, to))
        if (horizontal)
            view.contentX = next
        else
            view.contentY = next
    }

    // One reading from the wheel or the pad. `angle` is in eighths of a degree, 120 to a wheel's notch;
    // `pixels` is how far fingers moved. `fingers`: a touchpad swipe rather than a wheel.
    function scroll(angle, pixels, fingers) {
        view.cancelFlick()
        if (!fingers) {
            const from = glide.running ? aim : position
            aim = Math.max(0, Math.min(limit, from - angle / 120 * notch))
            glide.stop()
            if (glide.duration === 0) {
                place(aim)
                return
            }
            glide.from = position
            glide.to = aim
            glide.start()
            return
        }
        glide.stop()
        const now = Date.now()
        const dt = now - lastWheel
        lastWheel = now
        const delta = pixels !== 0 ? -pixels : -angle / 2
        place(position + delta)
        const instant = delta / Math.max(4, dt) * 1000
        velocity = dt > 120 ? 0 : 0.5 * velocity + 0.5 * instant
        release.restart()
    }

    onWheel: event => {
        const sideways = Math.abs(event.angleDelta.x) > Math.abs(event.angleDelta.y)
        // Fingers scroll in phases, with a beginning and an end; a wheel's notches have none.
        const fingers = event.phase !== Qt.NoScrollPhase
        const mine = horizontal ? sideways || !fingers : !sideways
        if (!mine || limit <= 0) {
            event.accepted = false
            return
        }
        scroll(sideways ? event.angleDelta.x : event.angleDelta.y,
               sideways ? event.pixelDelta.x : event.pixelDelta.y, fingers)
    }

    property NumberAnimation glide: NumberAnimation {
        target: handler.view
        property: handler.horizontal ? "contentX" : "contentY"
        duration: Theme.durationFor(Theme.motion) * 0.6
        easing.type: Theme.settleFor(Theme.motion)
    }

    property Timer release: Timer {
        interval: 50
        onTriggered: {
            if (Math.abs(handler.velocity) > 150) {
                if (handler.horizontal)
                    handler.view.flick(-handler.velocity, 0)
                else
                    handler.view.flick(0, -handler.velocity)
            }
            handler.velocity = 0
        }
    }
}
