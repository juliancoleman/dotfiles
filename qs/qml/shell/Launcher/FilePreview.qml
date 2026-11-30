import QtQuick
import "../Common"

// The pane beside the launcher's results: the selection, shown (Launcher/PreviewFace). Every kind of result
// has a face, and one selection gives way to the next by fading across, so moving over mixed results
// (an app, a file, a photo, a setting) never empties the pane or cuts from one to the other.
Item {
    id: root

    property var item: null
    property string motion: Theme.motion
    // Which of the two faces shows the selection; the other holds the one before while it fades.
    property bool onFirst: true
    property string shownKey: ""

    function keyOf(item) {
        if (!item)
            return ""
        if (item.kind === "app")
            return "app:" + item.entry.id
        if (item.kind === "file")
            return "file:" + item.file.path
        if (item.kind === "photo")
            return "photo:" + item.photo.id
        return "setting:" + item.section.id + "/" + (item.control.key || item.control.title)
    }

    // The same result arrives as a new object whenever the searches answer again; only another result
    // changes faces.
    onItemChanged: {
        const key = keyOf(item)
        if (key !== shownKey) {
            shownKey = key
            onFirst = !onFirst
        }
        const front = onFirst ? first : second
        front.item = item
        front.key = key
    }

    PreviewFace {
        id: first
        anchors.fill: parent
        opacity: root.onFirst ? 1 : 0
        visible: opacity > 0.001

        Behavior on opacity {
            Settle { motion: root.motion; factor: Theme.hoverFade }
        }
    }

    PreviewFace {
        id: second
        anchors.fill: parent
        opacity: root.onFirst ? 0 : 1
        visible: opacity > 0.001

        Behavior on opacity {
            Settle { motion: root.motion; factor: Theme.hoverFade }
        }
    }
}
