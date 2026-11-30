import QtQuick
import Quickshell
import Quickshell.Services.Notifications
import "../Common"
import "../Status"

Item {
    id: row

    required property var handle
    required property int notificationId
    property string motion: "easeOut"
    property bool expanded: false
    // Alone in the pop-up the row is the panel's whole page, so it takes no hover box of its own.
    property bool bare: false
    // Stacked in the list, every row but the first draws the rule above it.
    property bool ruled: false
    readonly property real inset: Theme.px(10)

    readonly property bool critical: !!handle && handle.urgency === NotificationUrgency.Critical
    readonly property var namedActions: handle ? handle.actions.filter(a => a.identifier !== "default") : []
    readonly property bool hasDefault: !!handle && handle.actions.some(a => a.identifier === "default")
    readonly property bool hovered: hit.containsMouse || close.hovered || actionHover.hovered
    readonly property var media: NotificationService.mediaFor(handle)


    implicitHeight: content.implicitHeight + inset * 2
    activeFocusOnTab: visible
    Accessible.role: Accessible.Button
    Accessible.name: handle ? handle.summary : ""
    Accessible.description: handle ? handle.body : ""
    Keys.onReturnPressed: activate()
    Keys.onEnterPressed: activate()
    Keys.onSpacePressed: activate()
    Keys.onDeletePressed: NotificationService.dismiss(notificationId)

    // Acting on a notification goes to the app it came from: the app is told (it shows the conversation),
    // and its window is brought forward, which the app cannot do for itself.
    function activate() {
        if (!handle)
            return
        // Read first: acting on a notification may end it.
        const id = String(handle.desktopEntry || "")
        const name = String(handle.appName || "")
        const entry = (id !== "" ? DesktopEntries.byId(id) : null)
            || (name !== "" ? DesktopEntries.heuristicLookup(name) : null)
        if (hasDefault)
            NotificationService.invoke(notificationId, "default")
        AppWindows.raise([id, name].concat(AppWindows.namesFor(entry)))
    }

    Rule {
        visible: row.ruled && !row.bare
        width: parent.width
    }

    // The hover box.
    Rectangle {
        anchors.fill: parent
        anchors.topMargin: row.ruled ? 1 : 0
        radius: Theme.radiusInput
        color: row.bare ? Theme.clear : hit.pressed ? Theme.press : row.hovered ? Theme.lift : Theme.clear
        border.width: row.activeFocus ? Theme.line : 0
        border.color: Theme.today

        Behavior on color {
            Settle {
                motion: row.motion
                factor: Theme.hoverFade
            }
        }
    }

    // Critical is a warning state: a danger tick at the leading edge, not a tinted row. The mark is the
    // danger color made to read as a 2px line on the page.
    Rectangle {
        visible: row.critical
        x: 0
        y: row.inset
        width: Theme.px(2)
        height: row.height - row.inset * 2
        color: Theme.dangerMark
    }

    MouseArea {
        id: hit
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: row.hasDefault ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: row.activate()
    }

    // The app's mark: an off knob's outline, filled by a picture the notification carries, or holding the
    // app's logo.
    Rectangle {
        id: badge
        x: Theme.knobInset
        y: Theme.knobInset
        width: Theme.knobSize
        height: Theme.knobSize
        radius: width / 2
        color: Theme.clear
        border.width: picture.visible && !picture.logo ? 0 : Theme.line
        border.color: Theme.stroke

        NotificationPicture {
            id: picture
            anchors.fill: parent
            source: row.media.source
            logo: row.media.logo
            sourceSize: Qt.size(Theme.knobSize * 2, Theme.knobSize * 2)
        }

        StatusGlyph {
            anchors.centerIn: parent
            width: Theme.buttonIconSize
            height: Theme.buttonIconSize
            visible: !picture.visible
            icon: "bell"
            ink: Theme.textPrimary
        }
    }

    Column {
        id: content
        x: badge.x + badge.width + Theme.knobGap
        y: row.inset
        width: row.width - x - Theme.px(34)
        spacing: Theme.px(2)

        Text {
            width: parent.width
            visible: text !== ""
            text: row.handle ? row.handle.appName : ""
            color: Theme.textSecondary
            elide: Text.ElideRight
            font.family: Theme.fontFamily
            font.pixelSize: Theme.textCaption
        }

        Text {
            width: parent.width
            text: row.handle ? row.handle.summary : ""
            color: Theme.textPrimary
            elide: Text.ElideRight
            maximumLineCount: 1
            font.family: Theme.fontFamily
            font.pixelSize: Theme.textBody
            font.weight: Theme.fontWeightStrong
        }

        Text {
            id: body
            width: parent.width
            text: row.handle ? row.handle.body : ""
            visible: text !== ""
            color: Theme.textSecondary
            wrapMode: Text.Wrap
            elide: Text.ElideRight
            maximumLineCount: row.expanded ? 100 : 3
            textFormat: Text.PlainText
            font.family: Theme.fontFamily
            font.pixelSize: Theme.textLabel
            lineHeight: 1.1
        }

        Text {
            id: more
            visible: (body.truncated || row.expanded)
            text: row.expanded ? I18n.tr("Show less") : I18n.tr("Show more")
            color: moreHit.containsMouse ? Theme.textPrimary : Theme.today
            font.family: Theme.fontFamily
            font.pixelSize: Theme.textCaption
            font.weight: Font.Medium

            MouseArea {
                id: moreHit
                anchors.fill: parent
                anchors.margins: -Theme.px(4)
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: row.expanded = !row.expanded
            }
        }

        Flow {
            width: parent.width
            visible: row.namedActions.length > 0
            topPadding: Theme.px(4)
            spacing: Theme.tileGap

            HoverHandler { id: actionHover }

            Repeater {
                model: row.namedActions

                HoverButton {
                    id: action
                    required property var modelData
                    width: caption.implicitWidth + Theme.px(20)
                    height: Theme.buttonSize
                    motion: row.motion
                    label: modelData.text
                    onActivated: modelData.invoke()

                    Text {
                        id: caption
                        anchors.centerIn: parent
                        text: action.modelData.text
                        color: Theme.textPrimary
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.textLabel
                        font.weight: Font.Normal
                    }
                }
            }
        }
    }

    // Not an X: that closes a panel you opened. This clears the notification, wherever it is shown.
    HoverButton {
        id: close
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Theme.tileGap
        width: Theme.buttonSize
        height: Theme.buttonSize
        motion: row.motion
        round: true
        opacity: row.hovered || activeFocus || row.activeFocus ? 1 : 0.55
        label: I18n.tr("Dismiss")
        onActivated: NotificationService.dismiss(row.notificationId)

        StatusGlyph {
            anchors.centerIn: parent
            width: Theme.px(12)
            height: Theme.px(12)
            icon: "check"
        }
    }
}
