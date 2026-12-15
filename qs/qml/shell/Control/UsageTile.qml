import QtQuick
import "../Clock"
import "../Common"
import "../Status"

// Memory, CPU, graphics, disk: each a ring around its glyph with the percentage rolling beneath, like the
// bar, and under that, smaller, what else the part reports (a temperature, a draw, memory pressure).
Tile {
    id: tile

    // [{ icon, name, key, details }]: which columns there are. `key` names the column's 0..1 fraction in
    // `values`; details are [{ key, suffix }] read in that order on one line. The columns change only when
    // what the machine reports does, and the readings arrive through `values`, so a new reading rolls the
    // digits rather than drawing the tile anew.
    property var readings: []
    // key → number, NaN until known.
    property var values: ({})
    readonly property bool detailed: readings.some(reading => (reading.details || []).length > 0)

    function value(key) {
        const found = values[key]
        return found === undefined ? NaN : found
    }

    implicitHeight: Theme.knobSize + Theme.textLabel + (detailed ? Theme.textCaption + 3 : 0) + 20
    Accessible.role: Accessible.StaticText
    Accessible.name: readings.map(r => r.name + " " + Math.round(value(r.key) * 100) + "%"
        + (r.details || []).filter(d => !isNaN(value(d.key))).map(d => ", " + Math.round(value(d.key)) + d.suffix).join(""))
        .join("; ")

    Row {
        anchors.fill: parent

        Repeater {
            model: tile.readings

            Item {
                id: column
                required property var modelData
                readonly property real fraction: tile.value(modelData.key)
                width: tile.width / Math.max(1, tile.readings.length)
                height: tile.height

                Column {
                    anchors.centerIn: parent
                    spacing: 3

                    Knob {
                        anchors.horizontalCenter: parent.horizontalCenter
                        motion: tile.motion
                        icon: column.modelData.icon
                        level: isNaN(column.fraction) ? 0 : Math.max(0, Math.min(1, column.fraction))
                        interactive: false
                    }

                    TickerNumber {
                        anchors.horizontalCenter: parent.horizontalCenter
                        value: Math.round(column.fraction * 100)
                        suffix: "%"
                        motion: tile.motion
                        color: Theme.textSecondary
                        fontPixelSize: Theme.textLabel
                        fontWeight: Font.Normal
                    }

                    // Held open on a column without details too (a positioner skips an empty item), so every
                    // column's ring sits on the same line.
                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        visible: tile.detailed
                        width: Math.max(1, implicitWidth)
                        height: Theme.textCaption

                        Repeater {
                            model: column.modelData.details || []

                            Row {
                                required property var modelData
                                required property int index

                                Text {
                                    visible: index > 0
                                    text: " · "
                                    color: Theme.textSecondary
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.textCaption
                                }

                                TickerNumber {
                                    value: tile.value(modelData.key)
                                    suffix: modelData.suffix
                                    motion: tile.motion
                                    color: Theme.textSecondary
                                    fontPixelSize: Theme.textCaption
                                    fontWeight: Font.Normal
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
