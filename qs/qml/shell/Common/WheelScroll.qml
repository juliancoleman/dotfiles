import QtQuick
import QtQuick.Effects

// Scrolling for a Flickable, the same in every list of the shell. Declare it inside the Flickable (a
// ListView or a GridView is one) and name that Flickable as `view`.
// - A mouse wheel moves one fixed step per notch, glided. Wayland also reports a notch as a 15-pixel
//   delta; taken as a finger's movement, a wheel crawls.
// - A touchpad moves with the fingers. Wayland touchpads report no kinetic phase, so Qt would stop dead
//   when they lift; the speed is tracked and handed to flick() once the deltas stop arriving.
// - An edge with more beyond it fades out instead of cutting a line in half, and comes back whole when the
//   list is scrolled to that end.
WheelHandler {
    id: handler

    required property Flickable view
    // A sideways scroller takes a touchpad's horizontal swipe, and a mouse wheel since it has no other
    // axis; a vertical touchpad swipe passes through to whatever scrolls around it.
    property bool horizontal: false
    // What one notch of a mouse wheel moves: three rows of a list.
    property real notch: Theme.px(120)
    // How much larger than its own size the view is shown, when something above it is scaled (the open
    // calendar is drawn `openZoom` up). The mask below draws the view from a picture of it; a picture taken at
    // the view's own size and then enlarged blurs every line of text in it, so it is taken at this size.
    property real magnification: 1

    property real velocity: 0
    property real lastWheel: 0
    // Where a wheel's glide is headed.
    property real aim: 0
    // Where the content starts. A grid that is laid out again around what it shows (another cell size, say)
    // keeps its place by moving this rather than by starting over from zero.
    readonly property real start: horizontal ? view.originX : view.originY
    // How far in the view is scrolled, and how far it can be.
    readonly property real position: (horizontal ? view.contentX : view.contentY) - start
    readonly property real limit: Math.max(0, horizontal ? view.contentWidth - view.width : view.contentHeight - view.height)
    // How much of an edge's fade is on: none at that end of the list, all of it once a fade's length is
    // hidden beyond it.
    readonly property real fade: Theme.scrollFade
    readonly property real fadeBefore: Math.max(0, Math.min(1, position / fade))
    readonly property real fadeAfter: Math.max(0, Math.min(1, (limit - position) / fade))
    readonly property bool fades: limit > 0.5

    target: null
    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

    function place(to) {
        const next = start + Math.max(0, Math.min(limit, to))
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
            glide.from = start + position
            glide.to = start + aim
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

    // The view is drawn through a mask only while it has somewhere to scroll.
    onFadesChanged: veil()
    onMagnificationChanged: veil()
    Component.onCompleted: veil()

    property Connections resized: Connections {
        target: handler.magnification !== 1 ? handler.view : null
        function onWidthChanged() { handler.veil() }
        function onHeightChanged() { handler.veil() }
    }

    function veil() {
        const pixels = magnification * (view.Screen ? view.Screen.devicePixelRatio : 1)
        view.layer.effect = fades ? mask : null
        view.layer.smooth = true
        // Left alone, the picture is the view's size in screen pixels.
        view.layer.textureSize = fades && magnification !== 1
            ? Qt.size(Math.ceil(view.width * pixels), Math.ceil(view.height * pixels)) : Qt.size(0, 0)
        view.layer.enabled = fades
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

    property Component mask: Component {
        MultiEffect {
            id: effect
            readonly property real span: handler.horizontal ? width : height
            // A fade never takes more than a third of a short list.
            readonly property real reach: span > 0 ? Math.min(1 / 3, handler.fade / span) : 0

            maskEnabled: true
            maskSource: stencil
            // The stencil's alpha is how much shows, from none to all.
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1

            Item {
                id: stencil
                anchors.fill: parent
                visible: false
                layer.enabled: true
                layer.smooth: true

                Rectangle {
                    anchors.fill: parent
                    gradient: Gradient {
                        orientation: handler.horizontal ? Gradient.Horizontal : Gradient.Vertical
                        GradientStop { position: 0; color: Qt.rgba(0, 0, 0, 1 - handler.fadeBefore) }
                        GradientStop { position: effect.reach; color: "black" }
                        GradientStop { position: 1 - effect.reach; color: "black" }
                        GradientStop { position: 1; color: Qt.rgba(0, 0, 0, 1 - handler.fadeAfter) }
                    }
                }
            }
        }
    }
}
