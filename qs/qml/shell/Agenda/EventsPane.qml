import QtQuick
import ".."
import "../Common"
import "../Control"

// Under the month: the chosen day's events. Nothing here is pressed; it is read.
Item {
    id: pane

    required property Item clock
    readonly property date day: clock.selectedDay
    readonly property var events: AgendaService.days[AgendaService.key(day)] || []
    readonly property real dayStart: new Date(day.getFullYear(), day.getMonth(), day.getDate()).getTime()
    readonly property real dayEnd: new Date(day.getFullYear(), day.getMonth(), day.getDate() + 1).getTime()
    readonly property int lineGap: Theme.px(6)
    readonly property int columnGap: Theme.px(8)
    // The least the clock keeps under the month, the caption and one line; and what the whole day asks for.
    readonly property real floorHeight: scroller.y + Math.ceil(timeFace.height)
    readonly property real fullHeight: scroller.y + page.implicitHeight
    // Titles start on one line, the same from day to day: after the widest a time of day or "All day" gets,
    // and further over only on a day that has something longer to say.
    readonly property real timeColumn: {
        let widest = Math.max(timeFace.advanceWidth(I18n.tr("All day")),
                              timeFace.advanceWidth(I18n.timeOfDay(22, 0, ClockConfig.use24Hour, true)))
        for (const event of events)
            widest = Math.max(widest, timeFace.advanceWidth(when(event)))
        return Math.ceil(widest)
    }

    // When an event happens on the chosen day: its start, or how it reaches into the day from before.
    function when(event) {
        const clockTime = ms => {
            const at = new Date(ms)
            return I18n.timeOfDay(at.getHours(), at.getMinutes(), ClockConfig.use24Hour, true)
        }
        if (event.allDay || event.start < dayStart && event.end >= dayEnd)
            return I18n.tr("All day")
        if (event.start < dayStart)
            return I18n.tr("Until %1").arg(clockTime(event.end))
        return clockTime(event.start)
    }

    FontMetrics {
        id: timeFace
        font.family: Theme.fontFamily
        font.pixelSize: Theme.textLabel
        font.features: ({ "tnum": 1 })
    }

    // A newly opened calendar and a newly picked day are read from the top.
    onDayChanged: scroller.contentY = 0
    Connections {
        target: pane.clock
        function onCalendarOpenChanged() {
            if (pane.clock.calendarOpen)
                scroller.contentY = 0
        }
    }

    // A press here is not a press on the clock, which would close the calendar.
    MouseArea {
        anchors.fill: parent
    }

    // The caption names the day, since the day it lists need not be in the month shown.
    SectionHeader {
        id: caption
        y: Theme.px(8)
        width: parent.width
        text: I18n.tr("Events")
        detail: pane.clock.dayTitle(pane.day)
    }

    MomentumFlickable {
        id: scroller
        y: caption.y + caption.height + pane.lineGap
        width: parent.width
        height: parent.height - y
        contentWidth: width
        contentHeight: page.implicitHeight
        magnification: pane.clock.openZoom

        Column {
            id: page
            width: parent.width
            spacing: pane.lineGap

            Repeater {
                model: pane.events

                Item {
                    id: entry
                    required property var modelData
                    width: page.width
                    implicitHeight: title.implicitHeight

                    Text {
                        width: pane.timeColumn
                        text: pane.when(entry.modelData)
                        color: Theme.textSecondary
                        font: timeFace.font
                    }

                    Text {
                        id: title
                        x: pane.timeColumn + pane.columnGap
                        width: parent.width - x
                        text: entry.modelData.title !== "" ? entry.modelData.title : I18n.tr("Untitled")
                        // Somebody else's words: drawn as written, never as markup.
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                        color: Theme.textPrimary
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.textLabel
                    }
                }
            }

            Note {
                visible: pane.events.length === 0
                width: page.width
                horizontalAlignment: Text.AlignLeft
                topPadding: 0
                bottomPadding: 0
                text: I18n.tr("No events")
            }
        }
    }
}
