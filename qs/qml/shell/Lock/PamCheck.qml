import QtQuick
import Quickshell
import Quickshell.Services.Pam

// Checks an entry against PAM (service `qs-lock`): what the lock screen asks. The entry is held only until
// PAM asks for it.
Scope {
    id: check

    readonly property bool active: pam.active

    signal passed()
    // "wrong", "tries" (PAM will take no more), "error" (the check itself failed) or "fault" (PAM broke off).
    signal failed(string kind)
    // A module speaking for itself, such as a security key asking to be touched.
    signal said(string message, bool isError)

    property string secret: ""

    function start(user, entry) {
        secret = entry
        if (pam.start())
            return true
        secret = ""
        return false
    }

    function abort() {
        if (pam.active)
            pam.abort()
        secret = ""
    }

    PamContext {
        id: pam

        config: "qs-lock"

        onPamMessage: {
            if (responseRequired) {
                const entry = check.secret
                check.secret = ""
                respond(entry)
            } else if (message !== "") {
                check.said(message, messageIsError)
            }
        }

        onCompleted: result => {
            check.secret = ""
            if (result === PamResult.Success)
                check.passed()
            else
                check.failed(result === PamResult.MaxTries ? "tries"
                             : result === PamResult.Error ? "error" : "wrong")
        }

        onError: error => {
            console.warn("qs lock: PAM", PamError.toString(error))
            check.secret = ""
            check.failed("fault")
        }
    }
}
