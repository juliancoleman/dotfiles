import QtQuick
import ".."
import "../Common"
import "../Control"

// Beside the month: the tracker's issues. Its heading sits on the same line and rule as the month's. Under
// it each lane (`agenda.lanes`) that has issues, under its own caption, then what was done on the chosen
// day. Nothing here is pressed; it is read.
//
// The rows are a ListModel kept in step with the agenda by key (an issue's note name, or which caption or
// note a row is), so reading the folder again changes only what changed. A row that arrives grows in and
// fades in, one that leaves fades out and collapses (it stays in the model, `leaving`, until it has), and a
// row that changes place slides there from where it was: the column is laid out at once and the row drawn
// where it stood, easing back to nothing. An issue that is done moves from its lane to the done list that
// way, its mark filling as it goes. What the column is filled with as the calendar opens or a day is
// picked does not arrive row by row; a picked day's list fades in.
Item {
    id: pane

    required property Item clock
    readonly property date day: clock.selectedDay
    readonly property bool onToday: day.getFullYear() === clock.today.getFullYear()
        && day.getMonth() === clock.today.getMonth() && day.getDate() === clock.today.getDate()
    readonly property int lineGap: Theme.px(6)
    readonly property int columnGap: Theme.px(8)
    // Above each caption. The column starts this far up, so the first caption is not pushed down.
    readonly property int sectionGap: Theme.px(14)
    readonly property int markSize: Theme.px(6)
    // The rows' height once every arrival and departure has finished; see `measure`.
    property real restHeight: 0
    // What the column would need to show every task without scrolling; the clock makes room up to a limit.
    // Taken from the rows at rest, so the panel moves once per change, with its own motion, while rows grow.
    readonly property real fullHeight: clock.monthHeaderH + 6 + Math.max(0, restHeight - sectionGap)
    // The done list's opacity while a newly picked day's list fades in.
    property real dayFade: 1

    // The rows the agenda asks for now, in order: { key, kind, title, done, late }. `kind` is "lane" (a
    // lane's caption), "task", "none" (no lane has issues), "done" (the done list's caption) or "nothing"
    // (none was done that day); `late` marks the done list, which fades in when another day is picked.
    function wanted() {
        const rows = []
        const tasks = AgendaService.tasks
        for (const lane of AgendaService.lanes) {
            const inLane = tasks.filter(task => task.lane === lane)
            if (inLane.length === 0)
                continue
            rows.push({ key: "lane:" + lane, kind: "lane", title: lane, done: false, late: false })
            for (const task of inLane)
                rows.push({ key: task.key, kind: "task", title: task.title, done: false, late: false })
        }
        if (rows.length === 0)
            rows.push({ key: "none", kind: "none", title: "", done: false, late: false })
        rows.push({ key: "done", kind: "done", title: "", done: false, late: true })
        const dayKey = AgendaService.key(day)
        const done = AgendaService.done.filter(task => task.day === dayKey)
        for (const task of done)
            rows.push({ key: task.key, kind: "task", title: task.title, done: true, late: true })
        if (done.length === 0)
            rows.push({ key: "nothing", kind: "nothing", title: "", done: false, late: true })
        return rows
    }

    // Brings `rows` in step with `wanted()`. `quietly`, or while the calendar is closed, everything lands at
    // once: rows that leave are gone, rows that arrive are whole.
    function sync(quietly) {
        const want = wanted()
        const quiet = quietly || !clock.calendarOpen
        const keys = {}
        for (const row of want)
            keys[row.key] = true
        // Where each row is drawn now, to slide it from there to its new place.
        const before = {}
        for (let i = 0; i < shown.count; ++i) {
            const item = shown.itemAt(i)
            if (item)
                before[item.key] = item.y + item.shift
        }
        for (let i = rows.count - 1; i >= 0; --i) {
            const row = rows.get(i)
            if (keys[row.key])
                continue
            if (quiet)
                rows.remove(i)
            else if (!row.leaving)
                rows.setProperty(i, "leaving", true)
        }
        // Rows on their way out keep their place; every wanted row is put at `at`, from further down the
        // model if it is there already, else new.
        let at = 0
        for (const row of want) {
            while (at < rows.count && rows.get(at).leaving && !keys[rows.get(at).key])
                ++at
            let found = -1
            for (let j = at; j < rows.count && found < 0; ++j) {
                if (rows.get(j).key === row.key)
                    found = j
            }
            if (found < 0) {
                rows.insert(at, Object.assign({ fresh: !quiet, leaving: false }, row))
            } else {
                if (found !== at)
                    rows.move(found, at, 1)
                const kept = rows.get(at)
                for (const role of ["title", "done", "late"]) {
                    if (kept[role] !== row[role])
                        rows.setProperty(at, role, row[role])
                }
                if (kept.leaving)
                    rows.setProperty(at, "leaving", false)
            }
            ++at
        }
        page.forceLayout()
        for (let i = 0; i < shown.count; ++i) {
            const item = shown.itemAt(i)
            if (!item)
                continue
            if (quiet)
                item.land()
            else if (before[item.key] !== undefined)
                item.slideFrom(before[item.key])
        }
        measure()
    }

    function measure() {
        let sum = 0
        for (let i = 0; i < shown.count; ++i) {
            const item = shown.itemAt(i)
            if (item)
                sum += item.restHeight
        }
        restHeight = sum
    }

    // Takes out the rows that have finished leaving.
    function sweep() {
        for (let i = rows.count - 1; i >= 0; --i) {
            const item = shown.itemAt(i)
            if (rows.get(i).leaving && item && item.gone)
                rows.remove(i)
        }
        measure()
    }

    // A picked day is read where its done list starts, and that list fades in. The caption goes a fade's
    // length down, so the scrolled edge's fade does not dim it. The calendar opening picks today; it is read
    // from the top.
    onDayChanged: {
        sync(true)
        if (!clock.calendarOpen)
            return
        dayFade = 0
        dayEase.aim(1)
        for (let i = 0; i < shown.count; ++i) {
            const item = shown.itemAt(i)
            if (item && item.kind === "done") {
                scrollEase.aim(Math.max(0, Math.min(item.y - Theme.scrollFade, scroller.contentHeight - scroller.height)))
                break
            }
        }
    }
    Component.onCompleted: sync(true)

    // The two lists change one after the other when an issue is done; they are taken in step together, so
    // the issue moves rather than leaving and coming back.
    Connections {
        target: AgendaService
        function onTasksChanged() {
            Qt.callLater(pane.sync, false)
        }
        function onDoneChanged() {
            Qt.callLater(pane.sync, false)
        }
        function onLanesChanged() {
            Qt.callLater(pane.sync, false)
        }
    }

    // A newly opened calendar is read from the top.
    Connections {
        target: pane.clock
        function onCalendarOpenChanged() {
            if (pane.clock.calendarOpen) {
                scrollEase.stop()
                scroller.contentY = 0
            }
        }
    }

    Tween { id: dayEase; target: pane; property: "dayFade"; motion: pane.clock.motion; easing.type: Theme.settleFor(pane.clock.motion) }
    Tween { id: scrollEase; target: scroller; property: "contentY"; motion: pane.clock.motion; overshoot: 0 }

    FontMetrics {
        id: taskFace
        font.family: Theme.fontFamily
        font.pixelSize: Theme.textLabel
    }

    ListModel {
        id: rows
    }

    // A press here is not a press on the clock, which would close the calendar.
    MouseArea {
        anchors.fill: parent
    }

    Item {
        width: parent.width
        height: pane.clock.headerH

        Text {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: I18n.tr("Tasks")
            elide: Text.ElideRight
            color: Theme.textPrimary
            font.family: Theme.fontFamily
            font.pixelSize: Theme.textBody
            font.weight: Theme.fontWeightStrong
        }

        Rule {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
        }
    }

    MomentumFlickable {
        id: scroller
        y: pane.clock.headerH + 6
        width: parent.width
        height: parent.height - y
        contentWidth: width
        contentHeight: Math.max(0, page.height - pane.sectionGap)
        magnification: pane.clock.openZoom

        Column {
            id: page
            y: -pane.sectionGap
            width: parent.width

            Repeater {
                id: shown
                model: rows
                onItemAdded: Qt.callLater(pane.measure)
                onItemRemoved: Qt.callLater(pane.measure)

                Item {
                    id: row
                    required property string key
                    required property string kind
                    required property string title
                    required property bool done
                    required property bool late
                    required property bool fresh
                    required property bool leaving
                    // How much of the row is there (height), how much of it is drawn (opacity), and how far
                    // it is drawn from its place.
                    property real grow: 1
                    property real ink: 1
                    property real shift: 0
                    // Left the column, and may be taken out of the model.
                    property bool gone: false
                    readonly property bool caption: kind === "lane" || kind === "done" || kind === "none"
                    readonly property real pad: caption ? pane.sectionGap : pane.lineGap
                    readonly property real wholeHeight: pad + (kind === "task" ? taskTitle.implicitHeight
                        : kind === "lane" || kind === "done" ? header.implicitHeight : note.implicitHeight)
                    readonly property real restHeight: leaving ? 0 : wholeHeight
                    width: page.width
                    height: Math.max(0, wholeHeight * grow)
                    opacity: Math.max(0, ink) * (late ? pane.dayFade : 1)
                    clip: grow < 1
                    transform: Translate { y: row.shift }

                    onRestHeightChanged: Qt.callLater(pane.measure)
                    onLeavingChanged: {
                        gone = false
                        growEase.aim(leaving ? 0 : 1)
                        inkEase.aim(leaving ? 0 : 1)
                        if (leaving && !growEase.running)
                            leave()
                    }
                    Component.onCompleted: {
                        if (!fresh)
                            return
                        grow = 0
                        ink = 0
                        growEase.aim(1)
                        inkEase.aim(1)
                    }

                    function leave() {
                        gone = true
                        Qt.callLater(pane.sweep)
                    }

                    // Whole and in place at once.
                    function land() {
                        growEase.stop()
                        inkEase.stop()
                        shiftEase.stop()
                        grow = 1
                        ink = 1
                        shift = 0
                    }

                    function slideFrom(drawnAt) {
                        if (Math.abs(drawnAt - y) < 0.5)
                            return
                        shift = drawnAt - y
                        shiftEase.aim(0)
                    }

                    Tween {
                        id: growEase
                        target: row
                        property: "grow"
                        motion: pane.clock.motion
                        onFinished: if (row.leaving) row.leave()
                    }
                    Tween {
                        id: inkEase
                        target: row
                        property: "ink"
                        motion: pane.clock.motion
                        easing.type: Theme.settleFor(pane.clock.motion)
                    }
                    Tween { id: shiftEase; target: row; property: "shift"; motion: pane.clock.motion }

                    SectionHeader {
                        id: header
                        visible: row.kind === "lane" || row.kind === "done"
                        y: row.pad
                        width: parent.width
                        // A lane is named as the tracker names it.
                        text: row.kind === "lane" ? row.title
                            : pane.onToday ? I18n.tr("Done today") : I18n.tr("Done %1").arg(pane.clock.dayTitle(pane.day))
                    }

                    Note {
                        id: note
                        visible: row.kind === "none" || row.kind === "nothing"
                        y: row.pad
                        width: parent.width
                        horizontalAlignment: Text.AlignLeft
                        topPadding: 0
                        bottomPadding: 0
                        text: row.kind === "none" ? I18n.tr("No tasks") : I18n.tr("Nothing done")
                    }

                    // An open circle, the way an undone thing is marked on paper; filled once it is done.
                    Rectangle {
                        visible: row.kind === "task"
                        y: row.pad + Math.round((taskFace.height - height) / 2)
                        width: pane.markSize
                        height: width
                        radius: width / 2
                        color: row.done ? Theme.textSecondary : Theme.clear
                        border.width: Theme.line
                        border.color: Theme.textSecondary

                        Behavior on color {
                            Settle { motion: pane.clock.motion }
                        }
                    }

                    Text {
                        id: taskTitle
                        visible: row.kind === "task"
                        x: pane.markSize + pane.columnGap
                        y: row.pad
                        width: parent.width - x
                        text: row.title
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                        color: row.done ? Theme.textSecondary : Theme.textPrimary
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.textLabel

                        Behavior on color {
                            Settle { motion: pane.clock.motion }
                        }
                    }
                }
            }
        }
    }
}
