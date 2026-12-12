import QtQuick
import QtQuick.Effects
import QtQuick.Window
import ".."
import "../Common"
import "../Status"

// What one screen shows while the session is locked, set as a poster. The wallpaper is printed in two of the
// theme's inks (duotone.frag), so the writing meets a known range of tones whatever the picture is. The time
// stands at the left margin, the hour over the minutes, as panes of frosted glass (pane.frag), with the date
// over it. At the right margin, with its last line on the minutes' line: a greeting, the password entry and
// whose session it is. Every screen shows the same entry (`context`).
//
// The poster is drawn for a screen 720 units high and at least 1152 wide; `unit` is one of them, so a
// narrower screen gets the same poster smaller.
Item {
    id: surface

    required property LockContext context
    readonly property string motion: ClockConfig.motion
    property real shake: 0

    readonly property real unit: Math.min(height, width / 1.6) / 720
    readonly property real margin: Math.round(96 * unit)
    readonly property real hourLine: Math.round(338 * unit)
    // Where the date stands: a little over the top of the hour's numerals, which are 0.7 of their size high.
    readonly property real dateLine: hourLine - Math.round(clock.digitSize * 0.7) - Math.round(26 * unit)
    readonly property real minuteLine: hourLine + clock.lineGap
    // The entry is built at the prompt's sizes and enlarged with the poster.
    readonly property real entryScale: Math.max(1, 1.25 * unit)
    readonly property real pixels: Screen.devicePixelRatio

    // The two inks, and how much of the way from the dark one to the light one the picture's tones are let
    // to run: on Night the lights are held back so the writing stays the lightest thing; on Paper the darks
    // are, further, since a dark half of a picture would leave the page grey.
    readonly property color low: Theme.dark ? Theme.surface : Theme.textPrimary
    readonly property color high: Theme.dark ? Theme.textPrimary : Theme.surface
    readonly property real toneBase: Theme.dark ? 0 : 0.55
    readonly property real toneSpan: Theme.dark ? 0.8 : 0.45
    readonly property bool printed: picture.status === Image.Ready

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

    Rectangle {
        anchors.fill: parent
        color: Theme.surface
    }

    // The wallpaper, not shown as it is. An Image that crops to fill still hands a shader its whole picture,
    // so what the shaders get is a picture of this item (`cropped`), which is the crop. `softened` is the
    // same out of focus, for what shows through the glass.
    Image {
        id: picture
        anchors.fill: parent
        visible: false
        source: Matugen.wallpaper !== "" ? "file://" + Matugen.wallpaper : ""
        sourceSize.width: Math.ceil(surface.width * surface.pixels)
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
    }

    ShaderEffectSource {
        id: cropped
        sourceItem: picture
    }

    Item {
        id: softened
        anchors.fill: parent
        visible: false

        MultiEffect {
            anchors.fill: parent
            source: cropped
            blurEnabled: true
            blur: 1
            blurMax: 40
            autoPaddingEnabled: false
        }
    }

    ShaderEffect {
        anchors.fill: parent
        opacity: surface.printed ? 1 : 0
        property var source: cropped
        property real base: surface.toneBase
        property real span: surface.toneSpan
        property color low: surface.low
        property color high: surface.high
        fragmentShader: Qt.resolvedUrl("duotone.frag.qsb")

        Behavior on opacity {
            Settle { motion: surface.motion }
        }
    }

    MouseArea {
        anchors.fill: parent
        onPressed: surface.refocus()
    }

    // The time. Its digits are drawn into a picture of their own (`ink`), which pane.frag turns into glass
    // over this part of the wallpaper; the box is the clock plus room for the glass's shadow.
    Item {
        id: glass
        readonly property real room: Math.round(40 * surface.unit)
        x: surface.margin - Math.round(14 * surface.unit) - room
        y: surface.hourLine - clock.hourLine - room
        width: Math.ceil(clock.implicitWidth) + room * 2
        height: Math.ceil(clock.implicitHeight) + room * 2

        Item {
            id: ink
            anchors.fill: parent

            LockClock {
                id: clock
                x: glass.room
                y: glass.room
                width: implicitWidth
                height: implicitHeight
                digitSize: Math.round(300 * surface.unit)
            }
        }

        // The numerals twice more: a little out of focus, which is where the pane gets its rounded outline
        // and its edge's slope, and far out of focus for its shadow.
        Item {
            id: inkEdge
            anchors.fill: parent

            MultiEffect {
                anchors.fill: parent
                source: inkPicture
                blurEnabled: true
                blur: 1
                blurMax: Math.max(2, Math.min(16, Math.round(3.5 * surface.unit)))
                autoPaddingEnabled: false
            }
        }

        Item {
            id: inkShadow
            anchors.fill: parent

            MultiEffect {
                anchors.fill: parent
                source: inkPicture
                blurEnabled: true
                blur: 1
                blurMax: Math.max(8, Math.min(64, Math.round(26 * surface.unit)))
                autoPaddingEnabled: false
            }
        }

        ShaderEffectSource { id: inkPicture; sourceItem: ink; hideSource: true }
        ShaderEffectSource { id: edgePicture; sourceItem: inkEdge; hideSource: true }
        ShaderEffectSource { id: shadowPicture; sourceItem: inkShadow; hideSource: true }
        ShaderEffectSource {
            id: sharpPart
            sourceItem: picture
            sourceRect: Qt.rect(glass.x, glass.y, glass.width, glass.height)
        }
        ShaderEffectSource {
            id: softPart
            sourceItem: softened
            sourceRect: Qt.rect(glass.x, glass.y, glass.width, glass.height)
        }

        ShaderEffect {
            anchors.fill: parent
            property var sharp: sharpPart
            property var soft: softPart
            property var inkEdge: edgePicture
            property var inkSoft: shadowPicture
            property real base: surface.toneBase
            property real span: surface.toneSpan
            property real tint: 0.5
            // Until the wallpaper is there to show through, the numerals are plain ink.
            property real milk: !surface.printed ? 1 : Theme.dark ? 0.38 : 0.55
            property real lift: Theme.dark ? 0.25 : -0.12
            property real bend: 6 * surface.unit / width
            property real bevel: 1
            property real shadow: surface.printed ? 0.34 : 0
            // How far to either side the edge's slope is measured: a pixel and a half of the screen.
            property point reach: Qt.point(1.5 / width, 1.5 / height)
            property point drop: Qt.point(5 * surface.unit / width, 9 * surface.unit / height)
            property color low: surface.low
            property color high: surface.high
            fragmentShader: Qt.resolvedUrl("pane.frag.qsb")

            Behavior on milk {
                Settle { motion: surface.motion }
            }
        }
    }

    // The foot of the poster goes toward the page, glass and all, so the entry reads over a picture that is
    // light there.
    Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: Math.round(parent.height * 0.5)
        gradient: Gradient {
            GradientStop { position: 0; color: Theme.clear }
            GradientStop { position: 1; color: Qt.alpha(Theme.surface, 0.6) }
        }
    }

    // The date, over the clock at the margin the numerals stand on.
    Item {
        x: surface.margin
        y: surface.dateLine - date.baselineOffset
        width: date.implicitWidth
        height: date.implicitHeight
        layer.enabled: true
        layer.effect: shade

        Text {
            id: date
            text: surface.dateText
            color: Theme.textPrimary
            font.family: Theme.fontFamily
            font.pixelSize: Math.round(22 * surface.unit)
            renderType: Text.CurveRendering
        }
    }

    // What stands on the picture with no box has a soft shadow of the page color under it; that is what
    // keeps it readable over snow or sky.
    Component {
        id: shade

        MultiEffect {
            shadowEnabled: true
            shadowColor: Theme.surface
            shadowOpacity: 0.7
            shadowBlur: 0.8
            blurMax: 32
            shadowVerticalOffset: 0
            autoPaddingEnabled: true
        }
    }

    // The entry, at the right margin with its last line on the minutes' line. Its shadow is cast from a
    // picture of it taken at the size it is shown, so the writing stays sharp.
    Item {
        id: entryBox
        width: Math.ceil(entry.width * surface.entryScale)
        height: Math.ceil(entry.height * surface.entryScale)
        x: surface.width - surface.margin - width
        y: surface.minuteLine - height
        layer.enabled: true
        layer.effect: shade

        Column {
            id: entry
            width: Theme.px(288)
            spacing: Theme.px(6)
            scale: surface.entryScale
            transformOrigin: Item.TopLeft

            Text {
                width: parent.width
                horizontalAlignment: Text.AlignRight
                text: surface.greeting
                color: Theme.textPrimary
                font.family: Theme.fontFamily
                font.pixelSize: Theme.textDisplay
                font.weight: Theme.fontWeightStrong
                renderType: Text.CurveRendering
            }

            // Always the same height, so the entry does not move when there is something to say. A refusal is
            // written on a danger fill, which reads over any picture.
            Item {
                width: parent.width
                height: Math.ceil(statusMetrics.height) + Theme.px(6)

                Rectangle {
                    anchors.right: parent.right
                    visible: surface.alert
                    width: statusText.width + Theme.px(16)
                    height: parent.height
                    radius: height / 2
                    color: Theme.danger
                }

                Text {
                    id: statusText
                    anchors.right: parent.right
                    anchors.rightMargin: surface.alert ? Theme.px(8) : 0
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, parent.width - Theme.px(16))
                    elide: Text.ElideRight
                    text: surface.status
                    color: surface.alert ? Theme.dangerInk : Theme.textPrimary
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.textLabel
                    renderType: Text.CurveRendering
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
                    ink: Theme.textPrimary
                }

                Text {
                    anchors.fill: input
                    visible: input.text.length === 0
                    verticalAlignment: Text.AlignVCenter
                    text: I18n.tr("Password")
                    color: Theme.textPrimary
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.textBody
                    renderType: Text.CurveRendering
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
                    renderType: TextInput.CurveRendering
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
                horizontalAlignment: Text.AlignRight
                elide: Text.ElideMiddle
                text: I18n.tr("Logged in as %1").arg(surface.context.user)
                color: Theme.textPrimary
                font.family: Theme.fontFamily
                font.pixelSize: Theme.textLabel
                renderType: Text.CurveRendering
            }
        }
    }
}
