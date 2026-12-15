pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire

// The audio devices nothing can be heard through, inputs and outputs, by what PipeWire and logind say,
// without recording anything:
// - a device whose port reports nothing plugged in (a headphone or headset jack with nothing in it);
// - with the lid shut (`Lid`), a built-in microphone: an input on an internal card whose port has no jack,
//   which Apple's hardware disconnects while the lid is closed, or a filter chain on a SoC card's input;
// - a filter chain (a DSP'd microphone or speakers, the halves sharing `node.link-group`) whose other half
//   is linked to nothing, or only to devices nothing can be heard through. A link to a node this client
//   can't see (asahi-audio hides the raw speakers and microphones) counts as heard.
// The control center leaves these out of its device lists, and while the default output or input is one of
// them its fader is greyed, can't be moved, and shows no level. The graph comes from one `pw-dump` (some
// 30 ms), asked again whenever PipeWire's nodes or links change, or the lid does; until the first answer
// every device counts as heard.
Singleton {
    id: root

    // node.name → true for each device nothing can be heard through.
    property var dead: ({})
    // A change arrived while pw-dump ran: what it prints may be stale.
    property bool stale: false

    function heard(node) {
        return !!node && !dead[node.name]
    }

    // Some device of this kind is there but can't be heard: what a list left empty by `heard` should say.
    function anyDead(sink) {
        return Object.keys(dead).some(name => dead[name] === (sink ? "sink" : "source"))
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
            console.warn("qs audible: unreadable pw-dump", problem)
            return
        }
        const devices = {}
        const nodes = {}
        // node id → the node ids linked into it, and out of it.
        const into = {}
        const outOf = {}
        for (const object of objects) {
            const info = object.info || {}
            if (object.type === "PipeWire:Interface:Device") {
                devices[object.id] = object
            } else if (object.type === "PipeWire:Interface:Node") {
                nodes[object.id] = object
            } else if (object.type === "PipeWire:Interface:Link") {
                const from = info["output-node-id"]
                const to = info["input-node-id"]
                if (!into[to])
                    into[to] = []
                into[to].push(from)
                if (!outOf[from])
                    outOf[from] = []
                outOf[from].push(to)
            }
        }
        const propsOf = node => (node.info || {}).props || {}

        // The ports a card's node is on, in its direction: the active Route whose `device` is the node's
        // profile device, else every port that could carry it (EnumRoute). A jack with nothing in it is not
        // made active, so only the second finds it.
        function ports(props, direction) {
            const device = devices[props["device.id"]]
            const index = Number(props["card.profile.device"])
            if (!device || !isFinite(index))
                return []
            const params = (device.info || {}).params || {}
            const active = (params.Route || []).filter(entry => entry.direction === direction && entry.device === index)
            return active.length > 0 ? active
                : (params.EnumRoute || []).filter(entry => entry.direction === direction && (entry.devices || []).indexOf(index) >= 0)
        }

        function internal(props) {
            const device = devices[props["device.id"]]
            return props["device.form-factor"] === "internal"
                || !!device && propsOf(device)["device.form-factor"] === "internal"
        }

        const verdicts = {}
        function isDead(node, depth) {
            if (verdicts[node.id] !== undefined)
                return verdicts[node.id]
            // A chain that loops back on itself is not followed further.
            if (depth > 8)
                return false
            verdicts[node.id] = false
            const props = propsOf(node)
            const sink = props["media.class"] === "Audio/Sink"
            let verdict = false
            const on = ports(props, sink ? "Output" : "Input")
            if (on.length > 0 && on.every(port => port.available === "no")) {
                verdict = true
            } else if (!sink && on.length > 0 && on.every(port => port.available === "unknown") && Lid.closed
                       && internal(props)) {
                verdict = true
            } else if (props["node.link-group"]) {
                // The chain's other half: the stream a source captures through, or the one a sink plays out of.
                const group = props["node.link-group"]
                const half = Object.keys(nodes).map(id => nodes[id]).find(other =>
                    other.id !== node.id && propsOf(other)["node.link-group"] === group
                    && propsOf(other)["media.class"] === (sink ? "Stream/Output/Audio" : "Stream/Input/Audio"))
                if (half) {
                    const linked = (sink ? outOf : into)[half.id] || []
                    const seen = linked.filter(id => nodes[id])
                    const target = propsOf(half)["target.object"] || ""
                    // asahi-audio hides the raw speakers and microphones from clients, so a chain on them reaches a
                    // node this dump doesn't hold; the stream's target still names it, and a SoC card's input
                    // (`alsa_input.platform-…`) is the built-in microphone.
                    if (!sink && Lid.closed && target.startsWith("alsa_input.platform-"))
                        verdict = true
                    else if (linked.length === 0)
                        verdict = true
                    else if (seen.length < linked.length)
                        verdict = false
                    else
                        verdict = seen.every(id => isDead(nodes[id], depth + 1))
                }
            }
            verdicts[node.id] = verdict
            return verdict
        }

        const next = {}
        for (const id in nodes) {
            const props = propsOf(nodes[id])
            const kind = props["media.class"] === "Audio/Sink" ? "sink" : props["media.class"] === "Audio/Source" ? "source" : ""
            if (kind !== "" && isDead(nodes[id], 0))
                next[props["node.name"]] = kind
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
