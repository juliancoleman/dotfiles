import QtQuick
import "../Common"
import "../Status"

// A subpage's header: a chevron and the page's title, returning to the page it came from. Hover lifts a box
// behind both.
HoverButton {
    id: back

    property string title: ""

    width: row.width + Theme.px(12)
    height: Theme.buttonSize
    label: I18n.tr("Back")

    Row {
        id: row
        x: Theme.panelHeaderInset
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.px(4)

        StatusGlyph {
            anchors.verticalCenter: parent.verticalCenter
            width: Theme.px(14)
            height: width
            icon: "chevron-left"
        }

        PanelTitle {
            anchors.verticalCenter: parent.verticalCenter
            text: back.title
        }
    }
}
