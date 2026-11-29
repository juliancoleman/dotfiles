import QtQuick
import "../Common"

// A calendar header's previous/next month button, widening in as the calendar opens: a guillemet in a
// hover box.
HoverButton {
    id: arrow

    required property Item clock
    property int delta: -1
    property real opened: 0

    width: Theme.buttonSize * opened
    // Taller than the header's line it is centered on, by a pixel or two each way.
    height: Theme.buttonSize
    inset: 1
    opacity: Math.max(opened, activeFocus ? 1 : 0)
    focusable: opened > 0.85
    enabled: opened > 0.45 || activeFocus
    label: delta < 0 ? I18n.tr("Previous month") : I18n.tr("Next month")
    onActivated: clock.shiftMonth(delta)

    Text {
        anchors.centerIn: parent
        text: arrow.delta < 0 ? "‹" : "›"
        color: Theme.textPrimary
        font.family: Theme.fontFamily
        font.pixelSize: Theme.textTitle
        font.weight: Font.Medium
    }
}
