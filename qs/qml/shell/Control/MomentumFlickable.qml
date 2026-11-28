import QtQuick
import "../Common"

// A Flickable that scrolls the way every list in the shell does; the wheel and touchpad handling is
// Common/WheelScroll.
Flickable {
    id: root

    // A sideways scroller takes a touchpad's horizontal swipe, and a mouse wheel since it has no other axis.
    property bool horizontal: false
    readonly property alias scroller: scroller

    clip: true
    boundsBehavior: Flickable.StopAtBounds
    flickableDirection: horizontal ? Flickable.HorizontalFlick : Flickable.VerticalFlick
    flickDeceleration: 1800
    maximumFlickVelocity: 5000

    WheelScroll {
        id: scroller
        view: root
        horizontal: root.horizontal
    }
}
