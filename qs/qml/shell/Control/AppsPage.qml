import QtQuick
import "../Clock"
import "../Common"

// What is running, as a "Force Quit" list: the apps, then any service started by hand. An app with no
// window says so, since that is the leftover that keeps a relaunch from showing anything; beside it, how
// long the app has run, and at the row's end its memory over its median CPU of the last hour. Quitting
// asks every process of the app to end; force quitting ends them, and takes a second click on the same
// row. The desktop's own services are not listed: stopping the wallpaper or the compositor is nobody's
// wish.
Item {
    id: page

    property bool active: false
    property string motion: "easeOut"
    property real maxHeight: Infinity
    // The row whose force action is waiting for its second click: "app <key>" or "service <unit>".
    property string armed: ""
    // A window was brought forward; the panel in front of it closes.
    signal acted()

    implicitHeight: list.implicitHeight

    onActiveChanged: armed = ""

    function counted(n, one, many) {
        return n === 1 ? I18n.tr(one) : I18n.tr(many).arg(n)
    }

    // Whole minutes at most: "<1 min", "12 min", "3 h 5 min", "2 d 4 h".
    function runTime(minutes) {
        if (isNaN(minutes))
            return ""
        if (minutes < 1)
            return I18n.tr("<1 min")
        if (minutes < 60)
            return I18n.tr("%1 min").arg(minutes)
        const hours = Math.floor(minutes / 60)
        if (hours < 24)
            return I18n.tr("%1 h %2 min").arg(hours).arg(minutes % 60)
        return I18n.tr("%1 d %2 h").arg(Math.floor(hours / 24)).arg(hours % 24)
    }

    function appStatus(app, use) {
        const windows = app.windows > 0 ? counted(app.windows, "1 window", "%1 windows") : I18n.tr("No window")
        const time = use ? runTime(use.minutes) : ""
        return time === "" ? windows : windows + " · " + time
    }

    // A reading as ticker parts (see Reading): one decimal under ten, as file sizes are written.
    function decimalParts(value, unit) {
        if (isNaN(value))
            return [{ value: NaN, unit: "" }]
        if (value >= 9.95)
            return [{ value: Math.round(value), unit: unit }]
        const tenths = Math.round(value * 10)
        return [{ value: Math.floor(tenths / 10), unit: "." }, { value: tenths % 10, unit: unit }]
    }

    function memoryParts(bytes) {
        return bytes >= 999.5e6 ? decimalParts(bytes / 1e9, I18n.tr("GB")) : decimalParts(bytes / 1e6, I18n.tr("MB"))
    }

    // The first click on a force action arms it; the second, on the same row, carries it out.
    function force(id, act) {
        if (armed !== id) {
            armed = id
            disarm.restart()
            return
        }
        armed = ""
        act()
    }

    // Numbers on tickers, each followed by its unit: `parts` is [{ value, unit }], where a "." unit makes
    // the next number the decimal. A NaN value is the ticker's dash, without its unit; `label` follows the
    // last part either way, so a reading still to come says what it will be. Every part stands on its
    // number's top and hangs its unit and label from the number's baseline, so a part whose unit is set
    // smaller ("GB" after the decimal, against "." after the whole number) can't sit higher or lower.
    component Reading: Row {
        id: reading

        property var parts: []
        property string label: ""
        property real size: Theme.textCaption

        Repeater {
            // A count, not the parts themselves: the tickers stay, and roll as the values change.
            model: reading.parts.length

            Row {
                id: part
                required property int index
                readonly property var given: reading.parts[index] || ({ value: NaN, unit: "" })
                readonly property bool point: given.unit === "."
                spacing: point || given.unit === "%" ? 0 : Theme.px(2)

                TickerNumber {
                    id: number
                    value: part.given.value
                    motion: page.motion
                    color: Theme.textPrimary
                    fontPixelSize: reading.size
                    fontWeight: Font.Normal
                }

                Text {
                    id: unit
                    anchors.baseline: number.baseline
                    visible: !isNaN(part.given.value) && text !== ""
                    text: part.given.unit
                    color: part.point ? Theme.textPrimary : Theme.textSecondary
                    font.family: Theme.latinFontFamily
                    font.pixelSize: part.point ? reading.size : Theme.textCaption
                }

                Text {
                    anchors.baseline: number.baseline
                    visible: reading.label !== "" && part.index === reading.parts.length - 1
                    leftPadding: Theme.px(3)
                    text: reading.label
                    color: Theme.textSecondary
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.textCaption
                }
            }
        }
    }

    Timer {
        id: disarm
        interval: 4000
        onTriggered: page.armed = ""
    }

    ListGroup {
        id: list
        width: parent.width
        maxHeight: page.maxHeight
        spacing: 2

        SectionHeader {
            width: parent.width
            text: I18n.tr("Apps")
        }

        Repeater {
            model: RunningApps.apps

            ListRow {
                id: app
                required property var modelData
                readonly property string id: "app " + modelData.key
                readonly property bool isArmed: page.armed === id
                readonly property var use: RunningApps.usage[modelData.key]
                // Not parent.width: a row outlives its place in the list for a moment when the list changes.
                width: list.width
                motion: page.motion
                image: modelData.icon
                title: modelData.name
                subtitle: isArmed ? I18n.tr("Click again to force quit") : page.appStatus(modelData, use)
                // Memory on the title's line, the median CPU on the subtitle's, both ending on one edge so
                // the rows read as a column.
                aside: Column {
                    spacing: 1

                    Reading {
                        anchors.right: parent.right
                        parts: page.memoryParts(app.use ? app.use.memory : NaN)
                        size: Theme.textBody
                    }

                    Reading {
                        anchors.right: parent.right
                        parts: page.decimalParts(app.use ? app.use.cpu * 100 : NaN, "%")
                        label: I18n.tr("CPU")
                    }
                }
                current: isArmed
                actions: [
                    { id: "quit", icon: "close", label: I18n.tr("Quit") },
                    { id: "force", icon: "power-off", label: I18n.tr("Force quit") }
                ]
                onActivated: {
                    if (modelData.windows === 0)
                        return
                    RunningApps.focus(modelData)
                    page.acted()
                }
                onActionTriggered: action => {
                    if (action === "force") {
                        page.force(id, () => RunningApps.forceQuit(modelData))
                    } else {
                        page.armed = ""
                        RunningApps.quit(modelData)
                    }
                }
            }
        }

        Note {
            width: parent.width
            visible: RunningApps.apps.length === 0
            text: I18n.tr("Nothing open")
        }

        Item {
            width: parent.width
            height: Theme.tileGap
            visible: RunningApps.services.length > 0
        }

        SectionHeader {
            width: parent.width
            visible: RunningApps.services.length > 0
            text: I18n.tr("Services")
        }

        Repeater {
            model: RunningApps.services

            ListRow {
                id: service
                required property var modelData
                readonly property string id: "service " + modelData.unit
                readonly property bool isArmed: page.armed === id
                width: list.width
                motion: page.motion
                title: modelData.about || modelData.name
                subtitle: isArmed ? I18n.tr("Click again to force stop") : modelData.name
                current: isArmed
                actions: [
                    { id: "stop", icon: "close", label: I18n.tr("Stop") },
                    { id: "force", icon: "power-off", label: I18n.tr("Force stop") }
                ]
                onActionTriggered: action => {
                    if (action === "force") {
                        page.force(id, () => RunningApps.killService(modelData))
                    } else {
                        page.armed = ""
                        RunningApps.stopService(modelData)
                    }
                }
            }
        }
    }
}
