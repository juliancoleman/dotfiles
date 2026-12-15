pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// The usage tiles' readings, sampled while the grid shows them: CPU, memory and disk use; the CPU's
// temperature where a sensor reports it; memory pressure (the share of the last ten seconds in which some
// program waited on memory, the kernel's PSI: whether memory is actually short, which the share in use
// doesn't say); and an NVIDIA card's use, temperature and draw through `nvidia-smi`, which needs no X server.
// A reading the machine doesn't have stays NaN, and its column or line isn't drawn.
Singleton {
    id: root

    property int watchers: 0
    readonly property bool active: watchers > 0
    property real cpu: 0
    property real memory: 0
    property real disk: 0
    // °C.
    property real cpuTemperature: NaN
    // Percent of time, 0..100.
    property real memoryPressure: NaN
    // A fraction, °C and W; NaN without an NVIDIA card.
    property real gpu: NaN
    property real gpuTemperature: NaN
    property real gpuPower: NaN
    // What this machine reports at all, which says which columns and lines the tile has.
    readonly property bool hasPressure: !isNaN(memoryPressure)
    readonly property bool hasCpuTemperature: cpuSensor !== ""
    readonly property bool hasGpu: !isNaN(gpu)

    // The CPU sensor's `temp*_input`, found once: k10temp's Tctl or Tdie (AMD), coretemp's package (Intel),
    // else the first reading of a driver named for the CPU.
    property string cpuSensor: ""

    property real _busy: -1
    property real _total: -1

    // nvidia-smi writes "[N/A]" or "[Not Supported]" for what a card doesn't report.
    function number(text) {
        const value = parseFloat(text)
        return isFinite(value) ? value : NaN
    }

    function parse(text) {
        const lines = text.split("\n")
        let memTotal = 0
        let memAvailable = 0
        for (let i = 0; i < lines.length; ++i) {
            const fields = lines[i].trim().split(/\s+/)
            if (fields[0] === "cpu") {
                const values = fields.slice(1).map(Number)
                const total = values.reduce((sum, v) => sum + v, 0)
                const busy = total - values[3] - (values[4] || 0)
                if (_total >= 0 && total > _total)
                    cpu = Math.max(0, Math.min(1, (busy - _busy) / (total - _total)))
                _busy = busy
                _total = total
            } else if (fields[0] === "MemTotal:") {
                memTotal = Number(fields[1])
            } else if (fields[0] === "MemAvailable:") {
                memAvailable = Number(fields[1])
            } else if (fields[0] === "some" && fields[1] && fields[1].startsWith("avg10=")) {
                memoryPressure = number(fields[1].slice(6))
            } else if (fields[0] === "cputemp") {
                cpuTemperature = number(fields[1]) / 1000
            } else if (fields[0] === "gpu") {
                const values = lines[i].trim().slice(4).split(",").map(value => number(value))
                gpu = isNaN(values[0]) ? NaN : Math.max(0, Math.min(1, values[0] / 100))
                gpuTemperature = values[1]
                gpuPower = values[2]
            } else if (fields.length >= 6 && fields[5] === "/") {
                const size = Number(fields[1])
                const used = Number(fields[2])
                if (size > 0)
                    disk = Math.max(0, Math.min(1, used / size))
            }
        }
        if (memTotal > 0)
            memory = Math.max(0, Math.min(1, 1 - memAvailable / memTotal))
    }

    Process {
        id: finder
        running: true
        command: ["sh", "-c", "for h in /sys/class/hwmon/hwmon*; do"
            + " case $(cat \"$h/name\" 2>/dev/null) in k10temp|zenpower|coretemp|cpu_thermal) ;; *) continue ;; esac;"
            + " for l in \"$h\"/temp*_label; do"
            + " case $(cat \"$l\" 2>/dev/null) in Tctl|Tdie|'Package id 0') echo \"${l%_label}_input\"; exit ;; esac;"
            + " done;"
            + " [ -r \"$h/temp1_input\" ] && echo \"$h/temp1_input\" && exit;"
            + " done"]
        stdout: StdioCollector {
            onStreamFinished: root.cpuSensor = text.trim()
        }
    }

    // CPU usage is a delta between samples, so take one at startup to have a baseline on first open.
    Process {
        id: reader
        running: true
        command: ["sh", "-c", "head -n 1 /proc/stat; grep -E '^Mem(Total|Available):' /proc/meminfo;"
            + " df -Pk / | tail -n 1; head -n 1 /proc/pressure/memory 2>/dev/null;"
            + " [ -n \"$1\" ] && echo \"cputemp $(cat \"$1\")\";"
            + " command -v nvidia-smi >/dev/null && nvidia-smi --query-gpu=utilization.gpu,temperature.gpu,power.draw"
            + " --format=csv,noheader,nounits 2>/dev/null | head -n 1 | sed 's/^/gpu /'",
            "sh", root.cpuSensor]
        stdout: StdioCollector {
            onStreamFinished: root.parse(text)
        }
    }

    Timer {
        interval: 1500
        repeat: true
        running: root.active
        triggeredOnStart: true
        onTriggered: if (!reader.running) reader.running = true
    }
}
