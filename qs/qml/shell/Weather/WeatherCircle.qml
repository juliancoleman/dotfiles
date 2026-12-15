import QtQuick
import ".."
import "../Clock"
import "../Common"
import "../Status"

// Condition and temperature, the way a menu bar shows them: side by side in a capsule along a top or
// bottom bar, stacked in a circle along a side bar. Rests before the notification circle (or the clock);
// docked into the notch it rides in a slot the clock provides. Clicked, it grows into the forecast panel,
// holding its corner nearest the clock and the screen edge. The growing is PanelHousing's.
PanelHousing {
    id: root

    // The clock's digit size, so a side-by-side temperature reads like the time.
    property int digitSize: Theme.horizontalDigit
    // Stacked in a side bar's circle, the reading sits at the size of the clock's AM/PM mark.
    property int periodSize: Theme.periodSize

    // Steps aside for anything that opens over its spot, like the notification panel in pill mode.
    property bool yielding: false
    // Waiting on its first reading, the face holds a dash and has no forecast to open.
    readonly property bool ready: !!WeatherService.current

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
        : Math.max(diameter, Math.round(2 * inset + iconSize + iconGap + temperature.implicitWidth))

    // Room the pill has to open into; lent to the notch, the clock's housing decides.
    property real maxPanelHeight: Infinity
    // As wide as the control center and the notifications.
    readonly property real contentWidth: Theme.px(298)
    // Tallest the panel gets; past it the forecast scrolls. A constant, like the control center's: the
    // window is sized from it, and a layer-shell resize mid-animation drops a frame.
    readonly property real reserveHeight: 560
    readonly property real reserveWidth: contentWidth + Theme.panelPad * 2

    // The capsule sits before the clock: to its left along a top/bottom bar, above it along a side bar.
    beforeClock: true
    present: WeatherService.expected && !yielding
    canOpen: present && ready
    hoverable: ready
    // The clock measures the slot it lends from this.
    sizedWhenLent: true
    anchorWidth: alongY ? diameter : body
    panelWidth: contentWidth + pad * 2
    panelHeight: panel.implicitHeight
    // The reading pokes past the circle's edge along a side bar until the panel opens.
    clipClosed: false
    anchorOpacity: Math.min(presenceP, lent ? 1 : 1 - openP)
    anchorCursor: ready || opened ? Qt.PointingHandCursor : Qt.ArrowCursor
    label: opened ? I18n.tr("Close weather") : ready ? WeatherService.condition + ", " + reading : I18n.tr("Weather")

    onOpening: {
        if (Date.now() - WeatherService.updatedAt > 5 * 60 * 1000)
            WeatherService.refresh()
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

    NumberAnimation {
        id: fade
        target: root
        property: "iconFade"
        to: 1
        duration: Theme.durationFor(root.motion) * 1.6
        easing.type: Easing.InOutQuad
    }

    // The same panel in the pill and the notch; in the pill the place row's close action sits on the
    // capsule's corner.
    WeatherPanel {
        id: panel
        width: parent.width
        motion: root.motion
        rowHeight: root.diameter
        pad: root.pad
        anchorWidth: root.lent ? 0 : root.anchorWidth
        anchorLeft: !root.lent && !root.anchorRight
        anchorBottom: !root.lent && root.anchorBottom
        maxHeight: Math.min(root.maxPanelHeight, root.reserveHeight - 40)
        closeInAnchor: root.closeInAnchor
        openProgress: root.openP
        onCloseRequested: root.close()
    }

    anchor: [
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
        },
        CloseMark {
            anchors.centerIn: parent
            shown: root.closeInAnchor
            motion: root.motion
        },
        TickerNumber {
            id: temperature
            x: root.alongY ? (parent.width - implicitWidth) / 2 : root.inset + root.iconSize + root.iconGap
            y: root.alongY ? parent.height - root.room - 1 - baselineOffset : (parent.height - implicitHeight) / 2
            value: WeatherService.stale ? NaN : WeatherService.degrees
            motion: root.motion
            fontPixelSize: root.labelSize
            fontWeight: root.alongY ? Font.DemiBold : Theme.clockFontWeight
            // The circle zooms with its housing on hover; only distance-field glyphs stay sharp through that.
            renderType: Text.QtRendering
            opacity: root.closeInAnchor ? 0 : 1
            Behavior on opacity {
                Settle { motion: root.motion }
            }
        }
    ]
}
