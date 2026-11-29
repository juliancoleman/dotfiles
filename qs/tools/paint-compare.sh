#!/usr/bin/env bash
# Compares two builds of the shell by what they would paint: every text, glyph, picture and filled or
# outlined box, with its place on screen, size, opacity and corner radii. Structure may differ; what is
# drawn where may not. Covers every panel on every edge, as a pill and lent to the notch, closed, hovered,
# fusing, part-way open, open, and on sub-pages.
# Usage: paint-compare.sh <old qs store path> <new qs store path>
# (a store path is what `nix build --no-link --print-out-paths .#qs` prints). Needs a running shell, whose
# quickshell it borrows; runs off screen and touches neither that shell nor the real config.
set -u
BASE=$1; NEW=$2
D=$(mktemp -d "${TMPDIR:-/var/tmp}/qs-paint.XXXXXX")
mkdir -p "$D/t" "$D/cfg"
cp ~/.config/qs/config.json "$D/cfg/"; cp ~/.config/qs/hypridle.conf "$D/cfg/" 2>/dev/null
QS=$(dirname "$(readlink -f /proc/$(pgrep -o quickshell)/exe)")/quickshell
cat > "$D/t/shell.qml" <<EOF
import QtQuick
import Quickshell

ShellRoot {
    id: test
    readonly property string oldDir: "file://$BASE/share/qs/shell/"
    readonly property string newDir: "file://$NEW/share/qs/shell/"
    function say(line) { console.log("TEST " + line) }
    Timer { interval: 230000; running: true; onTriggered: { test.say("TIMEOUT"); Qt.quit() } }
    Component { id: waiter; Timer { property var then; running: true; onTriggered: { const f = then; destroy(); f() } } }
    function later(ms, then) { waiter.createObject(test, { interval: ms, then: then }) }
    Component { id: slotMaker; Item { width: 34; height: 34 } }
    Component { id: bodyMaker; Item { width: 298; height: 700 } }
    Item { id: stage; width: 4000; height: 2000 }

    function kind(item) { return String(item).replace(/_QMLTYPE_\d+/g, "").replace(/_QML_\d+/g, "").replace(/\(0x[0-9a-f]+\)/g, "") }
    function r(v) { return Math.round(v * 10) / 10 }
    function paint(item, ox, oy, op, out) {
        if (!item.visible) return out
        const o = op * item.opacity
        if (o < 0.01) return out
        const k = kind(item)
        // Rolling digits move with live readings, at slightly different moments in the two builds.
        if (k.indexOf("Ticker") >= 0) { out.push(["digits", r(ox + item.x), r(oy + item.y), Math.round(o * 100)].join(" ")); return out }
        const x = ox + item.x, y = oy + item.y
        const at = [r(x), r(y), r(item.width), r(item.height), Math.round(o * 100)].join(" ")
        if (k.indexOf("StatusGlyph") >= 0 || k.indexOf("CloseMark") >= 0 || k.indexOf("StatusIndicator") >= 0 || k.indexOf("Knob") >= 0) {
            out.push(["mark", k, at, item.icon || ""].join(" "))
            return out
        }
        if (typeof item.text === "string" && "font" in item) {
            if (item.text !== "") out.push(["text", at, item.text.length, item.font.pixelSize, item.font.weight].join(" "))
        } else if ("radius" in item && "border" in item && "color" in item) {
            // A border nobody set reads as 1 px of black but is never drawn.
            const outlined = item.border.width > 0 && item.border.color.a > 0.01 && !(item.border.width === 1 && String(item.border.color) === "#000000")
            if (item.color.a > 0.01 || outlined)
                out.push(["box", at, "radii", r(item.topLeftRadius), r(item.topRightRadius), r(item.bottomLeftRadius), r(item.bottomRightRadius),
                    "line", item.border.width, "scale", r(item.scale * 100), "clip", item.clip ? 1 : 0, String(item.color)].join(" "))
        } else if ("source" in item && "sourceSize" in item && String(item.source) !== "") {
            out.push(["picture", at].join(" "))
        }
        const kids = item.children
        for (let i = 0; i < kids.length; ++i) paint(kids[i], x, y, o, out)
        return out
    }
    function compare(a, b) {
        const count = {}
        for (const line of a) count[line] = (count[line] || 0) + 1
        const onlyNew = []
        for (const line of b) { if (count[line]) count[line]--; else onlyNew.push(line) }
        const onlyOld = []
        for (const line in count) for (let i = 0; i < count[line]; ++i) onlyOld.push(line)
        if (!onlyOld.length && !onlyNew.length) return ""
        return onlyOld.length + " only before, " + onlyNew.length + " only after. before: " + onlyOld.slice(0, 3).join(" | ") + "  after: " + onlyNew.slice(0, 3).join(" | ")
    }

    function make(dir, file, edge, lent, extra) {
        const c = Qt.createComponent(dir + file)
        if (c.status !== Component.Ready) { say("cannot load " + file + ": " + c.errorString()); return null }
        const o = c.createObject(stage, Object.assign({ edge: edge, diameter: 34, motion: "none" }, extra || {}))
        if (!o) { say("cannot create " + file); return null }
        const made = { item: o, slots: [] }
        if (lent) {
            const a = slotMaker.createObject(stage), b = bodyMaker.createObject(stage)
            for (const name of ["anchorSlot", "statusSlot", "badgeSlot", "slot"]) if (name in o) { o[name] = a; break }
            o.bodySlot = b
            o.docked = true
            made.slots = [a, b]
        }
        return made
    }
    function shot(made) {
        let out = paint(made.item, -made.item.x, -made.item.y, 1, [])
        for (const s of made.slots) out = out.concat(paint(s, -s.x, -s.y, 1, []))
        return out
    }

    property var cases: []
    property int same: 0
    property int differ: 0
    property int painted: 0
    function each(f) { for (const c of cases) for (const m of [c.a, c.b]) if (m) f(m.item, c) }
    function report(label) {
        for (const c of cases) {
            if (!c.a || !c.b) { say(c.name + " " + label + ": NOT LOADED"); differ++; continue }
            const a = shot(c.a), b = shot(c.b)
            painted += b.length
            // For comparing two separate runs: what one build paints, line by line.
            if ("${DUMPFILE:-}" !== "") for (const line of b) console.log("DUMP " + c.name + ", " + label + " :: " + line)
            const d = compare(a, b)
            if (d) { differ++; say("DIFF " + c.name + ", " + label + ": " + d) } else same++
        }
    }
    property var steps: []
    function run() {
        if (!steps.length) { say("states identical: " + same + ", different: " + differ + " (" + painted + " painted things compared)"); Qt.quit(); return }
        const step = steps.shift()
        step.set()
        later(step.wait || 1300, function () { report(step.name); run() })
    }
    Component.onCompleted: {
        const panels = [["control center", "Control/ControlCenter.qml"], ["notifications", "Notifications/NotificationCenter.qml"], ["weather", "Weather/WeatherCircle.qml"]]
        for (const [name, file] of panels)
            for (const edge of ["right", "top", "left", "bottom"])
                for (const lent of [false, true]) {
                    if (lent && (edge === "left" || edge === "bottom")) continue
                    cases.push({ name: name + ", " + (lent ? "notch " : "pill ") + edge, a: make(oldDir, file, edge, lent), b: make(newDir, file, edge, lent) })
                }
        for (const [name, file] of [["launcher", "Launcher/LauncherPanel.qml"], ["password prompt", "Secure/SecurePrompt.qml"]])
            for (const edge of ["top", "right"])
                cases.push({ name: name + " " + edge, show: true, a: make(oldDir, file, edge, false, { from: Qt.rect(0, 0, 80, 34) }), b: make(newDir, file, edge, false, { from: Qt.rect(0, 0, 80, 34) }) })
        steps = [
            { name: "closed", set: () => {}, wait: 3500 },
            { name: "closed, half arrived", set: () => each(o => { if ("presence" in o) o.presence = 0.5 }) },
            { name: "closed, there", set: () => each(o => { if ("presence" in o) o.presence = 1 }) },
            { name: "closed, pointer over it", set: () => each(o => { if ("hoverProgress" in o) o.hoverProgress = 1 }) },
            { name: "closed, fusing into the notch", set: () => each(o => { if ("hoverProgress" in o) o.hoverProgress = 0; if ("attach" in o) o.attach = 0.6; if ("endPad" in o) o.endPad = 5 }) },
            { name: "40% open", set: () => each(o => { if ("attach" in o) o.attach = 0; if ("endPad" in o) o.endPad = 0; o.openProgress = 0.4 }) },
            { name: "open", set: () => each((o, c) => { if (c.show) { o.shown = true; if ("view" in o) o.view = "list" } else if (typeof o.open === "function") { o.open(); if (!o.opened) o.opened = true; o.openProgress = 1 } }), wait: 2500 },
            { name: "on the power page", set: () => each(o => { if ("page" in o) o.page = "power" }), wait: 1800 },
            { name: "on settings", set: () => each(o => { if ("page" in o) o.page = "settings" }), wait: 1800 },
            { name: "on the motion settings", set: () => each(o => { if ("page" in o) o.page = "settings/motion" }), wait: 1800 }
        ]
        run()
    }
}
EOF
QS_SECURE_SOCKET="$D/secure.sock" QS_CONFIG_FILE="$D/cfg/config.json" QS_IDLE_FILE="$D/cfg/hypridle.conf" XDG_CACHE_HOME="$D/cache" QT_QPA_PLATFORM=offscreen timeout 240 "$QS" -p "$D/t" > "$D/t.log" 2>&1
echo "exit=$?"
if [ -n "${DUMPFILE:-}" ]; then sed -E 's/\x1b\[[0-9;]*m//g' "$D/t.log" | grep -o 'DUMP .*' | sort > "$DUMPFILE"; fi
sed -E 's/\x1b\[[0-9;]*m//g; s|/nix/store/[a-z0-9]{32}-||g' "$D/t.log" | grep -E 'TEST|ERROR|TypeError|ReferenceError|caused by|is not a type|Cannot assign|Unable|non-existent|equired' | sed -E 's/^.*(TEST )/\1/' | cut -c1-520
rm -rf "$D"
