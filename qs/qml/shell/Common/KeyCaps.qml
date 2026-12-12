import QtQuick

// A key binding, one cap per key: what to press for the action it stands beside.
Row {
    id: caps

    property var keys: []

    spacing: Theme.px(3)

    Repeater {
        model: caps.keys

        Rectangle {
            required property string modelData

            width: Math.max(height, label.implicitWidth + Theme.px(10))
            height: Theme.px(18)
            radius: Theme.px(4)
            color: Theme.clear
            border.width: Theme.line
            border.color: Theme.stroke

            Text {
                id: label
                anchors.centerIn: parent
                text: parent.modelData
                color: Theme.textSecondary
                font.family: Theme.fontFamily
                font.pixelSize: Theme.textCaption
            }
        }
    }
}
