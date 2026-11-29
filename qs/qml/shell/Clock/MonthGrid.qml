import QtQuick
import "../Common"

Item {
    id: grid

    property int year: 1970
    property int month: 0
    property date today: new Date()
    property string localeName: "en"
    property string motion: "easeOut"

    readonly property int cell: Theme.px(24)
    // Hairline between cells.
    readonly property int gap: 2
    readonly property int weekHeight: Theme.px(16)
    readonly property int columns: 7
    property int rows: 6
    property real rowSpan: 6
    readonly property var weekdayLabels: localeName === "jp"
        ? ["日", "月", "火", "水", "木", "金", "土"]
        : ["S", "M", "T", "W", "T", "F", "S"]

    implicitWidth: columns * cell + (columns - 1) * gap
    // The 6 below the weekday row is mirrored by ClockWidget.maxGridHeight, which stays literal with it.
    implicitHeight: weekHeight + 6 + rowSpan * cell + Math.max(0, rowSpan - 1) * gap
    // The height the month is at, or on its way to, when the number of weeks changes.
    readonly property real restHeight: weekHeight + 6 + rows * cell + Math.max(0, rows - 1) * gap
    clip: true

    property var days: []
    property string todayKey: ""
    property real slideX: 0
    property real slideFade: 1
    // Days that carry a dot, by "2026-12-05"; any value marks the day.
    property var marks: ({})
    // With `selectable`, a day is a button that reports itself, and `selectedKey`'s day wears a ring.
    property bool selectable: false
    property string selectedKey: ""
    signal chosen(int year, int month, int day)

    function weekRows(nextYear, nextMonth) {
        const firstDow = new Date(nextYear, nextMonth, 1).getDay()
        const length = new Date(nextYear, nextMonth + 1, 0).getDate()
        return Math.ceil((firstDow + length) / 7)
    }

    function rebuild(nextYear, nextMonth) {
        const count = weekRows(nextYear, nextMonth)
        rows = count
        const first = new Date(nextYear, nextMonth, 1)
        const start = new Date(nextYear, nextMonth, 1 - first.getDay())
        const next = []
        for (var i = 0; i < count * columns; ++i) {
            const cellDate = new Date(start.getFullYear(), start.getMonth(), start.getDate() + i)
            const pad = n => (n < 10 ? "0" : "") + n
            next.push({
                day: cellDate.getDate(),
                month: cellDate.getMonth(),
                year: cellDate.getFullYear(),
                key: cellDate.getFullYear() + "-" + pad(cellDate.getMonth() + 1) + "-" + pad(cellDate.getDate()),
                name: cellDate.toLocaleDateString(Qt.locale(I18n.qtLocale), Locale.LongFormat),
                inMonth: cellDate.getFullYear() === nextYear && cellDate.getMonth() === nextMonth,
                today: cellDate.getFullYear() === today.getFullYear()
                    && cellDate.getMonth() === today.getMonth()
                    && cellDate.getDate() === today.getDate()
            })
        }
        days = next
    }

    function show(nextYear, nextMonth, animate) {
        const had = days.length > 0
        const forward = nextYear > year || (nextYear === year && nextMonth > month)
        const backward = nextYear < year || (nextYear === year && nextMonth < month)
        const same = nextYear === year && nextMonth === month
        year = nextYear
        month = nextMonth
        rebuild(nextYear, nextMonth)
        if (!animate || motion === "none") {
            rowEase.stop()
            rowSpan = rows
        } else if (Math.abs(rowSpan - rows) > 0.05) {
            rowEase.stop()
            rowEase.from = rowSpan
            rowEase.to = rows
            rowEase.start()
        }
        if (!animate || motion === "none" || !had || same || (!forward && !backward)) {
            slideEase.stop()
            fadeEase.stop()
            slideX = 0
            slideFade = 1
            return
        }
        const kick = (forward ? 1 : -1) * Theme.px(18)
        slideEase.stop()
        fadeEase.stop()
        slideX += kick
        slideFade = Math.min(slideFade, 0.45)
        slideEase.from = slideX
        slideEase.to = 0
        fadeEase.from = slideFade
        fadeEase.to = 1
        slideEase.start()
        fadeEase.start()
    }

    onTodayChanged: {
        if (!today || isNaN(today.getTime()))
            return
        const key = today.getFullYear() + "-" + today.getMonth() + "-" + today.getDate()
        if (key === todayKey)
            return
        todayKey = key
        if (days.length)
            rebuild(year, month)
    }

    Row {
        spacing: grid.gap

        Repeater {
            model: grid.weekdayLabels

            Text {
                required property string modelData
                width: grid.cell
                height: grid.weekHeight
                text: modelData
                color: Theme.textSecondary
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                font.family: Theme.fontFamily
                font.pixelSize: Theme.textCaption
                font.weight: Theme.clockFontWeight
            }
        }
    }

    Item {
        y: grid.weekHeight + 6
        width: grid.implicitWidth
        height: grid.rows * grid.cell + (grid.rows - 1) * grid.gap
        clip: true

        // Planner lines between weeks; they stay put while the days slide across them.
        Repeater {
            model: Math.max(0, grid.rows - 1)

            Rule {
                required property int index
                width: parent.width
                y: (index + 1) * (grid.cell + grid.gap) - grid.gap / 2 - height / 2
            }
        }

        Item {
            x: grid.slideX
            width: parent.width
            height: parent.height
            opacity: grid.slideFade

            Repeater {
                model: grid.days

                HoverButton {
                    required property var modelData
                    required property int index
                    x: (index % grid.columns) * (grid.cell + grid.gap)
                    y: Math.floor(index / grid.columns) * (grid.cell + grid.gap)
                    width: grid.cell
                    height: grid.cell
                    motion: grid.motion
                    round: true
                    // The arrow keys turn the months; the days are picked with the pointer.
                    focusable: false
                    enabled: grid.selectable
                    outlined: grid.selectable && modelData.key === grid.selectedKey
                    label: modelData.name
                    onActivated: grid.chosen(modelData.year, modelData.month, modelData.day)

                    // Today: marked by the blue-black ink alone.
                    Text {
                        anchors.centerIn: parent
                        text: modelData.day
                        color: modelData.today ? Theme.today
                             : modelData.inMonth ? Theme.textPrimary : Theme.statusDim
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        font.family: Theme.latinFontFamily
                        font.pixelSize: Theme.textBody
                        font.weight: Theme.clockFontWeight
                        font.features: ({ "tnum": 1 })
                    }

                    // Something is on that day.
                    Rectangle {
                        visible: grid.marks[modelData.key] !== undefined
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: parent.height - height - Theme.px(2)
                        width: Theme.px(3)
                        height: width
                        radius: width / 2
                        color: modelData.today ? Theme.today
                             : modelData.inMonth ? Theme.textSecondary : Theme.statusDim
                    }
                }
            }
        }
    }

    NumberAnimation {
        id: rowEase
        target: grid
        property: "rowSpan"
        duration: Theme.durationFor(grid.motion)
        easing.type: Theme.easingFor(grid.motion)
        easing.overshoot: Theme.springOvershoot
    }

    NumberAnimation {
        id: slideEase
        target: grid
        property: "slideX"
        duration: Theme.durationFor(grid.motion)
        easing.type: Theme.easingFor(grid.motion)
        easing.overshoot: Theme.springOvershoot
    }

    NumberAnimation {
        id: fadeEase
        target: grid
        property: "slideFade"
        duration: Math.round(Theme.durationFor(grid.motion) * 0.72)
        easing.type: Theme.settleFor(grid.motion)
    }
}
