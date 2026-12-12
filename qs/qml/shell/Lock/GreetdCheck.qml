import QtQuick
import Quickshell
import Quickshell.Services.Greetd

// Checks an entry by logging in: what the login screen asks. greetd opens a session for the user, PAM asks
// for the password through it, and once it is accepted greetd is told what to start (`session`); this
// program then ends, and the compositor it runs in with it.
Scope {
    id: check

    // The session greetd starts, and what is added to its environment ("NAME=value").
    required property var session
    property var environment: []

    // Still true once the password is accepted: the session is on its way and nothing more is taken.
    readonly property bool active: Greetd.state !== GreetdState.Inactive

    signal passed()
    signal failed(string kind)
    signal said(string message, bool isError)

    property string secret: ""

    function start(user, entry) {
        if (!Greetd.available || user === "")
            return false
        secret = entry
        Greetd.createSession(user)
        return true
    }

    function abort() {
        secret = ""
        if (Greetd.state === GreetdState.Authenticating)
            Greetd.cancelSession()
    }

    Connections {
        target: Greetd

        function onAuthMessage(message, error, responseRequired, echoResponse) {
            if (responseRequired) {
                const entry = check.secret
                check.secret = ""
                Greetd.respond(entry)
            } else if (message !== "") {
                check.said(message, error)
            }
        }

        function onAuthFailure(message) {
            check.secret = ""
            check.failed("wrong")
        }

        function onError(error) {
            console.warn("qs greeter: greetd", error)
            check.secret = ""
            check.failed("fault")
        }

        function onReadyToLaunch() {
            check.secret = ""
            check.passed()
            Greetd.launch(check.session, check.environment, true)
        }
    }
}
