import QtQuick

// The shell's plain button: whatever is put inside it, on a box that lifts under the pointer, deepens when
// pressed and takes an outline with the keyboard's focus. Return, Enter and Space press it. Every button
// that is not a tile or a row is one of these.
Item {
    id: button

    property string motion: "spring"
    // What a screen reader calls it.
    property string label: ""
    // A circle rather than a rounded box.
    property bool round: false
    // Filled the way an "on" knob is, instead of lifting under the pointer.
    property bool on: false
    // A hairline around it at rest, the way an "off" knob has.
    property bool outlined: false
    // Whether Tab stops here.
    property bool focusable: true
    // The box sits this far inside the target.
    property real inset: 0
    // The target reaches this far past the box.
    property real reach: 0
    readonly property bool hovered: hit.containsMouse
    readonly property bool pressed: hit.pressed
    default property alias content: holder.data
    signal activated()

    activeFocusOnTab: focusable && visible
    Accessible.role: Accessible.Button
    Accessible.name: label
    Accessible.onPressAction: activated()
    Keys.onReturnPressed: activated()
    Keys.onEnterPressed: activated()
    Keys.onSpacePressed: activated()

    Rectangle {
        anchors.fill: parent
        anchors.margins: button.inset
        radius: button.round ? width / 2 : Theme.radiusInput
        color: button.on ? Theme.today : button.pressed ? Theme.press : button.hovered ? Theme.lift : Theme.clear
        border.width: button.activeFocus || (button.outlined && !button.on) ? Theme.line : 0
        border.color: !button.activeFocus ? Theme.stroke : button.on ? Theme.textPrimary : Theme.today

        Behavior on color {
            Settle {
                motion: button.motion
                factor: Theme.hoverFade
            }
        }
    }

    Item {
        id: holder
        anchors.fill: parent
    }

    MouseArea {
        id: hit
        anchors.fill: parent
        anchors.margins: -button.reach
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: button.activated()
    }
}
