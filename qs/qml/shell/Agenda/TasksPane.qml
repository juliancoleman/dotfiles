import QtQuick
import ".."
import "../Common"
import "../Control"

// Beside the month: the tracker's issues. Its heading sits on the same line and rule as the month's.
// Nothing here is pressed; it is read.
Item {
    id: pane

    required property Item clock
    readonly property int lineGap: Theme.px(6)
    readonly property int columnGap: Theme.px(8)
    // What the column would need to show every task without scrolling; the clock makes room up to a limit.
    readonly property real fullHeight: clock.monthHeaderH + 6 + page.implicitHeight

    FontMetrics {
        id: taskFace
        font.family: Theme.fontFamily
        font.pixelSize: Theme.textLabel
    }

    // A newly opened calendar is read from the top.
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
        contentHeight: page.implicitHeight
        magnification: pane.clock.openZoom

        Column {
            id: page
            width: parent.width
            spacing: pane.lineGap

            Repeater {
                model: AgendaService.tasks

                Item {
                    id: task
                    required property string modelData
                    width: page.width
                    implicitHeight: taskTitle.implicitHeight

                    // An open circle, the way an undone thing is marked on paper.
                    Rectangle {
                        y: Math.round((taskFace.height - height) / 2)
                        width: Theme.px(6)
                        height: width
                        radius: width / 2
                        color: Theme.clear
                        border.width: Theme.line
                        border.color: Theme.textSecondary
                    }

                    Text {
                        id: taskTitle
                        x: Theme.px(6) + pane.columnGap
                        width: parent.width - x
                        text: task.modelData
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
                visible: AgendaService.tasks.length === 0
                width: page.width
                horizontalAlignment: Text.AlignLeft
                topPadding: 0
                bottomPadding: 0
                text: I18n.tr("No tasks")
            }
        }
    }
}
