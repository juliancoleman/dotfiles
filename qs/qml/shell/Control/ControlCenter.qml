import QtQuick
import Quickshell.Bluetooth
import Quickshell.Networking
import Quickshell.Services.UPower
import ".."
import "../Clock"
import "../Common"
import "../Settings"
import "../Status"

// The status circle grows into this panel. The circle holds its corner (nearest the clock and the
// screen edge) while the housing opens away from both, mirroring how the clock opens the calendar.
PanelHousing {
    id: root

    property string batteryPercentage: "low"
    property int tailLabelSize: 0

    readonly property alias status: status

    readonly property real gap: Theme.tileGap
    readonly property real column: 70
    readonly property real gridWidth: column * 4 + gap * 3
    panelWidth: gridWidth + pad * 2
    panelHeight: diameter + Theme.panelHeaderGap + shownContent + pad

    // "" shows the grid; otherwise the id of the full-width page that replaced it. Settings are pages here
    // too: "settings" lists the sections, and "settings/<section>" holds one section's controls.
    property string page: ""
    readonly property string settingsPrefix: "settings/"
    readonly property bool onSettings: page === "settings" || page.startsWith(settingsPrefix)
    readonly property string settingsSection: page.startsWith(settingsPrefix) ? page.slice(settingsPrefix.length) : ""
    // The DualSense whose lights "bluetooth/dualsense" shows.
    property var dualSenseDevice: null
    // Pages declare themselves below (ControlPage); the one showing supplies the panel's height and title.
    readonly property var currentPage: {
        const pages = bodyItem.children
        for (let i = 0; i < pages.length; ++i)
            if (pages[i] instanceof ControlPage && pages[i].current)
                return pages[i]
        return null
    }
    readonly property real contentY: anchorBottom ? pad : diameter + Theme.panelHeaderGap
    // Rows of a scrolling page stay within the height the bar reserves for this panel.
    readonly property real maxPageHeight: reserveHeight - diameter - Theme.panelHeaderGap - pad
    readonly property real pageContent: currentPage ? currentPage.height : grid.height
    property real shownContent: pageContent
    Behavior on shownContent {
        enabled: root.opened
        Move {
            motion: root.motion
        }
    }

    readonly property string pageTitle: currentPage ? currentPage.title : ""

    // One level up: a settings section to the section list, a DualSense's lights to Bluetooth, any other page
    // to the grid.
    function parentPage() {
        if (settingsSection !== "")
            return "settings"
        return page === "bluetooth/dualsense" ? "bluetooth" : ""
    }

    // Escape steps back out one level: section to settings, page to grid, grid to closed.
    function stepBack() {
        if (page !== "")
            page = parentPage()
        else
            close()
    }

    // Opens straight onto settings, or onto where one section lives (its own page, or one under settings),
    // as the launcher does. The page is picked before opening so the height snaps rather than growing from
    // the grid's.
    function openSettings(section) {
        const entry = section ? SettingsModel.section(section) : null
        page = !section ? "settings" : entry && entry.page ? entry.page : settingsPrefix + section
        open()
    }

    // Super+Comma: settings when they aren't showing, closed when they are.
    function toggleSettings() {
        if (opened && onSettings)
            close()
        else
            openSettings("")
    }

    // Most the panel takes, so the bar can reserve room for the spring's overshoot. A constant: the window is
    // sized from it, and a layer-shell resize mid-animation drops a frame.
    readonly property real reserveHeight: 530
    readonly property real reserveWidth: gridWidth + Theme.panelPad * 2

    anchorWidth: status.width
    anchorHeight: status.height
    label: closeInAnchor ? I18n.tr("Close control center") : I18n.tr("Control center")
    // The next open starts from the grid: reset once the panel has folded away unseen, or at once with
    // motion off, since nothing then plays to an end.
    onFolded: page = ""
    onClosing: if (motion === "none") page = ""

    function batteryLine() {
        const battery = status.battery
        if (!battery.available)
            return ""
        const device = battery.device
        if (device.state === UPowerDeviceState.FullyCharged)
            return I18n.tr("Charged")
        if (battery.charging) {
            const full = Number(device.timeToFull)
            return full > 0 ? I18n.tr("%1 until full").arg(duration(full)) : I18n.tr("Charging")
        }
        const empty = Number(device.timeToEmpty)
        return empty > 0 ? I18n.tr("%1 left").arg(duration(empty)) : ""
    }

    function duration(seconds) {
        const minutes = Math.round(seconds / 60)
        const hours = Math.floor(minutes / 60)
        return hours > 0 ? hours + ":" + String(minutes % 60).padStart(2, "0") : I18n.tr("%1 min").arg(minutes)
    }

    // A part's temperature in the units the weather is read in.
    function degrees(celsius) {
        return ClockConfig.weatherUnits === "metric" ? celsius : celsius * 9 / 5 + 32
    }

    // The screen-off time as its setting names it ("10 min", "1 hr").
    readonly property string screenOffLabel: {
        const choice = SettingsModel.controls.screenOff.choices.find(entry => entry.value === String(ClockConfig.screenOffMinutes))
        return choice ? I18n.tr(choice.label) : I18n.tr("%1 min").arg(ClockConfig.screenOffMinutes)
    }

    readonly property var wifiDevice: {
        const list = Networking.devices ? Networking.devices.values : []
        for (let i = 0; i < list.length; ++i) {
            if (list[i] && list[i].type === DeviceType.Wifi)
                return list[i]
        }
        return null
    }
    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property var connectedDevices: {
        const list = Bluetooth.devices ? Bluetooth.devices.values : []
        const next = []
        for (let i = 0; i < list.length; ++i) {
            if (list[i] && list[i].connected)
                next.push(list[i])
        }
        return next
    }

    // The sources are shared by every screen's panel; each counts the panels showing it and polls (or runs
    // its meter taps) only while one does. A source is wanted only on the pages that show it: the grid has
    // the meters, usage, brightness, fans, what's running and (without Wi-Fi) wired; the audio pages their
    // meter; the fans, Ethernet, display and running pages their own. Only the running page weighs the apps'
    // memory (`RunningApps.readers`), which costs about a second of kernel time each time.
    readonly property bool gridShown: opened && page === ""
    readonly property bool metersShown: gridShown || opened && (page === "output" || page === "input")
    readonly property bool fansShown: gridShown || opened && page === "fans"
    readonly property bool brightnessShown: gridShown || opened && page === "display"
    readonly property bool wiredWatched: !wifiDevice && (gridShown || opened && page === "ethernet")
    readonly property bool appsShown: gridShown || opened && page === "apps"
    readonly property bool appsRead: opened && page === "apps"
    onGridShownChanged: SystemSource.watchers += gridShown ? 1 : -1
    onBrightnessShownChanged: Brightness.watchers += brightnessShown ? 1 : -1
    onMetersShownChanged: Meter.watchers += metersShown ? 1 : -1
    onAppsShownChanged: RunningApps.watchers += appsShown ? 1 : -1
    onAppsReadChanged: RunningApps.readers += appsRead ? 1 : -1
    onFansShownChanged: {
        const delta = fansShown ? 1 : -1
        FanSource.watchers += delta
        FanControl.watchers += delta
    }
    onWiredWatchedChanged: WiredSource.watchers += wiredWatched ? 1 : -1
    Component.onDestruction: {
        if (gridShown)
            SystemSource.watchers -= 1
        if (brightnessShown)
            Brightness.watchers -= 1
        if (metersShown)
            Meter.watchers -= 1
        if (fansShown) {
            FanSource.watchers -= 1
            FanControl.watchers -= 1
        }
        if (wiredWatched)
            WiredSource.watchers -= 1
        if (appsShown)
            RunningApps.watchers -= 1
        if (appsRead)
            RunningApps.readers -= 1
    }

    // The header reads the same on every edge and in both housings: where you are at the left (the
    // battery, or a page's name), the actions at the right, always in one order. Only the close
    // action follows the anchor, on every page; the end it lands on starts one slot further in.
    Item {
        id: header
        x: root.pad + Theme.panelHeaderInset
        y: root.anchorBottom ? root.bodyItem.height - root.diameter : 0
        width: root.bodyItem.width - (root.pad + Theme.panelHeaderInset) * 2
        height: root.diameter

        readonly property real gap: 6
        // How far the close action reaches in from each end; 0 where it isn't.
        readonly property real leftReach: closeButton.visible && !root.anchorRight
            ? closeButton.x + closeButton.width : 0
        readonly property real rightReach: closeButton.visible && root.anchorRight
            ? width - closeButton.x : 0

        PageLayer {
            home: true
            motion: root.motion
            shown: root.page === ""
            anchors.fill: parent

            Row {
                id: batteryRow
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                anchors.leftMargin: header.leftReach + header.gap
                spacing: 6
                visible: root.status.battery.available

                TickerNumber {
                    id: percent
                    value: root.status.batteryPercent
                    suffix: "%"
                    motion: root.motion
                    color: Theme.textPrimary
                    fontPixelSize: Theme.textStrong
                    fontWeight: Font.Medium
                }

                Text {
                    anchors.baseline: percent.baseline
                    text: root.batteryLine()
                    color: Theme.textSecondary
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.textLabel
                }
            }

            // Do Not Disturb, power and settings, in that order, end at the right.
            SettingsButton {
                id: settings
                opened: root.openP
                motion: root.motion
                anchors.verticalCenter: parent.verticalCenter
                x: parent.width - width - (header.rightReach > 0 ? header.rightReach + header.gap : 0)
                onActivated: root.page = "settings"
            }

            SettingsButton {
                id: power
                opened: root.openP
                motion: root.motion
                anchors.verticalCenter: parent.verticalCenter
                x: settings.x - width - header.gap
                icon: "power-off"
                label: I18n.tr("Power")
                onActivated: root.page = "power"
            }

            SettingsButton {
                opened: root.openP
                motion: root.motion
                anchors.verticalCenter: parent.verticalCenter
                x: power.x - width - header.gap
                icon: "moon"
                label: I18n.tr("Do Not Disturb")
                toggle: true
                on: ClockConfig.doNotDisturb
                onActivated: ClockConfig.toggleDoNotDisturb()
            }
        }

        PageLayer {
            motion: root.motion
            shown: root.page !== ""
            anchors.fill: parent

            BackButton {
                anchors.left: parent.left
                // Reaches out to the content's edge, unless the close action holds that end.
                anchors.leftMargin: header.leftReach > 0 ? header.leftReach + header.gap : -Theme.panelHeaderInset
                anchors.verticalCenter: parent.verticalCenter
                activeFocusOnTab: root.page !== ""
                motion: root.motion
                title: root.pageTitle
                onActivated: root.page = root.parentPage()
            }
        }

        // Last, so it stays above both layers.
        PanelCloseButton {
            id: closeButton
            opened: root.openP
            motion: root.motion
            label: I18n.tr("Close control center")
            visible: !root.closeInAnchor
            // Centered on the status circle it replaces, whichever end of the panel that is.
            readonly property real anchorCenter: root.diameter / 2 - (root.pad + Theme.panelHeaderInset)
            triggerCenter: root.anchorRight ? parent.width - anchorCenter : anchorCenter
            onActivated: root.close()
        }
    }

    ControlPage {
        panel: root
        name: "wifi"
        title: I18n.tr("Wi-Fi")

        WifiPage {
            width: parent.width
            device: root.wifiDevice
            active: parent.active
            motion: root.motion
        }
    }

    ControlPage {
        panel: root
        name: "ethernet"
        title: I18n.tr("Ethernet")

        EthernetPage {
            width: parent.width
            active: parent.active
            motion: root.motion
        }
    }

    ControlPage {
        panel: root
        name: "bluetooth"
        title: I18n.tr("Bluetooth")
        // A DualSense's page goes deeper, so Bluetooth leaves the way the grid does.
        behind: root.page === "bluetooth/dualsense"

        BluetoothPage {
            width: parent.width
            adapter: root.adapter
            active: parent.active
            motion: root.motion
            onDualSenseRequested: device => {
                root.dualSenseDevice = device
                root.page = "bluetooth/dualsense"
            }
        }
    }

    ControlPage {
        panel: root
        name: "bluetooth/dualsense"
        title: I18n.tr("%1 lights").arg(DualSenseLights.model(root.dualSenseDevice ? root.dualSenseDevice.address : ""))

        DualSensePage {
            width: parent.width
            device: root.dualSenseDevice
            motion: root.motion
        }
    }

    ControlPage {
        panel: root
        name: "output"
        title: I18n.tr("Output")

        AudioPage {
            width: parent.width
            source: root.status.output
            motion: root.motion
        }
    }

    ControlPage {
        panel: root
        name: "input"
        title: I18n.tr("Input")

        AudioPage {
            width: parent.width
            input: true
            source: root.status.input
            motion: root.motion
        }
    }

    ControlPage {
        panel: root
        name: "fans"
        title: I18n.tr("Fans")

        FansPage {
            width: parent.width
            motion: root.motion
        }
    }

    ControlPage {
        panel: root
        name: "power"
        title: I18n.tr("Power")

        PowerPage {
            width: parent.width
            active: parent.active
            motion: root.motion
            onActed: root.close()
        }
    }

    ControlPage {
        panel: root
        name: "display"
        title: I18n.tr("Display")

        DisplayPage {
            width: parent.width
            active: parent.active
            motion: root.motion
        }
    }

    ControlPage {
        panel: root
        name: "keyboard"
        title: I18n.tr("Keyboard")

        KeyboardPage {
            width: parent.width
            motion: root.motion
        }
    }

    ControlPage {
        panel: root
        name: "apps"
        title: I18n.tr("Running")

        AppsPage {
            width: parent.width
            active: parent.active
            motion: root.motion
            maxHeight: root.maxPageHeight
            onActed: root.close()
        }
    }

    // One page for the section list and for each section; the title follows the section.
    ControlPage {
        panel: root
        name: "settings"
        current: root.onSettings
        readonly property var section: SettingsModel.section(root.settingsSection)
        title: root.settingsSection === "" ? I18n.tr("Settings") : section ? I18n.tr(section.title) : ""

        SettingsPages {
            width: parent.width
            section: root.settingsSection
            motion: root.motion
            active: parent.active
            maxHeight: root.maxPageHeight
            onSectionChosen: id => root.page = root.settingsPrefix + id
        }
    }

    PageLayer {
        home: true
        motion: root.motion
        shown: root.page === ""
        x: root.pad
        y: root.contentY
        width: root.gridWidth
        height: grid.height

        // One page, groups split by hairlines: links, faders, usage, fans. Rules take a gap either
        // side so each sits midway between its groups.
        Column {
            id: grid
            width: root.gridWidth
            spacing: root.gap

            Item {
                id: links
                width: parent.width
                height: Theme.rowHeight
                readonly property real cell: (width - Theme.line - root.gap * 2) / 2

                ToggleTile {
                    width: links.cell
                    motion: root.motion
                    visible: !!root.wifiDevice
                    icon: Networking.wifiEnabled ? "wifi" : "wifi-off"
                    wifiBars: root.status.network.wifi ? root.status.network.bars : 3
                    on: Networking.wifiEnabled
                    title: I18n.tr("Wi-Fi")
                    subtitle: !Networking.wifiEnabled ? I18n.tr("Off")
                        : root.status.network.wifiNetwork ? root.status.network.wifiNetwork.name
                        : I18n.tr("Not connected")
                    onToggled: Networking.wifiEnabled = !Networking.wifiEnabled
                    onOpened: root.page = "wifi"
                }

                // Without a Wi-Fi card, the same place holds the wired link: the knob is the kill switch
                // for all networking, the row opens the link's details and throughput.
                ToggleTile {
                    width: links.cell
                    motion: root.motion
                    visible: !root.wifiDevice
                    icon: WiredSource.on && WiredSource.address !== "" ? "ethernet" : "ethernet-off"
                    on: WiredSource.on
                    title: I18n.tr("Ethernet")
                    subtitle: !WiredSource.on ? I18n.tr("Off")
                        : WiredSource.address === "" ? I18n.tr("Not connected")
                        : WiredSource.address
                    onToggled: WiredSource.toggle()
                    onOpened: root.page = "ethernet"
                }

                Rule {
                    vertical: true
                    x: links.cell + root.gap
                    height: Theme.knobSize
                    anchors.verticalCenter: parent.verticalCenter
                    visible: bluetooth.visible
                }

                ToggleTile {
                    id: bluetooth
                    readonly property bool enabledNow: !!root.adapter && root.adapter.enabled
                    x: links.width - width
                    width: links.cell
                    motion: root.motion
                    visible: !!root.adapter
                    icon: enabledNow ? "bluetooth" : "bluetooth-off"
                    on: enabledNow
                    title: I18n.tr("Bluetooth")
                    subtitle: !enabledNow ? I18n.tr("Off")
                        : root.connectedDevices.length === 1 ? root.connectedDevices[0].name
                        : root.connectedDevices.length > 1 ? I18n.tr("%1 devices").arg(root.connectedDevices.length)
                        : I18n.tr("On")
                    onToggled: root.adapter.enabled = !root.adapter.enabled
                    onOpened: root.page = "bluetooth"
                }
            }

            Rule { width: parent.width }

            Column {
                id: faders
                width: parent.width
                spacing: root.gap
                visible: root.status.output.available || root.status.input.available || Brightness.available
                    || display.visible || KeyboardBacklight.available

                SliderTile {
                    width: parent.width
                    motion: root.motion
                    visible: root.status.output.available
                    title: I18n.tr("Volume")
                    icon: root.status.output.muted || root.status.output.level <= 0.005 ? "volume-muted" : "volume"
                    value: root.status.output.level
                    muted: root.status.output.muted
                    meter: Meter.output
                    onMoved: next => {
                        const audio = root.status.output.sink.audio
                        audio.muted = false
                        audio.volume = next
                    }
                    onToggled: root.status.output.sink.audio.muted = !root.status.output.muted
                    opens: true
                    onOpened: root.page = "output"
                }

                // An input that cannot be heard (Status/Inputs: nothing plugged in, or the lid shut over the
                // built-in microphone) is drawn in graphite with no level, and can't be set or muted.
                SliderTile {
                    readonly property bool heard: Inputs.heard(root.status.input.sink)
                    width: parent.width
                    motion: root.motion
                    visible: root.status.input.available
                    title: I18n.tr("Microphone")
                    icon: !heard || root.status.input.muted || root.status.input.level <= 0.005
                        ? "microphone-muted" : "microphone"
                    value: root.status.input.level
                    muted: root.status.input.muted
                    adjustable: heard
                    toggleable: heard
                    meter: heard ? Meter.input : NaN
                    meterActive: heard && Meter.inputInUse
                    onMoved: next => {
                        const audio = root.status.input.sink.audio
                        audio.muted = false
                        audio.volume = next
                    }
                    onToggled: root.status.input.sink.audio.muted = !root.status.input.muted
                    opens: true
                    onOpened: root.page = "input"
                }

                SliderTile {
                    width: parent.width
                    motion: root.motion
                    visible: Brightness.available
                    title: I18n.tr("Brightness")
                    icon: "brightness"
                    toggleable: false
                    value: Brightness.level
                    onMoved: next => Brightness.set(next)
                    adjustable: !AutoBrightness.active
                    opens: true
                    onOpened: root.page = "display"
                }

                // Without a backlight there's no slider to open the display page from.
                ToggleTile {
                    id: display
                    width: parent.width
                    motion: root.motion
                    visible: !Brightness.available && Displays.available
                    icon: "monitor"
                    toggleable: false
                    title: I18n.tr("Display")
                    subtitle: Displays.outputs.map(output => I18n.tr("%1 Hz").arg(Displays.hertz(output.current)))
                        .join(" · ") + (Idle.installed ? " · " + I18n.tr("turns off after %1").arg(root.screenOffLabel) : "")
                    onOpened: root.page = "display"
                }

                SliderTile {
                    width: parent.width
                    motion: root.motion
                    visible: KeyboardBacklight.available
                    title: I18n.tr("Keyboard brightness")
                    icon: "keyboard"
                    toggleable: false
                    value: KeyboardBacklight.level
                    onMoved: next => KeyboardBacklight.set(next)
                    opens: true
                    onOpened: root.page = "keyboard"
                }
            }

            Rule {
                width: parent.width
                visible: faders.visible
            }

            UsageTile {
                width: parent.width
                motion: root.motion
                values: ({
                    memory: SystemSource.memory,
                    memoryPressure: SystemSource.memoryPressure,
                    cpu: SystemSource.cpu,
                    cpuTemperature: root.degrees(SystemSource.cpuTemperature),
                    gpu: SystemSource.gpu,
                    gpuTemperature: root.degrees(SystemSource.gpuTemperature),
                    gpuPower: SystemSource.gpuPower,
                    disk: SystemSource.disk
                })
                readings: [
                    { icon: "memory", name: I18n.tr("Memory"), key: "memory",
                      details: SystemSource.hasPressure ? [{ key: "memoryPressure", suffix: I18n.tr("% wait") }] : [] },
                    { icon: "cpu", name: I18n.tr("CPU"), key: "cpu",
                      details: SystemSource.hasCpuTemperature ? [{ key: "cpuTemperature", suffix: "°" }] : [] }
                ].concat(SystemSource.hasGpu ? [
                    { icon: "gpu", name: I18n.tr("Graphics"), key: "gpu",
                      details: [{ key: "gpuTemperature", suffix: "°" }, { key: "gpuPower", suffix: " W" }] }
                ] : []).concat([
                    { icon: "disk", name: I18n.tr("Disk"), key: "disk" }
                ])
            }

            Rule { width: parent.width }

            // What's running, and how much of it has no window left to show for itself.
            ToggleTile {
                width: parent.width
                motion: root.motion
                icon: "view-large"
                toggleable: false
                readonly property int hidden: RunningApps.apps.filter(app => app.windows === 0).length
                on: hidden > 0
                title: I18n.tr("Running")
                subtitle: (RunningApps.apps.length === 1 ? I18n.tr("1 app")
                        : I18n.tr("%1 apps").arg(RunningApps.apps.length))
                    + (hidden > 0 ? " · " + I18n.tr("%1 without a window").arg(hidden) : "")
                onOpened: root.page = "apps"
            }

            Rule {
                width: parent.width
                visible: fans.visible
            }

            ToggleTile {
                id: fans
                width: parent.width
                motion: root.motion
                visible: FanSource.available || FanControl.ready
                icon: "fan"
                toggleable: false
                on: FanControl.manualCount > 0
                title: I18n.tr("Fans")
                // The sysfs poller rests while the helper reports, so take speeds from whichever is live.
                subtitle: (FanControl.manualCount > 0 ? I18n.tr("Manual") : I18n.tr("Auto")) + " · "
                    + FanSource.rpmText(FanControl.ready ? FanControl.fastest : FanSource.fastest)
                onOpened: root.page = "fans"
            }
        }
    }

    anchor: StatusIndicator {
        id: status
        housed: false
        diameter: root.diameter
        edge: root.edge
        attach: root.attach
        motion: root.motion
        batteryPercentage: root.batteryPercentage
        tailLabelSize: root.tailLabelSize
        closeAction: root.closeInAnchor
        labelSuppressed: root.opened && !root.lent
    }
}
