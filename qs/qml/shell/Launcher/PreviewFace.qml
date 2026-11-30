import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import ".."
import "../Common"
import "../Settings"
import "../Status"

// One selection, shown: what it looks like (an image, a PDF's first page, the start of a text file, a photo
// from the library, an icon) over what it is, as a short list of facts. The stage keeps its size whatever is
// selected, and the facts keep their rows: one not known yet is a dash, so nothing moves as answers arrive.
Item {
    id: face

    // { kind: "app", entry }, { kind: "file", file }, { kind: "photo", photo },
    // { kind: "setting", section, control }; or null.
    property var item: null
    // What `item` is, whichever object carries it; the face starts over only when this changes.
    property string key: ""

    readonly property var file: item && item.kind === "file" ? item.file : null
    readonly property var entry: item && item.kind === "app" ? item.entry : null
    readonly property var photo: item && item.kind === "photo" ? item.photo : null
    readonly property var setting: item && item.kind === "setting" ? item : null
    readonly property string kind: file ? FileSearch.kindOf(file) : ""
    readonly property string cacheDir: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/qs-preview"
    readonly property string unknown: "—"
    readonly property int rowGap: Theme.px(3)
    readonly property int columnGap: Theme.px(8)
    // Room kept under the stage for a title and five facts, so the stage is the same for every selection.
    readonly property real reserve: Theme.px(10) + Math.ceil(titleFace.height) + rowGap
        + 5 * Math.ceil(factFace.height) + 5 * rowGap

    property string textBody: ""
    property string pageImage: ""
    // The library's larger rendition of the photo, once fetched; its thumbnail stands in until then.
    property string photoImage: ""
    // What the file itself answered: size, mtime, dims, pages, lines, items.
    property var facts: ({})

    readonly property string title: entry ? entry.name
        : file ? file.name
        : photo ? PhotoSearch.dayText(photo, Locale.LongFormat) || photo.name
        : setting ? I18n.tr(setting.control.title) : ""

    // [{ label, value, lines }]: `lines` above one lets a value wrap that far.
    readonly property var rows: {
        const out = []
        const add = (label, value, lines) => {
            if (value !== "")
                out.push({ label: I18n.tr(label), value: value, lines: lines || 1 })
        }
        const known = name => facts[name] !== undefined && facts[name] !== "" ? String(facts[name]) : unknown
        if (file) {
            add("Kind", FileSearch.kindName(file))
            add("Where", file.dir)
            if (file.isDir) {
                add("Items", known("items"))
            } else {
                add("Size", facts.size !== undefined ? sizeText(facts.size) : unknown)
                if (kind === "image")
                    add("Dimensions", known("dims").replace("x", " × "))
                else if (kind === "pdf")
                    add("Pages", known("pages"))
                else if (kind === "text")
                    add("Lines", known("lines"))
            }
            add("Modified", facts.mtime !== undefined ? stamp(new Date(facts.mtime * 1000)) : unknown)
        } else if (photo) {
            // Five lines at most, like every kind: a video says its length where a photo names its camera.
            add("Time", PhotoSearch.timeText(photo))
            add("Place", photo.place)
            if (photo.video)
                add("Kind", [I18n.tr("Video"), photo.length].filter(part => part !== "").join(" · "))
            else
                add("Camera", photo.camera)
            add("Size", [photo.width > 0 ? photo.width + " × " + photo.height : "",
                photo.bytes > 0 ? sizeText(photo.bytes) : ""].filter(part => part !== "").join(" · "))
            add("File", photo.name)
        } else if (entry) {
            add("Kind", entry.genericName || I18n.tr("Application"))
            add("About", entry.comment || "", 2)
            add("Category", entry.categories.slice(0, 3).join(" · "))
            const used = AppSearch.usage[entry.id]
            add("Used", used ? I18n.tr("Opened %1 times").arg(used.count) : "")
        } else if (setting) {
            add("Kind", I18n.tr("Setting"))
            add("Section", I18n.tr(setting.section.title))
            add("Value", SettingsModel.valueLabel(setting.control))
            add("Choices", (setting.control.choices || []).map(choice => I18n.tr(choice.label)).join(" · "), 2)
        }
        return out
    }
    // Values start on one line whatever is selected: after the widest label there is.
    readonly property var labels: ["Kind", "Where", "Size", "Dimensions", "Pages", "Lines", "Items", "Modified",
        "Time", "Place", "Camera", "File", "About", "Category", "Used", "Section", "Value", "Choices"]
    readonly property real labelColumn: Math.ceil(Math.max(...labels.map(label => factFace.advanceWidth(I18n.tr(label)))))

    onKeyChanged: {
        // What belonged to the last selection goes at once; what this one needs is asked for once the
        // selection rests, so arrowing through results doesn't start a render per row passed.
        textBody = ""
        pageImage = ""
        facts = ({})
        photoImage = photo && PhotoSearch.cached[PhotoSearch.previewPath(photo)] ? "file://" + PhotoSearch.previewPath(photo) : ""
        probe.running = false
        head.running = false
        render.running = false
        settle.restart()
    }

    function sizeText(bytes) {
        const units = ["B", "KB", "MB", "GB", "TB"]
        let value = bytes
        let unit = 0
        while (value >= 1000 && unit < units.length - 1) {
            value /= 1000
            unit += 1
        }
        return (unit === 0 ? value : value.toFixed(value < 10 ? 1 : 0)) + " " + units[unit]
    }

    // A day and a time of day, as the locale and the clock setting write them.
    function stamp(when) {
        return when.toLocaleDateString(Qt.locale(I18n.qtLocale), Locale.ShortFormat) + " "
            + I18n.timeOfDay(when.getHours(), when.getMinutes(), ClockConfig.use24Hour, true)
    }

    function run(process, command) {
        process.running = false
        process.command = command
        Qt.callLater(() => process.running = true)
    }

    // What a file says about itself, as `name=value` lines. A text file past 50 MB is not counted.
    readonly property string prober: 'p=$1\n[ -e "$p" ] || exit 0\n'
        + 'stat -c "size=%s" -- "$p"; stat -c "mtime=%Y" -- "$p"\n'
        + 'case $2 in\n'
        + 'image) printf "dims=%s\\n" "$(file -b -- "$p" | grep -oE "[0-9]+ ?x ?[0-9]+" | tail -n 1 | tr -d " ")" ;;\n'
        + 'pdf) printf "pages=%s\\n" "$(pdfinfo -- "$p" 2>/dev/null | grep -E "^Pages:" | grep -oE "[0-9]+")" ;;\n'
        + 'text) [ "$(stat -c %s -- "$p")" -le 50000000 ] && printf "lines=%s\\n" "$(wc -l < "$p")" ;;\n'
        + 'folder) printf "items=%s\\n" "$(ls -A -- "$p" | wc -l)" ;;\n'
        + 'esac\n'

    Timer {
        id: settle
        interval: 90
        onTriggered: {
            if (face.photo && face.photoImage === "") {
                const asked = face.photo.id
                PhotoSearch.preview(face.photo, function (url) {
                    if (face.photo && face.photo.id === asked)
                        face.photoImage = url
                })
            }
            if (!face.file)
                return
            face.run(probe, ["sh", "-c", face.prober, "sh", face.file.path, face.kind])
            if (face.kind === "text")
                face.run(head, ["head", "-c", "2400", face.file.path])
            else if (face.kind === "pdf")
                face.run(render, ["sh", "-c", 'mkdir -p "$1" && pdftoppm -png -f 1 -l 1 -singlefile -scale-to 520 "$2" "$1/$3"',
                    "sh", face.cacheDir, face.file.path, Qt.md5(face.file.path)])
        }
    }

    Process {
        id: probe
        property string asked: ""
        onStarted: asked = face.key
        stdout: StdioCollector {
            onStreamFinished: {
                if (probe.asked !== face.key)
                    return
                const found = {}
                for (const line of text.split("\n")) {
                    const at = line.indexOf("=")
                    if (at > 0 && line.slice(at + 1) !== "")
                        found[line.slice(0, at)] = line.slice(at + 1)
                }
                for (const name of ["size", "mtime"]) {
                    if (found[name] !== undefined)
                        found[name] = Number(found[name])
                }
                face.facts = found
            }
        }
    }

    Process {
        id: head
        property string asked: ""
        onStarted: asked = face.key
        stdout: StdioCollector {
            onStreamFinished: {
                if (head.asked === face.key)
                    face.textBody = text.includes("\u0000") ? "" : text
            }
        }
    }

    Process {
        id: render
        property string path: ""
        onStarted: path = face.file ? face.cacheDir + "/" + Qt.md5(face.file.path) + ".png" : ""
        onExited: code => {
            if (code === 0 && face.file && path.endsWith(Qt.md5(face.file.path) + ".png"))
                face.pageImage = "file://" + path + "?" + Date.now()
        }
    }

    FontMetrics {
        id: titleFace
        font.family: Theme.fontFamily
        font.pixelSize: Theme.textBody
        font.weight: Font.Medium
    }

    FontMetrics {
        id: factFace
        font.family: Theme.fontFamily
        font.pixelSize: Theme.textLabel
    }

    Rectangle {
        id: stage
        width: parent.width
        height: Math.max(Theme.px(72), Math.min(width * 0.9, parent.height - face.reserve))
        readonly property bool boxed: face.kind === "image" || face.kind === "pdf" || face.photo !== null
        // Only a picture is boxed, in a ruled frame. Text and icons sit straight on the panel.
        radius: Theme.radiusInput
        color: Theme.clear
        border.width: boxed ? Theme.line : 0
        border.color: Theme.edge
        clip: true

        // A file's picture: the image itself, or a PDF's first page.
        Image {
            anchors.fill: parent
            anchors.margins: Theme.px(10)
            visible: face.kind === "image" || face.kind === "pdf"
            source: face.kind === "image" ? FileSearch.url(face.file.path) : face.kind === "pdf" ? face.pageImage : ""
            sourceSize: Qt.size(520, 520)
            fillMode: Image.PreserveAspectFit
            asynchronous: true
            cache: false
            smooth: true
        }

        // A photo is there at once as its thumbnail, already on disk; the larger rendition comes in over
        // it when it has arrived, so nothing blanks in between.
        Image {
            anchors.fill: parent
            anchors.margins: Theme.px(10)
            visible: face.photo !== null
            source: face.photo ? face.photo.thumb : ""
            fillMode: Image.PreserveAspectFit
            smooth: true
        }

        Image {
            anchors.fill: parent
            anchors.margins: Theme.px(10)
            visible: face.photo !== null
            source: face.photoImage
            sourceSize: Qt.size(520, 520)
            fillMode: Image.PreserveAspectFit
            asynchronous: true
            smooth: true
            opacity: status === Image.Ready ? 1 : 0

            Behavior on opacity {
                Settle { motion: Theme.motion; factor: Theme.hoverFade }
            }
        }

        Text {
            anchors.fill: parent
            anchors.margins: Theme.px(2)
            visible: face.kind === "text" && face.textBody !== ""
            text: face.textBody
            textFormat: Text.PlainText
            wrapMode: Text.WrapAnywhere
            clip: true
            color: Theme.textSecondary
            // Source text previews stay monospace on purpose.
            font.family: "monospace"
            font.pixelSize: Theme.textCaption
            lineHeight: 1.15
        }

        IconImage {
            readonly property bool fallback: face.entry !== null || face.kind === "folder" || face.kind === "other"
                || (face.kind === "text" && face.textBody === "")
            anchors.centerIn: parent
            visible: fallback && source != ""
            implicitSize: Theme.px(72)
            asynchronous: true
            source: face.entry ? AppSearch.icon(face.entry) : face.file ? FileSearch.icon(face.file) : ""
        }

        // A setting has no icon of its own: its section's glyph, as in the list.
        StatusGlyph {
            anchors.centerIn: parent
            visible: face.setting !== null
            width: Theme.px(56)
            height: width
            icon: face.setting ? face.setting.control.icon || face.setting.section.icon : ""
        }
    }

    Column {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: 2
        anchors.rightMargin: 2
        y: stage.height + Theme.px(10)
        spacing: face.rowGap

        Text {
            width: parent.width
            text: face.title
            textFormat: Text.PlainText
            elide: face.file ? Text.ElideMiddle : Text.ElideRight
            color: Theme.textPrimary
            font: titleFace.font
        }

        Repeater {
            model: face.rows

            Item {
                id: fact
                required property var modelData
                width: parent.width
                implicitHeight: value.implicitHeight

                Text {
                    width: face.labelColumn
                    text: fact.modelData.label
                    color: Theme.textSecondary
                    font: factFace.font
                }

                Text {
                    id: value
                    x: face.labelColumn + face.columnGap
                    width: parent.width - x
                    text: fact.modelData.value
                    textFormat: Text.PlainText
                    wrapMode: fact.modelData.lines > 1 ? Text.Wrap : Text.NoWrap
                    maximumLineCount: fact.modelData.lines
                    // A path or a file's name is told apart by its end as much as its start.
                    elide: face.file || face.photo ? Text.ElideMiddle : Text.ElideRight
                    color: Theme.textPrimary
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.textLabel
                    font.features: { "tnum": 1 }
                }
            }
        }
    }
}
