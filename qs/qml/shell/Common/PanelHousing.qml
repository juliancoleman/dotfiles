import QtQuick

// What the control center, the notifications and the weather share: an anchor resting in the bar that
// grows into a panel and folds back. Closed it is the anchor alone, a circle or capsule of the bar's
// surface; opening, that surface grows away from the clock and the screen edge until it holds the panel,
// with the anchor's corner staying put. Docked into the notch (`lent`), the anchor rides in a slot the
// clock provides and the panel opens in the calendar's place, so both live in the clock's housing.
//
// A panel is this with two things put in: what the anchor shows (`anchor`) and the panel itself (the
// children). It says how big each is; everything about growing, corners, hover and lending is here.
Item {
    id: root

    // ── The bar it sits in ────────────────────────────────────────────────────────────────────────────
    property string edge: "right"
    property real diameter: 34
    // 0 a pill on its own, 1 fused into the notch: the corners facing the clock and the screen square off.
    property real attach: 0
    property string motion: "easeOut"
    // Before the clock (to its left along a top or bottom bar, above it along a side bar) or after it.
    property bool beforeClock: false
    readonly property bool alongY: edge === "left" || edge === "right"
    // Which corner of the open panel the anchor holds: the one nearest the clock and the screen edge.
    readonly property bool anchorRight: beforeClock ? (alongY ? edge === "right" : true) : edge === "right"
    readonly property bool anchorBottom: beforeClock ? (alongY ? true : edge === "bottom") : edge === "bottom"

    // ── Lent to the notch ─────────────────────────────────────────────────────────────────────────────
    property bool docked: false
    property Item anchorSlot: null
    property Item bodySlot: null
    readonly property bool lent: docked && !!anchorSlot && !!bodySlot
    // Lent and open, the anchor itself is the close action.
    readonly property bool closeInAnchor: lent && opened
    // Whether it keeps its resting size while lent (the slot is measured from it) or takes none.
    property bool sizedWhenLent: false

    // ── State ─────────────────────────────────────────────────────────────────────────────────────────
    property bool opened: false
    // Open, or otherwise showing its panel; a panel with a second way of showing binds this.
    property bool showing: opened
    // Whether a click may open it, and whether it answers the pointer at all.
    property bool canOpen: true
    property bool hoverable: true
    // In the bar at all; a panel that comes and goes binds this, and `presence` follows it.
    property bool present: true
    property real presence: 1
    property real openProgress: 0
    property real hoverProgress: 0
    readonly property real presenceP: Math.max(0, presence)
    readonly property real openP: Math.max(0, openProgress)
    readonly property real hoverP: Math.max(0, hoverProgress)
    readonly property real zoom: 1 + hoverP * (1 - Math.min(1, openP)) * (Theme.hoverZoom - 1)
    readonly property bool pointerDown: anchorHit.pressed
    readonly property bool anchorHovered: anchorHit.containsMouse && (hoverable || opened)

    // ── Sizes the panel supplies ──────────────────────────────────────────────────────────────────────
    property real anchorWidth: diameter
    property real anchorHeight: diameter
    // Pad past the anchor along the bar, grown in while fusing so docking into the clock lands flush.
    property real endPad: 0
    property real panelWidth: 0
    property real panelHeight: 0
    // Lent to the notch, the clock's housing supplies the gutter.
    readonly property real pad: lent ? 0 : Theme.panelPad
    readonly property real restWidth: anchorWidth + (alongY ? 0 : endPad)
    readonly property real restHeight: anchorHeight + (alongY ? endPad : 0)
    readonly property real housingWidth: lent ? 0 : restWidth + (panelWidth - restWidth) * openP
    readonly property real housingHeight: lent ? 0 : restHeight + (panelHeight - restHeight) * openP

    // ── What goes in ──────────────────────────────────────────────────────────────────────────────────
    default property alias content: bodyItem.data
    property alias anchor: anchorItem.data
    readonly property alias bodyItem: bodyItem
    readonly property alias anchorItem: anchorItem
    property alias housingItem: housing
    // How the anchor fades: out as the panel opens over it, unless lent, where it stays in its slot.
    property real anchorOpacity: lent ? Math.min(1, presenceP) : 1 - Math.min(1, openP)
    // The closed housing clips to its shape; one whose resting content pokes out waits until it opens.
    property bool clipClosed: true
    property int anchorCursor: Qt.PointingHandCursor
    // What a screen reader calls the anchor.
    property string label: ""

    signal opening()
    signal closing()
    // The panel has finished folding away.
    signal folded()

    implicitWidth: lent && sizedWhenLent ? restWidth : lent ? 0 : housingWidth
    implicitHeight: lent && sizedWhenLent ? restHeight : lent ? 0 : housingHeight
    width: implicitWidth
    height: implicitHeight

    function open() {
        if (opened || !canOpen)
            return
        opened = true
        opening()
        aimOpen(true)
        aimHover(false)
    }

    function close() {
        if (!showing)
            return
        opened = false
        closing()
        aimOpen(false)
        aimHover(anchorHit.containsMouse)
    }

    function toggle() {
        if (opened)
            close()
        else
            open()
    }

    function aimOpen(next) {
        openEase.aim(next ? 1 : 0)
    }

    function aimHover(next) {
        hoverEase.aim(next && hoverable && !showing ? 1 : 0)
    }

    // The housing's corner radius: the anchor's roundness closed, the panel's open. Corners on the screen
    // edge, and those facing the clock, square off as the anchor fuses into the notch.
    function corner(outer, facingClock) {
        const radius = Math.min(anchorWidth, anchorHeight) / 2 * (1 - Math.min(1, openP)) + Theme.radius * openP
        return outer || facingClock ? radius * (1 - Math.max(0, Math.min(1, attach))) : radius
    }

    onPresentChanged: {
        presenceEase.aim(present ? 1 : 0)
        if (!present)
            close()
    }
    Component.onCompleted: presence = present ? 1 : 0

    Tween {
        id: openEase
        target: root
        property: "openProgress"
        motion: root.motion
        onStopped: if (!root.opened) root.folded()
    }

    Tween {
        id: hoverEase
        target: root
        property: "hoverProgress"
        motion: root.motion
    }

    Tween {
        id: presenceEase
        target: root
        property: "presence"
        motion: root.motion
        duration: Theme.durationFor(root.motion) * 1.4
    }

    Rectangle {
        id: housing
        visible: !root.lent && root.presenceP > 0.001
        width: root.lent ? root.width : root.housingWidth
        height: root.lent ? root.height : root.housingHeight
        x: root.anchorRight ? root.width - width : 0
        y: root.anchorBottom ? root.height - height : 0
        scale: root.zoom
        transformOrigin: root.anchorRight
            ? (root.anchorBottom ? Item.BottomRight : Item.TopRight)
            : (root.anchorBottom ? Item.BottomLeft : Item.TopLeft)
        color: Theme.surface
        clip: root.clipClosed || root.openP > 0.001
        // The corner facing the clock: the leading ones for an anchor after it, the trailing ones before.
        topLeftRadius: root.corner(root.edge === "top" || root.edge === "left", !root.beforeClock)
        topRightRadius: root.corner(root.edge === "top" || root.edge === "right", root.beforeClock !== root.alongY)
        bottomLeftRadius: root.corner(root.edge === "bottom" || root.edge === "left", root.beforeClock === root.alongY)
        bottomRightRadius: root.corner(root.edge === "bottom" || root.edge === "right", root.beforeClock)

        // The panel. Lent, an anchor before the clock centers it in the slot and hangs it from the bar's side.
        Item {
            id: bodyItem
            parent: root.lent ? root.bodySlot : housing
            width: root.panelWidth
            height: root.panelHeight
            x: root.lent ? (root.beforeClock ? (parent.width - width) / 2 : 0)
                : root.anchorRight ? housing.width - width : 0
            y: root.lent ? (root.beforeClock && root.edge === "bottom" ? parent.height - height : 0)
                : root.anchorBottom ? housing.height - height : 0
            opacity: Math.min(1, root.openP)
            visible: root.openP > 0.001
            enabled: root.showing
        }

        // The anchor, on top of the panel and holding its corner.
        Item {
            id: anchorItem
            parent: root.lent ? root.anchorSlot : housing
            width: root.anchorWidth
            height: root.anchorHeight
            x: root.lent ? (root.beforeClock ? (parent.width - width) / 2 : 0)
                : root.anchorRight ? housing.width - width : 0
            y: root.lent ? (root.beforeClock ? (parent.height - height) / 2 : 0)
                : root.anchorBottom ? housing.height - height : 0
            opacity: root.anchorOpacity
            Accessible.role: Accessible.Button
            Accessible.name: root.label

            // Open in the pill, the anchor has faded out and the panel's own close button sits where it
            // was; standing aside lets that button take the pointer. Lent, the anchor itself closes.
            MouseArea {
                id: anchorHit
                anchors.fill: parent
                z: 1
                hoverEnabled: true
                enabled: root.lent || !root.opened
                cursorShape: root.anchorCursor
                onContainsMouseChanged: if (!pressed) root.aimHover(containsMouse)
                onPressed: root.toggle()
                onReleased: root.aimHover(containsMouse)
            }
        }
    }
}
