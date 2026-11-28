import QtQuick
import ".."
import "../Clock"
import "../Common"
import "../Status"

// Condition and temperature, the way a menu bar shows them: side by side in a capsule along a top or
// bottom bar, stacked in a circle along a side bar. Rests before the notification circle (or the clock);
// docked into the notch it rides in a slot the clock provides. Clicked, it grows into the forecast panel,
// holding its corner nearest the clock and the screen edge.
Item {
    id: root

    property string edge: "right"
    property real diameter: 34
    // The clock's digit size, so a side-by-side temperature reads like the time.
    property int digitSize: Theme.horizontalDigit
    // Stacked in a side bar's circle, the reading sits at the size of the clock's AM/PM mark.
    property int periodSize: Theme.periodSize
    property real attach: 0
    property string motion: "easeOut"
    property bool docked: false
    property Item anchorSlot: null
    property Item bodySlot: null
    readonly property bool lent: docked && !!anchorSlot && !!bodySlot

    // Steps aside for anything that opens over its spot, like the notification panel in pill mode.
    property bool yielding: false
    readonly property bool present: WeatherService.expected && !yielding
    // Waiting on its first reading, the face holds a dash and has no forecast to open.
    readonly property bool ready: !!WeatherService.current
    property real presence: 0
    readonly property real presenceP: Math.max(0, presence)
    readonly property bool anchorHovered: anchorHit.containsMouse && (ready || opened)
    readonly property bool pointerDown: anchorHit.pressed
    // Grows under the pointer the way the status ring and the notification badge do.
    property real hoverProgress: 0
    readonly property real hoverP: Math.max(0, hoverProgress)
    readonly property real zoom: 1 + hoverP * (1 - Math.min(1, openP)) * (Theme.hoverZoom - 1)
    property alias housingItem: housing

    property bool opened: false
    property real openProgress: 0
    readonly property real openP: Math.max(0, openProgress)
    readonly property bool closeInAnchor: lent && opened

    readonly property bool alongY: edge === "left" || edge === "right"
    // The capsule sits before the clock: to its left along a top/bottom bar, above it along a side bar.
    readonly property bool anchorRight: alongY ? edge === "right" : true
    readonly property bool anchorBottom: alongY ? true : edge === "bottom"
    readonly property real room: Math.max(2, Math.round(diameter * 0.1))
    readonly property int iconSize: Math.round(diameter * (alongY ? 0.46 : 0.5))
    readonly property int labelSize: alongY ? periodSize : digitSize
    readonly property real sidePad: Theme.padX + 3
    // Fused into the notch, the capsule's ends tighten to the status ring's inset so the reading sits as
    // far from the time as the ring does, with the notch's own padding making up the rest.
    readonly property real inset: sidePad + (room + 1 - sidePad) * Math.max(0, Math.min(1, attach))
    readonly property real iconGap: 5
    readonly property string reading: WeatherService.stale ? "–" : WeatherService.temperature
    // Length along the bar, before any end padding.
    readonly property real body: alongY ? diameter
        : Math.max(diameter, Math.round(2 * inset + iconSize + iconGap + label.implicitWidth))
    // Housing past the far end while fusing into the notch, matching the clock's end padding.
    property real endPad: 0

    // Room the pill has to open into; lent to the notch, the clock's housing decides.
    property real maxPanelHeight: Infinity
    // Lent to the notch, the clock's housing supplies the gutter.
    readonly property real pad: lent ? 0 : Theme.panelPad
    // As wide as the control center and the notifications.
    readonly property real contentWidth: Theme.px(298)
    readonly property real panelWidth: contentWidth + pad * 2
    readonly property real panelHeight: panel.implicitHeight
    // Tallest the panel gets; past it the forecast scrolls. A constant, like the control center's: the
    // window is sized from it, and a layer-shell resize mid-animation drops a frame.
    readonly property real reserveHeight: 560
    readonly property real reserveWidth: contentWidth + Theme.panelPad * 2
    readonly property real restWidth: alongY ? diameter : body + endPad
    readonly property real restHeight: alongY ? diameter + endPad : diameter

    implicitWidth: lent ? restWidth : restWidth + (panelWidth - restWidth) * openP
    implicitHeight: lent ? restHeight : restHeight + (panelHeight - restHeight) * openP
    width: implicitWidth
    height: implicitHeight

    function open() {
        if (opened || !present || !ready)
            return
        opened = true
        openEase.aim(1)
        aimHover(false)
        if (Date.now() - WeatherService.updatedAt > 5 * 60 * 1000)
            WeatherService.refresh()
    }

    function close() {
        if (!opened)
            return
        opened = false
        openEase.aim(0)
        aimHover(anchorHit.containsMouse)
    }

    function aimHover(next) {
        hoverEase.aim(next && ready && !opened ? 1 : 0)
    }

    function toggle() {
        if (opened)
            close()
        else
            open()
    }

    // A new condition (another place, or the sky changing) cross-fades in over the old one.
    readonly property string conditionIcon: WeatherService.icon
    property string shownIcon: conditionIcon
    property string previousIcon: ""
    property real iconFade: 1

    onConditionIconChanged: {
        if (conditionIcon === shownIcon)
            return
        fade.stop()
        previousIcon = shownIcon
        shownIcon = conditionIcon
        if (motion === "none" || presenceP < 0.001) {
            iconFade = 1
            return
        }
        iconFade = 0
        fade.start()
    }

    onPresentChanged: {
        presenceEase.aim(present ? 1 : 0)
        if (!present)
            close()
    }
    Component.onCompleted: presence = present ? 1 : 0

    NumberAnimation {
        id: fade
        target: root
        property: "iconFade"
        to: 1
        duration: Theme.durationFor(root.motion) * 1.6
        easing.type: Easing.InOutQuad
    }

    Tween {
        id: presenceEase
        target: root
        property: "presence"
        motion: root.motion
        duration: Theme.durationFor(root.motion) * 1.4
    }

    Tween {
        id: openEase
        target: root
        property: "openProgress"
        motion: root.motion
    }

    Tween {
        id: hoverEase
        target: root
        property: "hoverProgress"
        motion: root.motion
    }

    Rectangle {
        id: housing
        readonly property real round: root.diameter / 2 * (1 - Math.min(1, root.openP)) + Theme.radius * root.openP
        readonly property real square: round * (1 - Math.max(0, Math.min(1, root.attach)))
        // Screen-edge corners and the ones facing the clock square off as the circle fuses into the notch.
        function corner(outer, facingClock) {
            return outer || facingClock ? square : round
        }
        visible: !root.lent && root.presenceP > 0.001
        anchors.fill: parent
        color: Theme.surface
        clip: root.openP > 0.001
        scale: root.zoom
        transformOrigin: root.anchorRight
            ? (root.anchorBottom ? Item.BottomRight : Item.TopRight)
            : (root.anchorBottom ? Item.BottomLeft : Item.TopLeft)
        topLeftRadius: corner(root.edge === "top" || root.edge === "left", false)
        topRightRadius: corner(root.edge === "top" || root.edge === "right", !root.alongY)
        bottomLeftRadius: corner(root.edge === "bottom" || root.edge === "left", root.alongY)
        bottomRightRadius: corner(root.edge === "bottom" || root.edge === "right", true)

        Item {
            id: panelBody
            parent: root.lent ? root.bodySlot : housing
            width: root.panelWidth
            height: root.panelHeight
            x: root.lent ? (parent.width - width) / 2 : root.anchorRight ? housing.width - width : 0
            // Lent to the notch, the panel opens in the calendar's place, against the clock.
            y: root.lent ? (root.edge === "bottom" ? parent.height - height : 0)
                : root.anchorBottom ? housing.height - height : 0
            opacity: Math.min(1, root.openP)
            visible: root.openP > 0.001
            enabled: root.opened

            // The same panel in the pill and the notch; in the pill the place row's close action sits on the
            // capsule's corner.
            WeatherPanel {
                id: panel
                width: parent.width
                motion: root.motion
                rowHeight: root.diameter
                pad: root.pad
                anchorWidth: root.lent ? 0 : face.width
                anchorLeft: !root.lent && !root.anchorRight
                anchorBottom: !root.lent && root.anchorBottom
                maxHeight: Math.min(root.maxPanelHeight, root.reserveHeight - 40)
                closeInAnchor: root.closeInAnchor
                openProgress: root.openP
                onCloseRequested: root.close()
            }
        }

        Item {
            id: face
            parent: root.lent ? root.anchorSlot : housing
            width: root.alongY ? root.diameter : root.body
            height: root.diameter
            x: root.lent ? (parent.width - width) / 2 : root.anchorRight ? housing.width - width : 0
            y: root.lent ? (parent.height - height) / 2 : root.anchorBottom ? housing.height - height : 0
            opacity: Math.min(root.presenceP, root.lent ? 1 : 1 - root.openP)
            Accessible.role: Accessible.Button
            Accessible.name: root.opened ? I18n.tr("Close weather")
                : root.ready ? WeatherService.condition + ", " + root.reading : I18n.tr("Weather")

            // In the notch, opening weather replaces its cloud and temperature with the close action.
            Item {
                opacity: root.closeInAnchor ? 0 : 1
                Behavior on opacity {
                    Settle { motion: root.motion }
                }

                x: root.alongY ? (parent.width - width) / 2 : root.inset
                y: (parent.height - height) / 2 - (root.alongY ? root.labelSize * 0.45 : 0)
                width: root.iconSize
                height: root.iconSize

                StatusGlyph {
                    anchors.fill: parent
                    icon: root.previousIcon
                    opacity: 1 - root.iconFade
                    visible: opacity > 0.001
                }

                StatusGlyph {
                    anchors.fill: parent
                    icon: root.shownIcon
                    opacity: root.iconFade
                }
            }
            CloseMark {
                anchors.centerIn: parent
                shown: root.closeInAnchor
                motion: root.motion
            }

            TickerNumber {
                id: label
                x: root.alongY ? (parent.width - implicitWidth) / 2 : root.inset + root.iconSize + root.iconGap
                y: root.alongY ? parent.height - root.room - 1 - baselineOffset : (parent.height - implicitHeight) / 2
                value: WeatherService.stale ? NaN : WeatherService.degrees
                motion: root.motion
                fontPixelSize: root.labelSize
                fontWeight: root.alongY ? Font.DemiBold : Theme.clockFontWeight
                opacity: root.closeInAnchor ? 0 : 1
                Behavior on opacity {
                    Settle { motion: root.motion }
                }
            }

            MouseArea {
                id: anchorHit
                anchors.fill: parent
                hoverEnabled: true
                // Open in the pill, the face has faded out and the panel's own close button sits where it
                // was; standing aside lets that button take the pointer, as the control center's and the
                // notifications' do. In the notch the face itself is the close action.
                enabled: root.lent || !root.opened
                cursorShape: root.ready || root.opened ? Qt.PointingHandCursor : Qt.ArrowCursor
                onContainsMouseChanged: if (!pressed) root.aimHover(containsMouse)
                onPressed: root.toggle()
                onReleased: root.aimHover(containsMouse)
            }
        }
    }
}
