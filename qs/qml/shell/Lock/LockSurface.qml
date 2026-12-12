import QtQuick
import QtQuick.Effects
import ".."
import "../Common"
import "../Status"

// What one screen shows while the session is locked: the wallpaper out of focus under a veil of the page
// color (so the theme's inks read on it, Night or Paper), the date over a large clock, and below the middle
// a greeting, the password entry and whose session it is. Every screen shows the same entry (`context`).
Item {
    id: surface

    required property LockContext context
    readonly property string motion: ClockConfig.motion
    property real shake: 0
    // The entry is built at the prompt's sizes and grows with the screen, as the clock does, so it is not
    // lost under the clock on a tall screen.
    readonly property real entryScale: Math.max(1, Math.min(1.6, height / 900))

    readonly property string dateText: clock.now.toLocaleDateString(
        Qt.locale(I18n.qtLocale), I18n.japanese ? "M月d日 dddd" : "dddd, MMMM d")
    readonly property string greeting: {
        const hours = clock.now.getHours()
        return hours < 5 ? I18n.tr("Welcome back")
            : hours < 12 ? I18n.tr("Good morning")
            : hours < 17 ? I18n.tr("Good afternoon")
            : hours < 22 ? I18n.tr("Good evening")
            : I18n.tr("Welcome back")
    }
    // The line over the entry: how long the next try must wait, why the last was refused, what PAM has to
    // say, or that a check is running. `alert` writes it on the danger fill.
    readonly property string status: context.held ? I18n.tr("Try again in %1 s").arg(context.holdSeconds)
        : context.notice !== "" ? context.notice
        : context.checking ? I18n.tr("Checking…") : ""
    readonly property bool alert: (context.refused || context.held) && status !== ""
    // Something is typed and it would be taken now.
    readonly property bool ready: context.text.length > 0 && !context.held

    function refocus() {
        input.forceActiveFocus()
    }

    Component.onCompleted: refocus()
    onVisibleChanged: if (visible) refocus()

    Connections {
        target: surface.context
        function onRefusalsChanged() {
            shakeAnim.restart()
            surface.refocus()
        }
        function onTextChanged() {
            if (input.text !== surface.context.text)
                input.text = surface.context.text
        }
    }

    // The prompt's refusal shake (Secure/SecurePrompt): a fixed shape, its length scaled by the setting.
    SequentialAnimation {
        id: shakeAnim
        NumberAnimation { target: surface; property: "shake"; to: -8; duration: Theme.durationFor(surface.motion) * 0.18; easing.type: Easing.OutQuad }
        NumberAnimation { target: surface; property: "shake"; to: 7; duration: Theme.durationFor(surface.motion) * 0.28; easing.type: Easing.InOutQuad }
        NumberAnimation { target: surface; property: "shake"; to: -4; duration: Theme.durationFor(surface.motion) * 0.24; easing.type: Easing.InOutQuad }
        NumberAnimation { target: surface; property: "shake"; to: 0; duration: Theme.durationFor(surface.motion) * 0.22; easing.type: Easing.OutQuad }
    }

    // A running check pulses the submit button.
    QtObject {
        id: pulse
        property real value: 1
    }

    SequentialAnimation {
        running: surface.context.checking && surface.visible
        loops: Animation.Infinite
        onStopped: pulse.value = 1
        NumberAnimation { target: pulse; property: "value"; from: 1; to: 0; duration: Theme.pulseBeat; easing.type: Easing.InOutSine }
        NumberAnimation { target: pulse; property: "value"; from: 0; to: 1; duration: Theme.pulseBeat; easing.type: Easing.InOutSine }
    }

    // The background is one cached picture: nothing in it changes after the wallpaper has faded in, and a
    // blur redone for every frame of a rolling digit costs the roll its frames.
    Item {
        anchors.fill: parent
        layer.enabled: true

        Rectangle {
            anchors.fill: parent
            color: Theme.surface
        }

        // Decoded small: it is only ever shown out of focus, and a small picture blurs for almost nothing.
        Image {
            id: picture
            anchors.fill: parent
            visible: false
            source: Matugen.wallpaper !== "" ? "file://" + Matugen.wallpaper : ""
            sourceSize.width: 960
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
        }

        MultiEffect {
            anchors.fill: picture
            source: picture
            opacity: picture.status === Image.Ready ? 1 : 0
            blurEnabled: true
            blur: 1
            blurMax: 32
            autoPaddingEnabled: false

            Behavior on opacity {
                Settle { motion: surface.motion }
            }
        }

        Rectangle {
            anchors.fill: parent
            color: Qt.alpha(Theme.surface, 0.55)
        }
    }

    MouseArea {
        anchors.fill: parent
        onPressed: surface.refocus()
    }

    Column {
        anchors.horizontalCenter: parent.horizontalCenter
        y: Math.round(surface.height * 0.12)
        spacing: Math.round(surface.height * 0.004)

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: surface.dateText
            color: Theme.textPrimary
            font.family: Theme.fontFamily
            font.pixelSize: Math.max(Theme.textStrong, Math.round(surface.height * 0.024))
            font.weight: Theme.fontWeightStrong
        }

        LockClock {
            id: clock
            anchors.horizontalCenter: parent.horizontalCenter
            width: implicitWidth
            height: implicitHeight
            digitSize: Math.max(Theme.textHero, Math.round(surface.height * 0.13))
        }
    }

    Column {
        anchors.horizontalCenter: parent.horizontalCenter
        y: Math.round(surface.height * 0.62)
        width: Theme.px(288)
        spacing: Theme.px(6)
        scale: surface.entryScale
        transformOrigin: Item.Top

        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: surface.greeting
            color: Theme.textPrimary
            font.family: Theme.fontFamily
            font.pixelSize: Theme.textDisplay
            font.weight: Theme.fontWeightStrong
        }

        // Always the same height, so the entry does not move when there is something to say. A refusal is
        // written on a danger fill, which reads over any wallpaper.
        Item {
            width: parent.width
            height: Math.ceil(statusMetrics.height) + Theme.px(6)

            Rectangle {
                anchors.centerIn: parent
                visible: surface.alert
                width: statusText.width + Theme.px(16)
                height: parent.height
                radius: height / 2
                color: Theme.danger
            }

            Text {
                id: statusText
                anchors.centerIn: parent
                width: Math.min(implicitWidth, parent.width - Theme.px(16))
                elide: Text.ElideRight
                text: surface.status
                color: surface.alert ? Theme.dangerInk : Theme.textSecondary
                font.family: Theme.fontFamily
                font.pixelSize: Theme.textLabel
                Accessible.role: Accessible.AlertMessage
                Accessible.name: text
            }

            FontMetrics {
                id: statusMetrics
                font.family: Theme.fontFamily
                font.pixelSize: Theme.textLabel
            }
        }

        Item {
            id: field
            x: surface.shake
            width: parent.width
            height: Theme.px(34)

            Field {
                anchors.fill: parent
                focused: input.activeFocus
                motion: surface.motion
            }

            StatusGlyph {
                id: leader
                anchors.left: parent.left
                anchors.leftMargin: Theme.px(2)
                anchors.verticalCenter: parent.verticalCenter
                width: Theme.px(13)
                height: Theme.px(13)
                icon: "lock"
                ink: Theme.textSecondary
            }

            Text {
                anchors.fill: input
                visible: input.text.length === 0
                verticalAlignment: Text.AlignVCenter
                text: I18n.tr("Password")
                color: Theme.textSecondary
                font.family: Theme.fontFamily
                font.pixelSize: Theme.textBody
            }

            // Writable during a check as well: what is typed then is the next entry.
            TextInput {
                id: input
                anchors.left: leader.right
                anchors.right: go.left
                anchors.leftMargin: Theme.px(7)
                anchors.rightMargin: Theme.px(8)
                anchors.verticalCenter: parent.verticalCenter
                height: parent.height - Theme.px(8)
                verticalAlignment: TextInput.AlignVCenter
                focus: true
                echoMode: TextInput.Password
                passwordCharacter: "•"
                inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase
                maximumLength: 1024
                selectByMouse: false
                clip: true
                color: Theme.textPrimary
                selectionColor: Theme.today
                selectedTextColor: Theme.todayInk
                font.family: Theme.fontFamily
                font.pixelSize: Theme.textBody
                Accessible.role: Accessible.EditableText
                Accessible.name: I18n.tr("Password")
                Accessible.passwordEdit: true
                onTextChanged: surface.context.text = text
                Keys.onReturnPressed: surface.context.submit()
                Keys.onEnterPressed: surface.context.submit()
                Keys.onEscapePressed: event => {
                    surface.context.text = ""
                    event.accepted = true
                }
            }

            // The prompt's submit: an ink disc once there is something to send. Enter in the field submits,
            // so this takes no focus.
            HoverButton {
                id: go
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: Theme.buttonSize
                height: Theme.buttonSize
                motion: surface.motion
                round: true
                on: surface.ready
                outlined: true
                enabled: surface.ready
                focusable: false
                label: I18n.tr("Unlock")
                opacity: surface.context.checking ? 0.45 + 0.55 * pulse.value : 1
                onActivated: {
                    surface.context.submit()
                    surface.refocus()
                }

                StatusGlyph {
                    anchors.centerIn: parent
                    width: Theme.px(14)
                    height: Theme.px(14)
                    icon: "chevron-right"
                    ink: surface.ready ? Theme.todayInk : Theme.textSecondary
                }
            }
        }

        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideMiddle
            text: I18n.tr("Logged in as %1").arg(surface.context.user)
            color: Theme.textSecondary
            font.family: Theme.fontFamily
            font.pixelSize: Theme.textLabel
        }
    }
}
