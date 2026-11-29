import QtQuick
import ".."
import "../Common"
import "../Clock"
import "../Control"
import "../Status"

// The notification circle drops out of the clock's leading end and grows into this panel. It holds its
// corner (nearest the clock and the screen edge) while the housing opens away from both; that growing is
// PanelHousing's. A new arrival also peeks out of the circle as a single card.
PanelHousing {
    id: root

    property int mediaDwell: 2500

    // A new arrival peeks out of the circle as a single card, unless Do Not Disturb is on or another
    // panel on this bar is using the space (quiet). Peeking never takes keyboard focus.
    property bool peeking: false
    property bool quiet: false
    property int peekDwell: 5000
    property int peekId: -1
    readonly property bool peekMode: peeking && !opened
    readonly property alias badge: badge

    // Lent to the notch, the panel opens in the calendar's place and lays out like the control center.
    readonly property bool headerBottom: lent ? edge === "bottom" : anchorBottom
    readonly property bool mirrored: !lent && anchorRight

    // Media and count sit inset in the circle; the notch's leading pad is measured to them.
    readonly property real inset: Theme.px(4)

    readonly property real listMax: Theme.px(330)
    readonly property real listContent: Math.min(listMax, list.implicitHeight)
    property real shownContent: listContent
    Behavior on shownContent {
        enabled: root.opened
        Move {
            motion: root.motion
        }
    }
    readonly property real fullHeight: diameter + Theme.panelHeaderGap + shownContent + pad
    // The pop-up's one notification is drawn bare, the panel standing in for its card, so its content sits
    // on the panel's gutter; the row's own inset is taken back out of the panel's pad. Lent to the notch the
    // panel has no pad and the clock's slot clips at its edge, so the row gives back no more than its knob and
    // dismiss button keep clear of its own edge; any more and they're cut off.
    readonly property real peekInset: Math.max(pad - peekRow.inset, -Math.min(Theme.knobInset, Theme.tileGap))
    readonly property real peekWidth: panelWidth - peekInset * 2
    readonly property real peekHeight: lent ? peekRow.implicitHeight + peekInset * 2
        : Math.max(diameter, peekRow.implicitHeight + peekInset * 2)
    // Tallest the panel gets, with any circle up to 40 across: a constant, since the window is sized from
    // it and a layer-shell resize mid-animation drops a frame.
    readonly property real reserveHeight: Theme.px(40) + Theme.panelHeaderGap + listMax + Theme.panelPad + Theme.px(40)
    readonly property real reserveWidth: Theme.px(298) + Theme.panelPad * 2

    // Only cross-fades between a showing peek and the full list; opening straight into a peek must not
    // flash the full header on the way.
    property real fullFade: peekMode ? 0 : 1
    Behavior on fullFade {
        enabled: root.openP > 0.01
        Settle {
            motion: root.motion
        }
    }

    // The circle sits before the clock: to its left along a top/bottom bar, above it along a side bar.
    beforeClock: true
    present: NotificationService.count > 0
    canOpen: present
    showing: opened || peeking
    panelWidth: Theme.px(298) + pad * 2
    panelHeight: peekMode ? peekHeight : fullHeight
    Behavior on panelHeight {
        enabled: root.openP > 0.01
        Move {
            motion: root.motion
        }
    }
    label: opened ? I18n.tr("Close notifications") : I18n.tr("Notifications")

    onQuietChanged: if (quiet) endPeek()
    onOpening: peeking = false
    onClosing: peeking = false

    function peek() {
        if (opened || quiet || ClockConfig.doNotDisturb || !newest)
            return
        peekId = newest.id
        peeking = true
        peekTimer.restart()
        aimOpen(true)
        aimHover(false)
    }

    function endPeek() {
        if (!peeking)
            return
        peeking = false
        if (!opened) {
            aimOpen(false)
            aimHover(anchorHovered)
        }
    }

    // The peeked notification went away (dismissed, acted on, closed by its app): fold back rather than show
    // another.
    function checkPeek() {
        if (peeking && (!newest || newest.id !== peekId))
            endPeek()
    }

    // The newest notification's media shows first; after the dwell the circle settles on the count.
    // Do Not Disturb keeps the circle on the count.
    property bool showMedia: false
    readonly property var newest: NotificationService.newest
    onNewestChanged: {
        if (newest)
            reveal()
        Qt.callLater(checkPeek)
    }
    function reveal() {
        if (ClockConfig.doNotDisturb)
            return
        showMedia = true
        dwell.restart()
    }

    Connections {
        target: NotificationService
        function onArrived() {
            root.reveal()
            root.peek()
        }
    }

    Connections {
        target: ClockConfig
        function onDoNotDisturbChanged() {
            if (!ClockConfig.doNotDisturb)
                return
            root.showMedia = false
            root.endPeek()
        }
    }

    Timer {
        id: dwell
        interval: root.mediaDwell
        onTriggered: root.showMedia = false
    }

    Timer {
        id: peekTimer
        interval: root.peekDwell
        onTriggered: peekHover.hovered || root.anchorHovered ? restart() : root.endPeek()
    }

    // The peeking card.
    Item {
        anchors.fill: parent
        opacity: 1 - root.fullFade
        visible: opacity > 0.01
        enabled: root.peekMode

        HoverHandler { id: peekHover }

        NotificationRow {
            id: peekRow
            handle: root.newest
            notificationId: root.newest ? root.newest.id : -1
            motion: root.motion
            bare: true
            width: root.peekWidth
            x: root.peekInset
            y: root.lent || !root.anchorBottom ? root.peekInset : root.bodyItem.height - root.peekInset - height
        }
    }

    Item {
        id: header
        opacity: root.fullFade
        visible: opacity > 0.01
        x: root.pad + Theme.panelHeaderInset
        y: root.headerBottom ? root.bodyItem.height - root.diameter : 0
        width: root.bodyItem.width - (root.pad + Theme.panelHeaderInset) * 2
        height: root.diameter

        Row {
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: root.mirrored ? parent.right : undefined
            anchors.left: root.mirrored ? undefined : parent.left
            anchors.rightMargin: root.mirrored ? root.diameter - Theme.panelHeaderInset : 0
            anchors.leftMargin: root.mirrored || root.closeInAnchor ? 0 : root.diameter - Theme.panelHeaderInset
            spacing: Theme.tileGap

            PanelTitle {
                id: title
                text: I18n.tr("Notifications")
            }

            Text {
                anchors.baseline: title.baseline
                text: NotificationService.count
                color: Theme.textSecondary
                font.family: Theme.latinFontFamily
                font.pixelSize: Theme.textLabel
                font.features: { "tnum": 1 }
            }
        }

        PanelCloseButton {
            id: closeButton
            opened: root.openP
            motion: root.motion
            visible: !root.closeInAnchor
            label: I18n.tr("Close notifications")
            // Centered on the badge it replaces, whichever end of the panel that is.
            readonly property real anchorCenter: root.diameter / 2 - (root.pad + Theme.panelHeaderInset)
            triggerCenter: root.mirrored ? parent.width - anchorCenter : anchorCenter
            onActivated: root.close()
        }

        HoverButton {
            id: clear
            anchors.verticalCenter: parent.verticalCenter
            x: root.mirrored ? -Theme.panelHeaderInset : parent.width - width + Theme.panelHeaderInset
            width: clearLabel.implicitWidth + Theme.px(16)
            height: Theme.buttonSize
            motion: root.motion
            focusable: root.opened
            label: I18n.tr("Clear all")
            onActivated: NotificationService.clearAll()

            Text {
                id: clearLabel
                anchors.centerIn: parent
                text: I18n.tr("Clear all")
                color: Theme.textPrimary
                font.family: Theme.fontFamily
                font.pixelSize: Theme.textLabel
                font.weight: Font.Medium
            }
        }
    }

    MomentumFlickable {
        opacity: root.fullFade
        visible: opacity > 0.01
        x: root.pad
        y: root.headerBottom ? root.pad : root.diameter + Theme.panelHeaderGap
        width: root.bodyItem.width - root.pad * 2
        height: root.shownContent
        contentHeight: list.implicitHeight

        Column {
            id: list
            width: parent.width

            Repeater {
                model: NotificationService.model

                NotificationRow {
                    required property int index
                    ruled: index > 0
                    width: list.width
                    motion: root.motion
                }
            }
        }
    }

    anchor: Item {
        id: badge
        anchors.fill: parent

        readonly property real face: root.diameter - root.inset * 2
        readonly property var media: NotificationService.mediaFor(root.newest)

        Rectangle {
            id: face
            anchors.centerIn: parent
            width: badge.face
            height: badge.face
            radius: width / 2
            color: Theme.track
            // A critical arrival rings the circle in the danger mark: a warning state, not decoration.
            border.width: NotificationService.newestCritical ? 1.5 : 0
            border.color: Theme.dangerMark
            opacity: 1

            Item {
                anchors.fill: parent
                opacity: root.closeInAnchor ? 0 : root.showMedia ? 1 : 0
                visible: opacity > 0.01
                Behavior on opacity { Settle { motion: root.motion; factor: 0.72 } }

                NotificationPicture {
                    id: picture
                    anchors.fill: parent
                    anchors.margins: face.border.width
                    source: badge.media.source
                    logo: badge.media.logo
                    sourceSize: Qt.size(badge.face * 2, badge.face * 2)
                }

                StatusGlyph {
                    anchors.centerIn: parent
                    width: Theme.px(14)
                    height: Theme.px(14)
                    visible: !picture.visible
                    icon: "bell"
                }
            }

            StatusGlyph {
                anchors.centerIn: parent
                width: Theme.px(14)
                height: Theme.px(14)
                opacity: root.closeInAnchor ? 0 : root.showMedia ? 0 : 1
                visible: opacity > 0.01
                Behavior on opacity { Settle { motion: root.motion; factor: 0.72 } }
                icon: ClockConfig.doNotDisturb ? "moon" : "bell"
            }
            CloseMark {
                anchors.centerIn: parent
                shown: root.closeInAnchor
                motion: root.motion
            }
        }

        // The count rides on the bell's corner so it never reads as a workspace number.
        Rectangle {
            x: badge.width - width - 1
            y: 1
            width: Math.max(height, count.implicitWidth + Theme.tileGap)
            height: Theme.px(13)
            radius: height / 2
            color: Theme.today
            opacity: root.closeInAnchor || ClockConfig.doNotDisturb ? 0 : 1
            visible: opacity > 0.01
            Behavior on opacity { Settle { motion: root.motion; factor: 0.72 } }

            Text {
                id: count
                anchors.centerIn: parent
                text: NotificationService.count > 99 ? "99+" : NotificationService.count
                color: Theme.todayInk
                font.family: Theme.latinFontFamily
                font.pixelSize: Theme.px(9)
                font.weight: Font.DemiBold
                font.features: { "tnum": 1 }
            }
        }
    }
}
