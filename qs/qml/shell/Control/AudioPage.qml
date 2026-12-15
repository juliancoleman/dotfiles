import QtQuick
import Quickshell.Services.Pipewire
import "../Common"
import "../Status"

Item {
    id: page

    // false lists outputs (sinks); true lists inputs (sources).
    property bool input: false
    property var source: null
    property string motion: "easeOut"
    readonly property real maxListHeight: 240

    implicitHeight: content.implicitHeight

    readonly property var current: input ? Pipewire.defaultAudioSource : Pipewire.defaultAudioSink
    // Devices nothing can be heard through (Status/Audible) are not offered.
    readonly property var devices: {
        const list = Pipewire.nodes ? Pipewire.nodes.values : []
        return list.filter(n => n && n.audio && !n.isStream && n.isSink === !page.input && Audible.heard(n))
            .sort((a, b) => page.label(a).localeCompare(page.label(b)))
    }
    // The fader's device can be heard; one that can't is drawn in graphite with no level.
    readonly property bool heard: Audible.heard(current)

    function label(node) {
        return node.description || node.nickname || node.name
    }

    function choose(node) {
        if (input)
            Pipewire.preferredDefaultAudioSource = node
        else
            Pipewire.preferredDefaultAudioSink = node
    }

    Column {
        id: content
        width: parent.width
        spacing: Theme.tileGap

        // The fader, then the devices, ruled apart.
        SliderTile {
            width: parent.width
            motion: page.motion
            visible: !!page.source && page.source.available
            title: page.input ? I18n.tr("Microphone") : I18n.tr("Volume")
            icon: !page.source ? "" : page.input
                ? (!page.heard || page.source.muted || page.source.level <= 0.005 ? "microphone-muted" : "microphone")
                : (!page.heard || page.source.muted || page.source.level <= 0.005 ? "volume-muted" : "volume")
            value: page.source ? page.source.level : 0
            muted: !!page.source && page.source.muted
            adjustable: page.heard
            toggleable: page.heard
            meter: !page.heard ? NaN : page.input ? Meter.input : Meter.output
            meterActive: page.input && page.heard && Meter.inputInUse
            onMoved: next => {
                const audio = page.source.sink.audio
                audio.muted = false
                audio.volume = next
            }
            onToggled: page.source.sink.audio.muted = !page.source.muted
        }

        Rule {
            width: parent.width
            visible: !!page.source && page.source.available
        }

        ListGroup {
            width: parent.width
            maxHeight: page.maxListHeight
            visible: page.devices.length > 0

            Repeater {
                model: page.devices

                ListRow {
                    required property var modelData
                    width: parent.width
                    motion: page.motion
                    icon: page.input ? "microphone" : "volume"
                    title: page.label(modelData)
                    current: modelData === page.current
                    trailing: current ? "check" : ""
                    onActivated: page.choose(modelData)
                }
            }
        }

        Note {
            width: parent.width
            visible: page.devices.length === 0
            // Devices there, none of them heard: say so rather than that there are none.
            text: page.input
                ? (Audible.anyDead(false) ? I18n.tr("No input can be heard") : I18n.tr("No input devices"))
                : (Audible.anyDead(true) ? I18n.tr("No output can be heard") : I18n.tr("No output devices"))
        }
    }
}
