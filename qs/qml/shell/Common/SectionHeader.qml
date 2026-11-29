import QtQuick

// The caption over a section: a sentence-case caption written on a rule, with an optional word at the
// far end of the line saying which (a day, a place).
Item {
    id: header

    property string text: ""
    property string detail: ""

    implicitWidth: label.implicitWidth + (detail !== "" ? Theme.px(8) + trailing.implicitWidth : 0)
    implicitHeight: label.implicitHeight + Theme.px(4) + Theme.line

    Text {
        id: label
        anchors.left: parent.left
        anchors.right: trailing.left
        anchors.rightMargin: header.detail !== "" ? Theme.px(8) : 0
        text: header.text
        elide: Text.ElideRight
        color: Theme.textSecondary
        font.family: Theme.fontFamily
        font.pixelSize: Theme.textCaption
        font.weight: Font.Normal
    }

    Text {
        id: trailing
        anchors.right: parent.right
        text: header.detail
        color: Theme.textSecondary
        font: label.font
    }

    Rule {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        implicitHeight: Theme.line
    }
}
