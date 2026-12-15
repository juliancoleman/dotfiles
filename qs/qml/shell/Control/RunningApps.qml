pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import "../Secure"

// What the user has running: apps (the processes in the session's scopes, grouped into whole apps) and
// the services someone started by hand. An app is more than a process tree: a front end may exit and
// leave helpers that were re-parented, or moved into a scope of their own, and those block the next
// launch. Processes are tied together by what survives that: the scope they were started in, their
// session id, and parentage. Quitting signals every process of the app. Read from /proc and niri while
// `watchers > 0`; only the CPU sampler runs all the time, since a median over the last hour needs the
// hour.
Singleton {
    id: root

    property int watchers: 0
    readonly property bool active: watchers > 0
    // [{ key, name, icon, pids, units, windows, windowIds }], apps with a window first.
    property var apps: []
    // [{ unit, name, about }]: running services that are not part of the desktop itself.
    property var services: []
    property string signature: ""
    // { <app key>: { memory, cpu, minutes } }, kept apart from `apps` so a reading that moves does not
    // rebuild the rows. `memory` is bytes (NaN until weighed), `cpu` the median share of the whole machine
    // over the last hour (NaN until one interval has passed since the app started), `minutes` since its
    // first process started.
    property var usage: ({})

    // The kernel reports process times in USER_HZ, which is 100 on every architecture Linux runs on.
    readonly property int hz: 100
    // CPU interval length and how far back the median looks, in seconds.
    readonly property int sampleEvery: 30
    readonly property int history: 3600
    // How often memory is weighed while a page shows it, in seconds: PSS walks every page table of the app,
    // about a second of kernel time for a browser and a few Electron apps together.
    readonly property int weighEvery: 15
    // Pages showing the readings. The grid polls too, for its count, but weighs nothing.
    property int readers: 0

    // From the last reading: seconds since boot, and each scoped process's start in ticks since boot.
    property real now: 0
    property var starts: ({})
    // Bytes of PSS per pid, from the last weighing.
    property var pss: ({})
    property real weighedAt: -Infinity
    property int cores: 1
    // pid -> { ticks, start } from the last CPU sample, and when it was taken (seconds since boot).
    property var lastTicks: ({})
    property real lastSampleAt: -1
    // [{ from, to, used: { pid: ticks } }], oldest first: each interval of the last hour with the CPU time
    // every process that lived through it used, the idle ones left out.
    property var spans: []

    // Every process of this user under the user manager, with its parent, session, start and cgroup; the
    // shell's own pid; the time since boot; niri's windows; the running services with where each unit
    // file lives.
    readonly property string collector: "printf '@@shell %s\\n' \"$PPID\"\n"
        + "read -r up _ < /proc/uptime; printf '@@uptime %s\\n' \"$up\"\n"
        + "for d in /proc/[0-9]*; do\n"
        + "  [ -O \"$d\" ] || continue\n"
        + "  IFS= read -r cg < \"$d/cgroup\" 2>/dev/null || continue\n"
        + "  case \"$cg\" in */user@*.service/*) ;; *) continue ;; esac\n"
        + "  IFS= read -r st < \"$d/stat\" 2>/dev/null || continue\n"
        + "  IFS= read -r comm < \"$d/comm\" 2>/dev/null || continue\n"
        + "  set -- ${st##*) }\n"
        + "  printf '%s\\t%s\\t%s\\t%s\\t%s\\t%s\\n' \"${d#/proc/}\" \"$2\" \"$4\" \"${20}\" \"${cg#*user@*.service/}\" \"$comm\"\n"
        + "done\n"
        + "printf '@@windows\\n'; niri msg --json windows 2>/dev/null; printf '\\n@@services\\n'\n"
        + "systemctl --user show -p Id -p FragmentPath -p Description $(systemctl --user list-units --type=service"
        + " --state=running --plain --no-legend --no-pager 2>/dev/null | while read -r unit rest; do"
        + " printf '%s ' \"$unit\"; done) 2>/dev/null\n"
        // Unit files the home configuration installed are links into the store; ones written by hand are files.
        + "for f in \"$HOME\"/.config/systemd/user/*.service; do [ -L \"$f\" ] && printf 'Linked=%s\\n' \"$f\"; done\n"

    // "app-niri-qs\x2dshell-1790.scope" -> "app-niri-qs-shell-1790.scope"
    function plainName(unit) {
        return unit.replace(/\\x([0-9a-fA-F]{2})/g, (all, hex) => String.fromCharCode(parseInt(hex, 16)))
    }

    // The unit name the launcher gives an app's scope: "app-qs-<escaped desktop id>-<random>.scope".
    function scopeName(id) {
        const escaped = Array.from(id).map(ch => /[A-Za-z0-9:_.]/.test(ch) ? ch
            : "\\x" + ch.charCodeAt(0).toString(16).padStart(2, "0")).join("")
        return "app-qs-" + escaped + "-" + Math.floor(Math.random() * 0xffffffff).toString(16) + ".scope"
    }

    // What a scope's name says the app is: a desktop id from the launcher or from the app itself, or the
    // command niri spawned (`named`: fit to show when no desktop entry is found). Terminal surfaces and
    // anything unrecognized say nothing.
    function hint(unit) {
        const mine = unit.match(/^app-qs-(.+)-[0-9a-f]+\.scope$/)
        if (mine)
            return { id: plainName(mine[1]), exact: true, named: true }
        const plain = plainName(unit)
        const spawned = plain.match(/^app-niri-(.+)-\d+\.scope$/)
        if (spawned)
            return { id: spawned[1], exact: false, named: true }
        const own = plain.match(/^app-(.+)-\d+\.scope$/)
        return own ? { id: own[1], exact: false, named: false } : null
    }

    // ".ghostty-wrappe" -> "ghostty": a NixOS wrapper runs ".name-wrapped", and comm cuts that at 15.
    function cleanComm(comm) {
        return comm.startsWith(".") ? comm.slice(1).replace(/-w(r(a(p(p(e(d)?)?)?)?)?)?$/, "") : comm
    }

    function parse(text) {
        const procs = []
        let shellPid = 0
        let uptime = 0
        let windows = []
        const about = {}
        const linked = []
        let unit = {}
        let part = "procs"
        let windowJson = ""
        for (const line of text.split("\n")) {
            if (line.startsWith("@@shell ")) {
                shellPid = Number(line.slice(8))
            } else if (line.startsWith("@@uptime ")) {
                uptime = Number(line.slice(9))
            } else if (line === "@@windows") {
                part = "windows"
            } else if (line === "@@services") {
                part = "services"
            } else if (part === "windows") {
                windowJson += line
            } else if (part === "services") {
                // Blocks of Key=Value, one per unit, with a blank line between them.
                const at = line.indexOf("=")
                if (line.startsWith("Linked=")) {
                    linked.push(line.slice(7))
                } else if (at > 0) {
                    unit[line.slice(0, at)] = line.slice(at + 1)
                    if (unit.Id !== undefined && unit.FragmentPath !== undefined && unit.Description !== undefined) {
                        about[unit.Id] = { path: unit.FragmentPath, text: unit.Description }
                        unit = {}
                    }
                } else {
                    unit = {}
                }
            } else if (line !== "") {
                const [pid, ppid, sid, start, cgroup, comm] = line.split("\t")
                const parts = cgroup.split("/")
                procs.push({ pid: Number(pid), ppid: Number(ppid), sid: Number(sid), start: Number(start),
                             slice: parts[0], unit: parts[parts.length - 1], comm: comm })
            }
        }
        try {
            windows = JSON.parse(windowJson) || []
        } catch (problem) {
            windows = []
        }
        return { procs: procs, shellPid: shellPid, uptime: uptime, windows: windows, about: about, linked: linked }
    }

    // Groups the scoped processes into apps. `seen` is parse()'s result. Only scopes inside a slice count:
    // the user manager's own init.scope is the parent every orphan is handed to, not an app.
    function group(seen) {
        const scoped = seen.procs.filter(p => p.unit.endsWith(".scope") && p.slice.endsWith(".slice"))
        const byPid = {}
        for (const p of scoped)
            byPid[p.pid] = p
        const shell = byPid[seen.shellPid]
        // niri does not start a session per spawn, so the shell shares its session with everything niri
        // started; and everything the launcher started before it used scopes shares the shell's scope.
        const sharedSid = shell ? shell.sid : -1
        const sharedUnit = shell ? shell.unit : ""

        const parent = {}
        const find = pid => {
            while (parent[pid] !== pid) {
                parent[pid] = parent[parent[pid]]
                pid = parent[pid]
            }
            return pid
        }
        const join = (a, b) => {
            const ra = find(a)
            const rb = find(b)
            if (ra !== rb)
                parent[Math.max(ra, rb)] = Math.min(ra, rb)
        }
        for (const p of scoped)
            parent[p.pid] = p.pid
        const firstOf = {}
        const tie = (key, pid) => {
            if (firstOf[key] === undefined)
                firstOf[key] = pid
            else
                join(firstOf[key], pid)
        }
        for (const p of scoped) {
            if (p.unit !== sharedUnit && !/^app-niri-qs\\x2dshell-\d+\.scope$/.test(p.unit))
                tie("unit " + p.unit, p.pid)
            if (p.sid !== sharedSid)
                tie("sid " + p.sid, p.pid)
            if (byPid[p.ppid])
                join(p.pid, p.ppid)
        }

        const groups = {}
        for (const p of scoped) {
            const key = find(p.pid)
            if (!groups[key])
                groups[key] = []
            groups[key].push(p)
        }
        const membersOf = {}
        for (const p of scoped)
            (membersOf[p.unit] = membersOf[p.unit] || []).push(p.pid)

        const out = []
        for (const key in groups) {
            const members = groups[key]
            const pids = members.map(p => p.pid)
            // The shell and its helpers are not something to quit from the shell.
            if (shell && pids.includes(shell.pid))
                continue
            const inGroup = {}
            for (const pid of pids)
                inGroup[pid] = true
            const units = [...new Set(members.map(p => p.unit))]
            const mine = seen.windows.filter(w => inGroup[w.pid])
            out.push({ key: Number(key), pids: pids, members: members, units: units, windows: mine,
                       // Units that hold nothing but this app can be signaled whole, which also reaches
                       // processes started after this reading.
                       whole: units.filter(u => membersOf[u].every(pid => inGroup[pid])) })
        }
        return out
    }

    // Names each group and gives X11 windows, which niri reports under Xwayland's pid, to their app.
    function describe(groups, windows) {
        const claimed = {}
        for (const app of groups)
            for (const w of app.windows)
                claimed[w.id] = true
        const loose = windows.filter(w => !claimed[w.id])
        return groups.map(app => {
            // Only scopes that are this app's alone say what it is; a shared one names somebody else.
            const hints = app.whole.map(root.hint).filter(h => h !== null)
            let entry = null
            const exact = hints.find(h => h.exact)
            if (exact)
                entry = DesktopEntries.byId(exact.id)
            for (const w of app.windows)
                entry = entry || SecureRequest.entryFor(w.app_id || "")
            for (const h of hints)
                entry = entry || SecureRequest.entryFor(h.id)
            const main = app.members.reduce((a, b) => a.pid < b.pid ? a : b)
            entry = entry || SecureRequest.entryFor(root.cleanComm(main.comm))
            const ids = hints.map(h => h.id.toLowerCase())
            if (entry) {
                ids.push(entry.id.toLowerCase())
                if (entry.startupClass)
                    ids.push(entry.startupClass.toLowerCase())
            }
            const found = app.windows.concat(loose.filter(w => ids.includes((w.app_id || "").toLowerCase())))
            return {
                key: app.key,
                name: entry ? entry.name : (hints.find(h => h.named) || { id: root.cleanComm(main.comm) }).id,
                icon: entry && entry.icon ? (entry.icon.startsWith("/") ? "file://" + entry.icon
                    : Quickshell.iconPath(entry.icon, true)) : "",
                pids: app.pids,
                units: app.whole,
                windows: found.length,
                windowIds: found.map(w => w.id)
            }
        }).sort((a, b) => (b.windows > 0) - (a.windows > 0) || a.name.localeCompare(b.name))
    }

    // The desktop's own services (the compositor, audio, portals, the wallpaper, the idle daemon) come
    // from the system's or the home's configuration and return at the next login; stopping one only breaks
    // the session. What is left is what was started by hand: a transient unit, or one the user wrote.
    function configured(path, linked) {
        return path.startsWith("/etc/") || path.startsWith("/nix/store/") || path.startsWith("/run/current-system/")
            || linked.includes(path)
    }

    function serviceList(seen) {
        return Object.keys(seen.about).filter(unit => !configured(seen.about[unit].path, seen.linked)).map(unit => ({
            unit: unit,
            name: root.plainName(unit.replace(/\.service$/, "")),
            about: seen.about[unit].text
        })).sort((a, b) => a.name.localeCompare(b.name))
    }

    function take(text) {
        const seen = parse(text)
        now = seen.uptime
        const nextStarts = {}
        for (const p of seen.procs)
            nextStarts[p.pid] = p.start
        starts = nextStarts
        const nextApps = describe(group(seen), seen.windows)
        const nextServices = serviceList(seen)
        // Rows are rebuilt when the lists change, so they only change when what they show does.
        const next = JSON.stringify([nextApps, nextServices])
        if (next !== signature) {
            signature = next
            apps = nextApps
            services = nextServices
        }
        if (now - weighedAt >= weighEvery)
            weigh()
        measure()
    }

    // Memory is PSS (smaps_rollup): a page shared by a browser's processes is split among them rather than
    // counted in each, as RSS would (Brave's RSS reads over twice its PSS). It costs a page-table walk per
    // process, so it is read every `weighEvery` seconds while shown, in its own pass beside the poll.
    readonly property string weighing: "for p; do\n"
        + "  while read -r key kb _; do\n"
        + "    [ \"$key\" = Pss: ] && { printf '%s %s\\n' \"$p\" \"$kb\"; break; }\n"
        + "  done 2>/dev/null < \"/proc/$p/smaps_rollup\"\n"
        + "done\n"

    function weigh() {
        if (weigher.running || readers === 0)
            return
        const pids = [].concat(...apps.map(app => app.pids))
        if (pids.length === 0)
            return
        weighedAt = now
        weigher.command = ["sh", "-c", root.weighing, "sh"].concat(pids.map(String))
        weigher.running = true
    }

    function takeWeights(text) {
        const next = {}
        for (const line of text.split("\n")) {
            const [pid, kb] = line.split(" ")
            if (kb !== undefined)
                next[pid] = Number(kb) * 1024
        }
        pss = next
        measure()
    }

    // CPU time (utime + stime) and start of every process of this user, with the time since boot and the
    // CPUs online. Builtins only: about 20 ms of CPU a pass, the shell's start included.
    readonly property string sampling: "read -r up _ < /proc/uptime; read -r online < /sys/devices/system/cpu/online\n"
        + "printf '@@uptime %s\\n@@online %s\\n' \"$up\" \"$online\"\n"
        + "for d in /proc/[0-9]*; do\n"
        + "  [ -O \"$d\" ] || continue\n"
        + "  IFS= read -r st < \"$d/stat\" 2>/dev/null || continue\n"
        + "  set -- ${st##*) }\n"
        + "  printf '%s %s %s\\n' \"${d#/proc/}\" \"$((${12} + ${13}))\" \"${20}\"\n"
        + "done\n"

    // "0-15" or "0-3,6-7" -> how many CPUs that is.
    function countCpus(list) {
        let count = 0
        for (const range of list.split(",")) {
            const [first, last] = range.split("-").map(Number)
            count += last === undefined ? 1 : last - first + 1
        }
        return Math.max(1, count || 1)
    }

    // Each pass closes an interval: the CPU time every process present at both ends used in it. A pid
    // that ended or was reused (its start moved) has no share. Only the last hour is kept.
    function takeSample(text) {
        let at = 0
        const ticks = {}
        for (const line of text.split("\n")) {
            if (line.startsWith("@@uptime ")) {
                at = Number(line.slice(9))
            } else if (line.startsWith("@@online ")) {
                cores = countCpus(line.slice(9))
            } else if (line !== "") {
                const [pid, used, start] = line.split(" ")
                ticks[pid] = { ticks: Number(used), start: Number(start) }
            }
        }
        const kept = spans.filter(span => span.from >= at - history)
        // A pass that comes late (the machine slept) starts over rather than counting the gap as one long
        // idle interval.
        if (lastSampleAt >= 0 && at - lastSampleAt <= 2 * sampleEvery) {
            const used = {}
            for (const pid in ticks) {
                const before = lastTicks[pid]
                if (before && before.start === ticks[pid].start && ticks[pid].ticks > before.ticks)
                    used[pid] = ticks[pid].ticks - before.ticks
            }
            kept.push({ from: lastSampleAt, to: at, used: used })
        }
        spans = kept
        lastTicks = ticks
        lastSampleAt = at
        if (active)
            measure()
    }

    // The median share of the whole machine `pids` used per interval, over the intervals of the last hour
    // that began after `born` (seconds since boot); NaN before the first has passed. The whole machine,
    // as the control center's CPU ring reads, so an app's share and the ring add up.
    function medianCpu(pids, born) {
        const shares = []
        for (const span of spans) {
            if (span.from < born || span.from < now - history)
                continue
            let ticks = 0
            for (const pid of pids) {
                // A process that started after the interval began is a new one wearing an old pid.
                if (starts[pid] / hz <= span.from)
                    ticks += span.used[pid] || 0
            }
            shares.push(ticks / hz / ((span.to - span.from) * cores))
        }
        if (shares.length === 0)
            return NaN
        shares.sort((a, b) => a - b)
        const middle = shares.length >> 1
        return shares.length % 2 ? shares[middle] : (shares[middle - 1] + shares[middle]) / 2
    }

    function measure() {
        const next = {}
        for (const app of apps) {
            let first = Infinity
            let memory = 0
            let weighed = false
            for (const pid of app.pids) {
                if (starts[pid] !== undefined)
                    first = Math.min(first, starts[pid])
                if (pss[pid] !== undefined) {
                    memory += pss[pid]
                    weighed = true
                }
            }
            const born = first / hz
            next[app.key] = {
                memory: weighed ? memory : NaN,
                cpu: medianCpu(app.pids, born),
                minutes: isFinite(born) ? Math.max(0, Math.floor((now - born) / 60)) : NaN
            }
        }
        usage = next
    }

    function send(app, name) {
        if (app.pids.length > 0)
            Quickshell.execDetached(["kill", "-s", name].concat(app.pids.map(String)))
        for (const unit of app.units)
            Quickshell.execDetached(["systemctl", "--user", "kill", "--signal=" + name, unit])
        soon.restart()
    }

    function quit(app) {
        send(app, "TERM")
    }

    function forceQuit(app) {
        send(app, "KILL")
    }

    function focus(app) {
        if (app.windowIds.length > 0)
            Quickshell.execDetached(["niri", "msg", "action", "focus-window", "--id", String(app.windowIds[0])])
    }

    function stopService(service) {
        Quickshell.execDetached(["systemctl", "--user", "stop", "--no-block", service.unit])
        soon.restart()
    }

    function killService(service) {
        Quickshell.execDetached(["systemctl", "--user", "kill", "--signal=KILL", service.unit])
        soon.restart()
    }

    Process {
        id: reader
        command: ["sh", "-c", root.collector]
        stdout: StdioCollector {
            onStreamFinished: root.take(text)
        }
    }

    Process {
        id: weigher
        stdout: StdioCollector {
            onStreamFinished: root.takeWeights(text)
        }
    }

    Process {
        id: sampler
        command: ["sh", "-c", root.sampling]
        stdout: StdioCollector {
            onStreamFinished: root.takeSample(text)
        }
    }

    Timer {
        interval: 2000
        repeat: true
        running: root.active
        triggeredOnStart: true
        onTriggered: if (!reader.running) reader.running = true
    }

    // From the shell's start, shown or not: the median needs the hour before the page opens.
    Timer {
        interval: root.sampleEvery * 1000
        repeat: true
        running: true
        triggeredOnStart: true
        onTriggered: if (!sampler.running) sampler.running = true
    }

    // After an action, look again once the signal has had time to land.
    Timer {
        id: soon
        interval: 500
        onTriggered: if (!reader.running) reader.running = true
    }
}
