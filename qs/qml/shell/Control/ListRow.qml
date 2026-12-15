import QtQuick
import Quickshell.Widgets
import "../Common"
import "../Status"

// One entry in a list: a glyph, a title over a subtitle, a trailing mark.
Rectangle {
    id: row

    property string icon: ""
    // An application's own icon (a file URL or icon-theme path) in the glyph's place, for rows that are apps.
    property string image: ""
    readonly property bool marked: icon !== "" || image !== ""
    property int wifiBars: 3
    property string title: ""
    property string subtitle: ""
    property string trailing: ""
    property bool current: false
    property bool busy: false
    // A reading in 0..1 (a device's battery) ringed around the glyph, as the bar rings its own; NaN for none.
    property real level: NaN
    property color levelColor: Theme.textPrimary
    signal activated()
    // Optional glyph buttons left of the trailing mark, each `{ id, icon, label }`; their own clicks, not the
    // row's.
    property var actions: []
    signal actionTriggered(string id)
    // An item of the row's own between the text and the actions (an app's readings), as wide as it asks;
    // the text gives way to it.
    property Component aside: null
    property string motion: "spring"

    implicitHeight: Theme.listRowHeight
    radius: Theme.radiusInput
    // Fade the layer's alpha only; animating from "transparent" (black) passes through gray.
    color: hit.pressed ? Theme.press : hit.containsMouse || activeFocus ? Theme.lift : Theme.clear
    border.width: activeFocus ? Theme.line : 0
    border.color: Theme.today
    activeFocusOnTab: visible
    Accessible.role: Accessible.Button
    Accessible.name: title
    Accessible.description: subtitle
    Keys.onReturnPressed: activated()
    Keys.onEnterPressed: activated()
    Keys.onSpacePressed: activated()

    Behavior on color {
        Settle {
            motion: row.motion
            factor: Theme.hoverFade
        }
    }

    MouseArea {
        id: hit
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: row.activated()
    }

    // Rows without an icon start their text where the icon would. A ringed glyph shrinks inside its ring;
    // the slot keeps its width so every row's text starts on one line.
    Item {
        id: glyph
        readonly property bool ringed: !isNaN(row.level)
        anchors.left: parent.left
        anchors.leftMargin: Theme.px(10)
        anchors.verticalCenter: parent.verticalCenter
        visible: row.marked
        width: row.marked ? Theme.px(16) : 0
        height: Theme.px(16)

        StatusArc {
            anchors.centerIn: parent
            width: Theme.px(24)
            height: width
            visible: glyph.ringed
            lineWidth: Theme.lineStrong
            value: glyph.ringed ? row.level : 0
            fillColor: row.levelColor

            Behavior on value {
                Settle {
                    motion: row.motion
                }
            }
        }

        StatusGlyph {
            anchors.centerIn: parent
            width: glyph.ringed ? Theme.px(11) : Theme.px(16)
            height: width
            icon: row.icon
            wifiBars: row.wifiBars
            ink: row.current ? Theme.today : Theme.textPrimary
        }

        IconImage {
            anchors.centerIn: parent
            visible: row.image !== ""
            implicitSize: Theme.px(18)
            asynchronous: true
            source: row.image
        }
    }

    Column {
        anchors.left: glyph.right
        anchors.leftMargin: row.marked ? Theme.px(10) : 0
        anchors.right: asideSlot.active ? asideSlot.left : actionRow.visible ? actionRow.left : mark.left
        anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        spacing: 1

        Text {
            width: parent.width
            text: row.title
            color: Theme.textPrimary
            elide: Text.ElideRight
            font.family: Theme.fontFamily
            font.pixelSize: Theme.textBody
            font.weight: row.current ? Theme.fontWeightStrong : Font.Normal
        }

        Text {
            width: parent.width
            text: row.subtitle
            visible: text !== ""
            color: Theme.textSecondary
            elide: Text.ElideRight
            font.family: Theme.fontFamily
            font.pixelSize: Theme.textCaption
        }
    }

    Loader {
        id: asideSlot
        anchors.right: actionRow.visible ? actionRow.left : mark.left
        anchors.rightMargin: Theme.px(4)
        anchors.verticalCenter: parent.verticalCenter
        active: row.aside !== null
        sourceComponent: row.aside
    }

    Row {
        id: actionRow
        anchors.right: mark.left
        anchors.rightMargin: row.trailing !== "" ? Theme.px(6) : 0
        anchors.verticalCenter: parent.verticalCenter
        visible: row.actions.length > 0

        Repeater {
            model: row.actions

            HoverButton {
                id: actionButton
                required property var modelData
                width: Theme.buttonSize
                height: Theme.buttonSize
                motion: row.motion
                label: modelData.label
                onActivated: row.actionTriggered(actionButton.modelData.id)

                StatusGlyph {
                    anchors.centerIn: parent
                    width: Theme.px(12)
                    height: Theme.px(12)
                    icon: actionButton.modelData.icon
                    ink: actionButton.hovered || actionButton.activeFocus ? Theme.textPrimary : Theme.textSecondary
                }
            }
        }
    }

    StatusGlyph {
        id: mark
        anchors.right: parent.right
        anchors.rightMargin: Theme.px(10)
        anchors.verticalCenter: parent.verticalCenter
        width: row.trailing !== "" ? 14 : 0
        height: 14
        visible: row.trailing !== ""
        icon: row.trailing
        ink: row.trailing === "check" ? Theme.today : Theme.textSecondary
        opacity: row.busy ? 0.4 + 0.6 * pulse.value : 1

        QtObject {
            id: pulse
            property real value: 1
        }

        SequentialAnimation {
            running: row.busy
            loops: Animation.Infinite
            onStopped: pulse.value = 1
            NumberAnimation { target: pulse; property: "value"; from: 1; to: 0; duration: Theme.pulseBeat; easing.type: Easing.InOutSine }
            NumberAnimation { target: pulse; property: "value"; from: 0; to: 1; duration: Theme.pulseBeat; easing.type: Easing.InOutSine }
        }
    }
}
