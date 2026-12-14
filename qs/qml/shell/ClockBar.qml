import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import "."
import "Clock"
import "Common"
import "Control"
import "Launcher"
import "Notifications"
import "Secure"
import "Settings"
import "Status"
import "Weather"

PanelWindow {
    id: root

    required property var modelData

    readonly property string placement: ClockConfig.placement
    readonly property bool vertical: placement === "left" || placement === "right"
    readonly property bool calendarOpen: clock.calendarOpen
    readonly property bool controlsOpen: controls.opened
    readonly property bool notesOpen: notes.opened
    readonly property bool weatherOpen: weather.opened
    readonly property bool anyOpen: calendarOpen || controlsOpen || notesOpen || weatherOpen
    // One keyboard grab at a time: secrets are asked for on the first screen only.
    readonly property bool secureShown: SecureInput.active && modelData === Quickshell.screens[0]
    readonly property bool launcherShown: LauncherState.opened && !SecureInput.active
        && modelData.name === LauncherState.screenName
    // The secure prompt and the launcher take over the whole bar; everything else fades beneath them.
    readonly property bool covered: secureShown || launcherShown
    readonly property real coverFade: 1 - Math.max(secure.pc, launcher.pc)

    function closePanels() {
        closeExcept(null)
    }

    function toggleCalendar() {
        LauncherState.close()
        clock.toggleCalendar()
    }

    function closeAll() {
        closePanels()
        LauncherState.close()
    }

    // The panels share the bar's space, so opening one closes the rest.
    function closeExcept(kept) {
        if (kept !== clock)
            clock.closeCalendar()
        if (kept !== controls)
            controls.close()
        if (kept !== notes)
            notes.close()
        if (kept !== weather)
            weather.close()
    }

    onCalendarOpenChanged: if (calendarOpen) closeExcept(clock)
    onControlsOpenChanged: if (controlsOpen) closeExcept(controls)
    onNotesOpenChanged: if (notesOpen) closeExcept(notes)
    onWeatherOpenChanged: if (weatherOpen) closeExcept(weather)
    onSecureShownChanged: if (secureShown) closeAll()
    onLauncherShownChanged: if (launcherShown) closePanels()

    // Super+Comma: settings are control-center pages, toggled on the focused output's bar.
    Connections {
        target: SettingsState
        function onToggleRequested(screenName) {
            if (screenName === root.modelData.name)
                controls.toggleSettings()
        }
    }

    // The housing the bar shows. Switched from the control center's own settings page, the panel folds away
    // first, the housing moves on its own, and the page comes back, so the two never animate against each
    // other. (The initial binding is replaced by the handler's assignments on purpose.)
    property string housing: ClockConfig.presentation
    property string reopenPage: ""
    Connections {
        target: ClockConfig
        function onPresentationChanged() {
            if (controls.opened && ClockConfig.motion !== "none") {
                root.reopenPage = controls.page
                controls.close()
            } else {
                root.housing = ClockConfig.presentation
            }
        }
    }
    Connections {
        target: controls
        function onFolded() {
            if (root.reopenPage === "")
                return
            root.housing = ClockConfig.presentation
            if (!clock.housingMoving)
                root.reopen()
        }
    }
    Connections {
        target: clock
        function onHousingMovingChanged() {
            if (!clock.housingMoving && root.reopenPage !== "")
                root.reopen()
        }
    }
    function reopen() {
        controls.page = reopenPage
        reopenPage = ""
        controls.open()
    }

    readonly property real diameter: clock.restingThickness
    readonly property real join: Math.max(0, Math.min(1, clock.notchAmount))
    readonly property real statusGap: Theme.statusGap * (1 - join)
    // Once fully fused, the notch is one unit: the circle and control center move into the clock's housing.
    readonly property bool docked: housing === "notch" && join > 0.999
    // While fusing, the clock and circle center as a pair so docking (which centers them as one) doesn't jump.
    readonly property real lift: docked ? 0
        : join * (statusGap + (vertical ? controls.status.height : controls.status.width) + controls.endPad
                  - notesSpan - weatherSpan) / 2
    // What the notch's far end needs past the circle to match the clock's leading pad.
    readonly property real endPad: Math.max(0, (vertical ? Theme.padY : Theme.padX + 3) - controls.status.endRoom)
    readonly property real notesEndPad: Math.max(0, (vertical ? Theme.padY : Theme.padX + 3) - notes.inset)
    readonly property real weatherEndPad: vertical ? notesEndPad : Math.max(0, Theme.padX + 3 - weather.inset)
    readonly property real leadEndPad: notesEndPad + (weatherEndPad - notesEndPad) * Math.min(1, weatherP)
    readonly property real axis: clock.edgeGap + diameter / 2

    // The notification circle drops out of the clock's leading end, opposite the status circle.
    readonly property real notesP: notes.presenceP
    readonly property real notesSpan: (statusGap + diameter + notes.endPad) * notesP
    readonly property real clockStart: vertical ? clock.y + clock.housingItem.y : clock.x + clock.housingItem.x
    readonly property real notesAlong: clockStart - (statusGap + diameter) * notesP
    // Weather rests one circle further out, before the notification circle when there is one.
    readonly property real weatherP: weather.presenceP
    readonly property real weatherSpan: (statusGap + weather.body) * weatherP + weather.endPad
    readonly property real weatherAlong: notesAlong - (statusGap + weather.body) * weatherP
    readonly property real leadP: Math.max(notesP, weatherP)
    readonly property real notesCross: vertical
        ? (placement === "right" ? width - axis : axis) - diameter / 2
        : (placement === "top" ? axis : height - axis) - diameter / 2

    // Where the status circle rests; the control center grows out of it from this corner.
    readonly property real circleX: vertical
        ? (placement === "right" ? width - axis : axis) - diameter / 2
        : clock.x + clock.housingItem.x + clock.housingItem.width + statusGap
    readonly property real circleY: vertical
        ? clock.y + clock.housingItem.y + clock.housingItem.height + statusGap
        : (placement === "top" ? axis : height - axis) - diameter / 2

    // The bar comes in from its edge when the shell starts and whenever the session is unlocked, and waits
    // beyond the edge while it is locked (Status/Session). `arrival` is 0 beyond the edge and 1 in place. The
    // notch stays on its edge, so it arrives without the spring's overshoot; the pill floats and keeps it.
    property real arrival: 0
    readonly property real beyond: (1 - arrival) * (axis + diameter)

    function arrive() {
        if (!Session.locked)
            arriving.aim(1)
    }

    Tween {
        id: arriving
        target: root
        property: "arrival"
        motion: ClockConfig.motion
        overshoot: root.housing === "notch" ? 0 : Theme.springOvershoot
    }

    Connections {
        target: Session
        function onLockedChanged() {
            if (Session.locked) {
                arriving.stop()
                root.arrival = 0
            } else {
                root.arrive()
            }
        }
        function onKnownChanged() {
            root.arrive()
        }
    }

    Component.onCompleted: if (Session.known) arrive()

    // Should logind never answer, the bar comes anyway.
    Timer {
        interval: 1500
        running: true
        onTriggered: if (!Session.known) arriving.aim(1)
    }

    screen: modelData
    // The bar spans its whole screen edge so the clock stays centered and the panel has room to open. Its
    // size comes from resting constants only: a layer-shell resize reallocates the buffer and drops a frame,
    // so nothing animated (the housing's edge gap, the circle size, docking) may feed it.
    implicitWidth: vertical ? Math.max(clock.width, Theme.floatMargin
        + Math.max(controls.reserveWidth, weather.reserveWidth, secure.openW, launcher.maxW) * clock.springRoom) : 0
    implicitHeight: vertical ? 0 : Math.max(clock.height, Theme.floatMargin
        + Math.max(controls.reserveHeight, notes.reserveHeight, weather.reserveHeight, launcher.maxH)
        * clock.springRoom)
    // Windows make room for the notch once it's there, not while it forms: the compositor re-laying out
    // every window during the move costs the move its frames.
    exclusiveZone: housing === "notch" && !clock.housingMoving
        ? Math.ceil(vertical ? clock.restingHousingWidth : clock.restingHousingHeight) : 0
    color: "transparent"
    surfaceFormat.opaque: false
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: anyOpen || covered ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    Shortcut {
        enabled: root.calendarOpen
        sequence: "Left"
        context: Qt.WindowShortcut
        onActivated: clock.shiftMonth(-1)
    }
    Shortcut {
        enabled: root.calendarOpen
        sequence: "Right"
        context: Qt.WindowShortcut
        onActivated: clock.shiftMonth(1)
    }
    Shortcut {
        enabled: root.anyOpen || root.secureShown
        sequence: "Escape"
        context: Qt.WindowShortcut
        onActivated: root.secureShown ? SecureInput.cancel()
            : root.controlsOpen ? controls.stepBack() : root.closeAll()
    }

    anchors {
        top: placement === "top" || vertical
        right: placement === "right" || !vertical
        bottom: placement === "bottom" || vertical
        left: placement === "left" || !vertical
    }

    property Item maskItem: clock.housingItem
    property Item controlsMask: controls.housingItem
    property Item secureMask: secure.housingItem
    property Item notesMask: notes.housingItem
    property Item weatherMask: weatherRegion
    property Item launcherMask: launcher.housingItem
    // A region only follows its own item's geometry, and the weather housing fills a parent that moves
    // under it, so the mask tracks this stand-in at the window's top level instead.
    Item {
        id: weatherRegion
        x: weather.x
        y: weather.y
        width: weather.housingItem.visible ? weather.width : 0
        height: weather.housingItem.visible ? weather.height : 0
    }
    // The compositor is told the regions when one of them changes and when the surface is made, and a
    // region only follows its own item's geometry. So whatever moves the housings from outside has to make
    // the regions be read again: a new placement, the window's size, and the bar arriving from beyond its
    // edge. Without the last one, a screen that went away and came back while the session was locked left
    // the bar deaf to clicks after unlocking: the new surface's regions were read with the bar still beyond
    // the edge, and nothing changed them when it came in. Only the weather, whose stand-in moves with it,
    // answered (seen 2026-12-13 on the desktop, whose monitor drops out when it sleeps).
    function rereadMask() {
        maskItem = null
        controlsMask = null
        secureMask = null
        notesMask = null
        weatherMask = null
        launcherMask = null
        Qt.callLater(function () {
            maskItem = clock.housingItem
            controlsMask = controls.housingItem
            secureMask = secure.housingItem
            notesMask = notes.housingItem
            weatherMask = weatherRegion
            launcherMask = launcher.housingItem
        })
    }
    onPlacementChanged: rereadMask()
    // Once the move has come to rest, not on every frame of it.
    Timer {
        id: maskSettle
        interval: 120
        onTriggered: root.rereadMask()
    }
    onArrivalChanged: maskSettle.restart()
    onWidthChanged: maskSettle.restart()
    onHeightChanged: maskSettle.restart()

    mask: Region {
        item: root.maskItem

        Region {
            item: root.controlsMask
        }
        Region {
            item: root.notesMask
        }
        Region {
            item: root.weatherMask
        }
        Region {
            item: root.secureMask
        }
        Region {
            item: root.launcherMask
        }
    }

    // Clicking anywhere else closes what's open. The window arrives once the panel has finished opening and
    // leaves as soon as closing starts: while it's mapped the compositor blends a screen-sized layer every
    // frame, which drops frames of the panel's own animation.
    readonly property bool somethingOpen: anyOpen || launcherShown
    property bool dismissReady: false
    onSomethingOpenChanged: dismissReady = false
    Timer {
        interval: Theme.motionDuration * 2
        running: root.somethingOpen
        onTriggered: root.dismissReady = true
    }
    PanelWindow {
        visible: root.dismissReady && !clock.pointerDown && !controls.pointerDown && !notes.pointerDown && !weather.pointerDown
        screen: root.screen
        color: "transparent"
        exclusiveZone: 0
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        WlrLayershell.layer: WlrLayer.Top

        anchors {
            top: true
            right: true
            bottom: true
            left: true
        }

        MouseArea {
            anchors.fill: parent
            onClicked: root.closeAll()
        }
    }

    // Floats over the desktop: one shadow from everything's combined outline, drawn beneath the real
    // scene so the fused circles cast a single shape and the text keeps its own rendering. The effect
    // covers the whole window on purpose: cropping it to what's drawn means resizing its texture as things
    // move, and each resize draws a stale copy of the scene a frame behind the real one. Its own copy of the
    // scene, and the shadow under it, are masked away wherever the scene draws, so neither doubles up under
    // the scene's antialiased edges and rings them. The drop is close and dark.
    Loader {
        active: ClockConfig.shadow
        anchors.fill: scene
        sourceComponent: Item {
            ShaderEffectSource {
                id: sceneTexture
                anchors.fill: parent
                sourceItem: scene
                visible: false
            }
            MultiEffect {
                anchors.fill: parent
                source: sceneTexture
                // Unpadded, so the mask lines up with the copy it removes; the effect already spans the
                // window, and nothing casts a shadow past its edges.
                autoPaddingEnabled: false
                maskEnabled: true
                maskInverted: true
                maskSource: sceneTexture
                shadowEnabled: true
                shadowColor: "black"
                shadowOpacity: 0.45
                shadowBlur: 0.8
                blurMax: 32
                shadowVerticalOffset: 4
            }
        }
    }

    Item {
        id: scene
        x: root.placement === "left" ? -root.beyond : root.placement === "right" ? root.beyond : 0
        y: root.placement === "top" ? -root.beyond : root.placement === "bottom" ? root.beyond : 0
        width: parent.width
        height: parent.height

        // Docked, the clock's leading slot holds weather at the far end, then notifications next to the time.
        Item {
            id: weatherSlot
            parent: clock.leadSlot
            width: root.vertical ? parent.width : weather.body * root.weatherP
            height: root.vertical ? weather.body * root.weatherP : parent.height
        }

        Item {
            id: notesSlot
            parent: clock.leadSlot
            x: root.vertical ? 0 : weatherSlot.width
            y: root.vertical ? weatherSlot.height : 0
            width: root.vertical ? parent.width : root.diameter * root.notesP
            height: root.vertical ? root.diameter * root.notesP : parent.height
        }

        // Declared before the clock so the notification circle emerges from beneath its leading end.
        NotificationCenter {
            id: notes
            x: root.vertical
                ? (anchorRight ? root.notesCross + root.diameter - width : root.notesCross)
                : root.notesAlong + root.diameter - width
            y: root.vertical
                ? root.notesAlong + root.diameter - height
                : (anchorBottom ? root.notesCross + root.diameter - height : root.notesCross)
            diameter: root.diameter
            edge: root.placement
            attach: root.join
            motion: ClockConfig.motion
            // The notch's end padding belongs to whichever circle sits outermost.
            endPad: root.notesEndPad * root.join * (1 - Math.min(1, root.weatherP))
            opacity: root.coverFade
            enabled: !root.covered
            quiet: root.calendarOpen || root.controlsOpen || root.weatherOpen || root.covered
            docked: root.docked
            anchorSlot: notesSlot
            bodySlot: clock.accessorySlot
        }

        WeatherCircle {
            id: weather
            x: root.vertical
                ? (anchorRight ? root.notesCross + root.diameter - width : root.notesCross)
                : root.weatherAlong + body - width
            y: root.vertical
                ? root.weatherAlong + body - height
                : (anchorBottom ? root.notesCross + root.diameter - height : root.notesCross)
            diameter: root.diameter
            digitSize: clock.faceDigit
            periodSize: clock.periodSize
            edge: root.placement
            attach: root.join
            motion: ClockConfig.motion
            endPad: root.weatherEndPad * root.join * Math.min(1, root.weatherP)
            opacity: root.coverFade
            enabled: !root.covered
            docked: root.docked
            yielding: !root.docked && notes.showing
            // Fades out beneath the notification panel growing over its spot, not on top of it.
            z: yielding ? -1 : 0
            anchorSlot: weatherSlot
            bodySlot: clock.accessorySlot
            // Along a side bar the pill opens upward from above the clock, so the space above it is the limit.
            maxPanelHeight: root.vertical ? root.weatherAlong + body - Theme.floatMargin : Infinity
        }

        // Holds the weather circle to whatever follows it, the notification circle or the clock.
        Neck {
            vertical: root.vertical
            diameter: root.diameter
            release: root.weatherP
            join: root.join
            start: root.weatherAlong + weather.body / 2
            span: (root.notesP > 0.001 ? root.notesAlong + root.diameter / 2 : root.clockStart) - start
            lane: root.notesCross
            // Beneath the circles, so while it widens into the notch it never covers their contents.
            z: -1
            visible: root.weatherP > 0.001 && !root.docked && cross > 0.5
            opacity: root.coverFade
        }

        // The water drop: a neck holds the separating circle to the clock, thinning until it lets go. While
        // fusing into the notch it widens again, like the status circle's.
        Neck {
            vertical: root.vertical
            diameter: root.diameter
            release: root.notesP
            join: root.join
            start: root.notesAlong + root.diameter / 2
            span: root.clockStart - root.notesAlong
            lane: root.notesCross
            z: -1
            visible: root.notesP > 0.001 && !root.docked && cross > 0.5
            opacity: root.coverFade
        }

        // Fuses the status circle into the notch: the gap closes and this neck widens with the pill-to-notch motion.
        Neck {
            readonly property Item housing: clock.housingItem
            readonly property real housingEnd: root.vertical
                ? clock.y + housing.y + housing.height
                : clock.x + housing.x + housing.width
            vertical: root.vertical
            diameter: root.diameter
            join: root.join
            start: housingEnd - root.diameter / 2
            span: (root.vertical ? root.circleY : root.circleX) + root.diameter / 2 - start
            lane: root.vertical ? root.circleX : root.circleY
            visible: root.join > 0.001 && !root.docked
        }

        ClockWidget {
            id: clock
            x: root.vertical ? (root.placement === "right" ? root.width - width : 0) : (root.width - width) / 2 - root.lift
            y: root.vertical ? (root.height - height) / 2 - root.lift : (root.placement === "bottom" ? root.height - height : 0)
            edge: root.placement
            localeName: ClockConfig.locale
            use24Hour: ClockConfig.use24Hour
            showPeriod: ClockConfig.showPeriod
            motion: ClockConfig.motion
            presentation: root.housing
            opacity: root.coverFade
            enabled: !root.covered
            trailing: root.docked ? (root.vertical ? controls.status.height : controls.status.width) : 0
            trailingPad: root.endPad
            leading: root.docked && root.leadP > 0.001 ? root.diameter * root.notesP + weather.body * root.weatherP : 0
            leadingPad: root.leadEndPad
            leadReveal: root.leadP
            leadFuse: root.leadP
            externalHover: root.docked && (controls.anchorHovered || notes.anchorHovered || weather.anchorHovered)
            // The control center, notifications, and weather share the calendar's place; a swap blends their sizes.
            readonly property real controlsWeight: controls.openP
            readonly property real notesWeight: notes.openP
            readonly property real weatherWeight: weather.openP
            readonly property real weights: controlsWeight + notesWeight + weatherWeight
            accessoryOpen: root.docked && (controls.opened || notes.showing || weather.opened)
            accessoryProgress: root.docked ? weights : 0
            accessoryWidth: weights > 0.001
                ? (controls.panelWidth * controlsWeight + notes.panelWidth * notesWeight
                   + weather.panelWidth * weatherWeight) / weights
                : notes.showing ? notes.panelWidth : weather.opened ? weather.panelWidth : controls.panelWidth
            accessoryHeight: weights > 0.001
                ? (controls.panelHeight * controlsWeight + notes.panelHeight * notesWeight
                   + weather.panelHeight * weatherWeight) / weights
                : notes.showing ? notes.panelHeight : weather.opened ? weather.panelHeight : controls.panelHeight
        }

        ControlCenter {
            id: controls
            x: anchorRight ? root.circleX + root.diameter - width : root.circleX
            y: anchorBottom ? root.circleY + root.diameter - height : root.circleY
            diameter: root.diameter
            edge: root.placement
            attach: root.join
            motion: ClockConfig.motion
            batteryPercentage: ClockConfig.batteryPercentage
            tailLabelSize: clock.periodSize
            endPad: root.endPad * root.join
            opacity: root.coverFade
            enabled: !root.covered
            docked: root.docked
            anchorSlot: clock.trailSlot
            bodySlot: clock.accessorySlot
        }

        SecurePrompt {
            id: secure
            edge: root.placement
            from: Qt.rect(clock.x + clock.housingItem.x, clock.y + clock.housingItem.y,
                          clock.housingItem.width, clock.housingItem.height)
            notch: clock.notchAmount
            motion: ClockConfig.motion
            shown: root.secureShown
        }

        LauncherPanel {
            id: launcher
            edge: root.placement
            from: secure.from
            notch: clock.notchAmount
            motion: ClockConfig.motion
            shown: root.launcherShown
            onSettingChosen: section => controls.openSettings(section)
        }
    }
}
