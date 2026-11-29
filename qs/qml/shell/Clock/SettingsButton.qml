import QtQuick
import "../Common"
import "../Status"

// A bare glyph in a header. Hover lays a small box behind it, press deepens it. A toggle that is `on`
// becomes the filled accent disc a Knob uses.
HoverButton {
    id: button

    property real opened: 1
    property string icon: "settings"
    property bool toggle: false

    label: I18n.tr("Settings")
    round: on
    // Reaches into the gap between neighboring header buttons, so the target outgrows the glyph.
    reach: 3
    implicitWidth: Theme.buttonSize
    implicitHeight: implicitWidth
    opacity: Math.max(opened, activeFocus ? 1 : 0)
    focusable: opened > 0.85
    enabled: opened > 0.45 || activeFocus
    Accessible.checkable: toggle
    Accessible.checked: on

    StatusGlyph {
        anchors.centerIn: parent
        width: Theme.buttonIconSize
        height: width
        icon: button.icon
        ink: button.on ? Theme.todayInk : Theme.textPrimary
    }
}
