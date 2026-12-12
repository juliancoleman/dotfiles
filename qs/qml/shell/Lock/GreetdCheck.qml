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
    readonly property bool active: asking || settling.running || Greetd.state !== GreetdState.Inactive

    signal passed()
    signal failed(string kind)
    signal said(string message, bool isError)

    property string secret: ""
    property string who: ""
    // An entry is with greetd and its answer has not come.
    property bool asking: false

    function start(user, entry) {
        if (!Greetd.available || user === "")
            return false
        secret = entry
        who = user
        asking = true
        if (!settling.running)
            Greetd.createSession(who)
        return true
    }

    function abort() {
        secret = ""
        asking = false
        if (Greetd.state === GreetdState.Authenticating)
            Greetd.cancelSession()
    }

    // After a refusal Quickshell (0.3.2) cancels the session greetd has already ended, and greetd answers
    // that with an error of its own. That answer belongs to no entry: it is not passed on, and the next
    // entry is held back until it has had time to arrive, so it cannot be taken for the next one's.
    Timer {
        id: settling
        interval: 400
        onTriggered: if (check.asking) Greetd.createSession(check.who)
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
            check.asking = false
            settling.restart()
            check.failed("wrong")
        }

        function onError(error) {
            if (!check.asking || settling.running)
                return
            console.warn("qs greeter: greetd", error)
            check.secret = ""
            check.asking = false
            check.failed("fault")
        }

        function onReadyToLaunch() {
            check.secret = ""
            check.asking = false
            check.passed()
            Greetd.launch(check.session, check.environment, true)
        }
    }
}
