import QtQuick
import QtQuick.Effects
import QtQuick.Window
import ".."
import "../Common"
import "../Status"

// What one screen shows while the session is locked, set as a poster. The wallpaper is printed dark in two
// of the theme's inks (duotone.frag), so light writing reads on it whatever the picture is; the lock is the
// Night appearance always (`Theme.nightOnly`, set by its process). The time stands at the left of a band in
// the middle of the screen, the hour over the minutes, as panes of frosted glass (pane.frag), with the date
// over it. At the band's right, with its last line on the minutes' line: a greeting, the password entry and
// whose session it is. Every screen shows the same entry (`context`).
//
// The poster is drawn for a screen 960 units high and at least 1536 wide; `unit` is one of them, so a
// narrower screen gets the same poster smaller. The band is 1040 units wide whatever the screen's width,
// so on a wider screen the two do not drift apart.
Item {
    id: surface

    required property LockContext context
    // Whose session this is, under the entry. The login screen says it its own way.
    property string caption: I18n.tr("Logged in as %1").arg(context.user)
    readonly property string motion: ClockConfig.motion
    property real shake: 0

    readonly property real unit: Math.min(height, width / 1.6) / 960
    readonly property real margin: Math.round((width - 1040 * unit) / 2)
    readonly property real hourLine: Math.round(457 * unit)
    // Where the date stands: a little over the top of the hour's numerals, which are 0.7 of their size high.
    readonly property real dateLine: hourLine - Math.round(clock.digitSize * 0.7) - Math.round(26 * unit)
    readonly property real minuteLine: hourLine + clock.lineGap
    // The entry is built at the prompt's sizes and enlarged with the poster.
    readonly property real entryScale: Math.max(1, 0.75 * unit)
    // How wide the wallpaper is decoded. The lock's process keeps the same decoding of it at hand
    // (lock.qml), so a new lock has its picture in its first frame.
    property int printWidth: Math.ceil(width * Screen.devicePixelRatio)

    // How far from the page's ink toward the writing's the lightest part of the picture is printed: far
    // enough down that the writing reads on a white sky.
    readonly property real toneSpan: 0.5
    readonly property bool printed: picture.status === Image.Ready
    // The face comes up whole, in one short fade from the page: as soon as its picture is there, which is
    // at once when the picture was kept at hand, and without one if it has not come after a moment.
    property bool shown: false

    opacity: shown ? 1 : 0
    // One picture of the face while it fades, so the glass and the print under it fade as one.
    layer.enabled: opacity < 1

    Behavior on opacity {
        Settle {
            motion: surface.motion
            factor: 0.5
        }
    }

    onPrintedChanged: if (printed) shown = true

    Timer {
        interval: 300
        running: !surface.shown
        onTriggered: surface.shown = true
    }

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

    Component.onCompleted: {
        if (printed)
            shown = true
        refocus()
    }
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
        // Asked for once the width to decode it at is known, so it is decoded once.
        source: Matugen.wallpaper !== "" && surface.printWidth > 0 ? "file://" + Matugen.wallpaper : ""
        sourceSize.width: surface.printWidth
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
        visible: surface.printed
        property var source: cropped
        property real span: surface.toneSpan
        property color low: Theme.surface
        property color high: Theme.textPrimary
        fragmentShader: Qt.resolvedUrl("duotone.frag.qsb")
    }

    MouseArea {
        anchors.fill: parent
        onPressed: surface.refocus()
    }

    // The time. Its digits are drawn into a picture of their own (`ink`), which pane.frag turns into glass
    // over this part of the wallpaper; the box is the clock plus room for the glass's shadow. With no
    // wallpaper to show through there is no glass, and the digits stand as plain ink.
    Item {
        id: glass
        readonly property real room: Math.round(72 * surface.unit)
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
                blurMax: Math.max(2, Math.min(16, Math.round(2 * surface.unit)))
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
                blurMax: Math.max(8, Math.min(64, Math.round(44 * surface.unit)))
                autoPaddingEnabled: false
            }
        }

        ShaderEffectSource { id: inkPicture; sourceItem: ink; hideSource: surface.printed }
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
            visible: surface.printed
            property var sharp: sharpPart
            property var soft: softPart
            property var inkEdge: edgePicture
            property var inkSoft: shadowPicture
            property real span: surface.toneSpan
            property real tint: 0.5
            property real milk: 0.38
            property real lift: 0.25
            property real bend: 6 * surface.unit / width
            // How strongly the edge is lit and shaded: little, or the numerals look padded.
            property real bevel: 0.45
            // The shadow lies well away from the pane and wide, as under a sheet held off the picture; close
            // and tight it made the numerals look padded.
            property real shadow: 0.3
            // How far to either side the edge's slope is measured: a pixel and a half of the screen.
            property point reach: Qt.point(1.5 / width, 1.5 / height)
            property point drop: Qt.point(10 * surface.unit / width, 18 * surface.unit / height)
            property color low: Theme.surface
            property color high: Theme.textPrimary
            fragmentShader: Qt.resolvedUrl("pane.frag.qsb")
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
                text: surface.caption
                color: Theme.textPrimary
                font.family: Theme.fontFamily
                font.pixelSize: Theme.textLabel
                renderType: Text.CurveRendering
            }
        }
    }
}
