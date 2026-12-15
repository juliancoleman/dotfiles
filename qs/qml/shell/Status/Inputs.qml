pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire

// The audio inputs that cannot be heard, by what PipeWire and logind say, without recording anything:
// - an input whose port reports nothing plugged in (a headset jack with no headset);
// - with the lid shut (`Lid`), a built-in microphone: one on an internal card whose port has no jack, which
//   Apple's hardware disconnects while the lid is closed;
// - a filter chain's output (a DSP'd microphone, the halves sharing `node.link-group`) whose capture side
//   reads nothing but inputs that cannot be heard, or waits for a source that isn't there.
// The control center leaves these out of the input list, and greys the microphone and shows no level while
// the default input is one of them. The graph comes from one `pw-dump` (some 30 ms), asked again whenever
// PipeWire's nodes or links change, or the lid does; until the first answer every input counts as heard.
Singleton {
    id: root

    // node.name → true for each input that cannot be heard.
    property var dead: ({})
    // A change arrived while pw-dump ran: what it prints may be stale.
    property bool stale: false

    function heard(node) {
        return !!node && !dead[node.name]
    }

    function refresh() {
        if (dump.running)
            stale = true
        else
            dump.running = true
    }

    function judge(text) {
        let objects = []
        try {
            objects = JSON.parse(text)
        } catch (problem) {
            console.warn("qs inputs: unreadable pw-dump", problem)
            return
        }
        const devices = {}
        const nodes = {}
        const byName = {}
        const feeders = {}
        for (const object of objects) {
            const info = object.info || {}
            if (object.type === "PipeWire:Interface:Device") {
                devices[object.id] = object
            } else if (object.type === "PipeWire:Interface:Node") {
                nodes[object.id] = object
                const name = (info.props || {})["node.name"]
                if (name)
                    byName[name] = object
            } else if (object.type === "PipeWire:Interface:Link") {
                const into = info["input-node-id"]
                if (!feeders[into])
                    feeders[into] = []
                feeders[into].push(info["output-node-id"])
            }
        }
        // The input ports a card's node is on: the active Route whose `device` is the node's profile device,
        // else every port that could carry it (EnumRoute). A jack with nothing in it is not made active, so
        // only the second finds it.
        function ports(props) {
            const device = devices[props["device.id"]]
            const index = Number(props["card.profile.device"])
            if (!device || !isFinite(index))
                return []
            const params = (device.info || {}).params || {}
            const active = (params.Route || []).filter(entry => entry.direction === "Input" && entry.device === index)
            return active.length > 0 ? active
                : (params.EnumRoute || []).filter(entry => entry.direction === "Input" && (entry.devices || []).indexOf(index) >= 0)
        }

        function internal(props) {
            const device = devices[props["device.id"]]
            const own = props["device.form-factor"]
            return own === "internal" || !!device && (device.info.props || {})["device.form-factor"] === "internal"
        }

        const verdicts = {}
        function isDead(node, depth) {
            if (verdicts[node.id] !== undefined)
                return verdicts[node.id]
            // A chain that loops back on itself is not followed further.
            if (depth > 8)
                return false
            verdicts[node.id] = false
            const props = node.info.props || {}
            let verdict = false
            const on = ports(props)
            if (on.length > 0 && on.every(port => port.available === "no")) {
                verdict = true
            } else if (on.length > 0 && on.every(port => port.available === "unknown") && Lid.closed && internal(props)) {
                verdict = true
            } else if (props["node.link-group"]) {
                const group = props["node.link-group"]
                const capture = Object.keys(nodes).map(id => nodes[id]).find(other =>
                    other.id !== node.id && (other.info.props || {})["node.link-group"] === group
                    && (other.info.props || {})["media.class"] === "Stream/Input/Audio")
                if (capture) {
                    const into = (feeders[capture.id] || []).filter(id => nodes[id])
                    const target = (capture.info.props || {})["target.object"]
                    if (into.length > 0)
                        verdict = into.every(id => isDead(nodes[id], depth + 1))
                    else if (target)
                        verdict = !byName[target] || isDead(byName[target], depth + 1)
                }
            }
            verdicts[node.id] = verdict
            return verdict
        }

        const next = {}
        for (const id in nodes) {
            const props = nodes[id].info.props || {}
            if (props["media.class"] === "Audio/Source" && isDead(nodes[id], 0))
                next[props["node.name"]] = true
        }
        if (JSON.stringify(next) !== JSON.stringify(dead))
            dead = next
    }

    Component.onCompleted: refresh()

    Connections {
        target: Lid
        function onClosedChanged() {
            gather.restart()
        }
    }

    Connections {
        target: Pipewire.nodes
        function onValuesChanged() {
            gather.restart()
        }
    }

    Connections {
        target: Pipewire.links
        function onValuesChanged() {
            gather.restart()
        }
    }

    // A device arriving is a burst of nodes, links and port changes: what comes within this time is one look.
    Timer {
        id: gather
        interval: 300
        onTriggered: root.refresh()
    }

    Process {
        id: dump
        command: ["pw-dump"]
        stdout: StdioCollector {
            onStreamFinished: root.judge(text)
        }
        onExited: {
            if (root.stale) {
                root.stale = false
                running = true
            }
        }
    }
}
