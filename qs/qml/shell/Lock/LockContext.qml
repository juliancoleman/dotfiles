import QtQuick
import Quickshell
import Quickshell.Services.Pam
import "../Common"

// What every screen's lock surface shares: the entry as typed so far, the check that is running, and how
// the last one ended. The password is checked by PAM (service `qs-lock`); nothing else unlocks.
//
// The entry is taken out of the field the moment it is submitted and handed to PAM once, then dropped.
// Typing is never held back: the field stays writable while a check runs, and an entry submitted meanwhile
// waits its turn, so a hardware key that types the password twice in a row loses no keystroke.
Scope {
    id: root

    // The entry, mirrored into every screen's field.
    property string text: ""
    readonly property bool checking: pam.active
    // What the line over the entry says: nothing, PAM's own message, or why the last entry was refused.
    property string notice: ""
    property bool refused: false
    // Goes up with every refusal; a surface shakes its entry when it changes.
    property int refusals: 0
    readonly property string user: Quickshell.env("USER") || Quickshell.env("LOGNAME") || ""

    signal unlocked()

    // Handed to PAM when it asks, then emptied.
    property string secret: ""
    // Submitted while a check was running.
    property string queued: ""

    // A new entry takes the last refusal off the screen.
    onTextChanged: {
        if (text !== "" && !checking) {
            refused = false
            notice = ""
        }
    }

    function submit() {
        if (text === "")
            return
        const entry = text
        text = ""
        if (pam.active) {
            queued = entry
            return
        }
        check(entry)
    }

    function check(entry) {
        secret = entry
        refused = false
        notice = ""
        if (!pam.start())
            refuse(I18n.tr("Could not check the password"))
    }

    function refuse(why) {
        secret = ""
        refused = true
        notice = why
        refusals += 1
    }

    // A fresh lock starts from nothing: no half-typed entry from the last time, no old refusal.
    function reset() {
        if (pam.active)
            pam.abort()
        text = ""
        secret = ""
        queued = ""
        refused = false
        notice = ""
    }

    PamContext {
        id: pam

        config: "qs-lock"

        onPamMessage: {
            if (responseRequired) {
                const entry = root.secret
                root.secret = ""
                respond(entry)
            } else if (message !== "") {
                // A module speaking for itself, such as a security key asking to be touched.
                root.notice = message
                root.refused = messageIsError
            }
        }

        onCompleted: result => {
            root.secret = ""
            if (result === PamResult.Success) {
                root.queued = ""
                root.text = ""
                root.refused = false
                root.notice = ""
                root.unlocked()
                return
            }
            root.refuse(result === PamResult.MaxTries ? I18n.tr("Too many tries")
                        : result === PamResult.Error ? I18n.tr("Could not check the password")
                        : I18n.tr("Wrong password"))
            if (root.queued !== "") {
                const next = root.queued
                root.queued = ""
                Qt.callLater(root.check, next)
            }
        }

        onError: error => {
            console.warn("qs lock: PAM", PamError.toString(error))
            root.queued = ""
            root.refuse(I18n.tr("Could not check the password"))
        }
    }
}
