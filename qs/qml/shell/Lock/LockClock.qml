import QtQuick
import Quickshell
import ".."
import "../Clock"
import "../Common"

// The lock screen's time, set as on a poster: the hour over the minutes, on the bar's reel digits at display
// size and in the bar's inks, so it reads and rolls over here the way it does there: two digits each, an
// hour's leading zero in the secondary ink. Follows the clock settings (12 or 24 hours, and the AM/PM mark,
// which sits beside the hour).
Item {
    id: face

    // The digits' pixel size, and how far the minutes' line is under the hour's.
    property real digitSize: Theme.textHero
    readonly property real lineGap: Math.round(digitSize * 0.827)
    readonly property real markSize: Math.round(digitSize * 0.12)
    readonly property string motion: ClockConfig.motion
    readonly property bool use24Hour: ClockConfig.use24Hour
    readonly property bool marked: !use24Hour && ClockConfig.showPeriod
    readonly property date now: systemClock.date
    // Where the two lines the digits stand on are, from this item's top.
    readonly property real hourLine: hourOnes.baselineOffset
    readonly property real minuteLine: hourLine + lineGap

    property string hourTensDigit: "0"
    property string hourOnesDigit: "0"
    property string minuteTensDigit: "0"
    property string minuteOnesDigit: "0"
    // What the first showing simply puts there; changes after it roll.
    property bool settled: false

    // Clock/Period reads these from its `clock`.
    property string latinMark: "A"
    property string kanaMark: "前"
    property bool animateLatin: false
    property bool animateKana: false

    implicitWidth: Math.max(hours.x + hours.implicitWidth, minutes.implicitWidth)
    implicitHeight: lineGap + hourOnes.implicitHeight

    function show(moment) {
        const hours = moment.getHours()
        const shown = use24Hour ? hours : (hours % 12 || 12)
        const minutes = moment.getMinutes()
        const nextLatin = hours < 12 ? "A" : "P"
        const nextKana = hours < 12 ? "前" : "後"
        animateLatin = settled && latinMark !== nextLatin
        animateKana = settled && kanaMark !== nextKana
        hourTensDigit = String(Math.floor(shown / 10))
        hourOnesDigit = String(shown % 10)
        minuteTensDigit = String(Math.floor(minutes / 10))
        minuteOnesDigit = String(minutes % 10)
        latinMark = nextLatin
        kanaMark = nextKana
    }

    onUse24HourChanged: show(systemClock.date)
    Component.onCompleted: {
        show(systemClock.date)
        settled = true
    }

    SystemClock {
        id: systemClock
        precision: SystemClock.Minutes
        onDateChanged: face.show(date)
    }

    Row {
        id: hours
        spacing: 0

        Digit {
            digit: face.hourTensDigit
            color: face.hourTensDigit === "0" ? Theme.textSecondary : Theme.textPrimary
        }
        Digit { id: hourOnes; digit: face.hourOnesDigit }

        Item {
            visible: face.marked
            width: visible ? Math.max(kana.implicitWidth, latin.implicitWidth) + face.markSize : 0
            height: hourOnes.implicitHeight

            Period {
                id: kana
                visible: I18n.japanese
                clock: face
                kana: true
                fontPixelSize: face.markSize
                x: face.markSize
                y: hourOnes.baselineOffset - baselineOffset
            }
            Period {
                id: latin
                visible: !I18n.japanese
                clock: face
                fontPixelSize: face.markSize
                x: face.markSize
                y: hourOnes.baselineOffset - baselineOffset
            }
        }
    }

    Row {
        id: minutes
        y: face.lineGap
        spacing: 0

        Digit { digit: face.minuteTensDigit }
        Digit { digit: face.minuteOnesDigit }
    }

    component Digit: DigitTicker {
        motion: face.motion
        animateChange: face.settled
        fontPixelSize: face.digitSize
        color: Theme.textPrimary
        renderType: Text.CurveRendering
        pace: 2.4
    }
}
