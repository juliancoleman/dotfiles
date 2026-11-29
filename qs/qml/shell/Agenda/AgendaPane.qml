import QtQuick
import ".."
import "../Common"
import "../Control"

// The page beside the month: the chosen day's events, then the board's cards. Its heading sits on the
// same line and rule as the month's. Nothing here is pressed; it is read.
Item {
    id: pane

    required property Item clock
    readonly property date day: clock.selectedDay
    readonly property var events: AgendaService.days[AgendaService.key(day)] || []
    readonly property real dayStart: new Date(day.getFullYear(), day.getMonth(), day.getDate()).getTime()
    readonly property real dayEnd: new Date(day.getFullYear(), day.getMonth(), day.getDate() + 1).getTime()
    readonly property int lineGap: Theme.px(6)
    readonly property int columnGap: Theme.px(8)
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

    // A press on the page is not a press on the clock, which would close the calendar.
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
            text: pane.clock.dayTitle(pane.day)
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
        contentHeight: page.implicitHeight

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
                visible: AgendaService.hasCalendar && pane.events.length === 0
                width: page.width
                horizontalAlignment: Text.AlignLeft
                topPadding: 0
                bottomPadding: 0
                text: I18n.tr("No events")
            }

            Repeater {
                model: AgendaService.tasks

                Column {
                    id: group
                    required property var modelData
                    required property int index
                    width: page.width
                    spacing: pane.lineGap
                    // A lane's caption stands a little off whatever is above it.
                    topPadding: index > 0 || AgendaService.hasCalendar ? Theme.px(4) : 0

                    SectionHeader {
                        width: parent.width
                        text: group.modelData.lane
                    }

                    Repeater {
                        model: group.modelData.cards

                        Item {
                            id: card
                            required property string modelData
                            width: group.width
                            implicitHeight: cardTitle.implicitHeight

                            // An open circle, the way an undone thing is marked on paper.
                            Rectangle {
                                y: Math.round((cardFace.height - height) / 2)
                                width: Theme.px(6)
                                height: width
                                radius: width / 2
                                color: Theme.clear
                                border.width: Theme.line
                                border.color: Theme.textSecondary
                            }

                            Text {
                                id: cardTitle
                                x: Theme.px(6) + pane.columnGap
                                width: parent.width - x
                                text: card.modelData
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
                }
            }
        }
    }

    FontMetrics {
        id: cardFace
        font.family: Theme.fontFamily
        font.pixelSize: Theme.textLabel
    }
}
