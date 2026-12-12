import QtQuick
import Quickshell
import ".."
import "../Clock"
import "../Common"

// The lock screen's time: the bar's reel digits at display size, so a minute rolls over here the way it
// does there. Follows the clock settings (12 or 24 hours, the AM/PM mark and which side it sits on).
Item {
    id: face

    // The digits' pixel size; the mark is a fifth of it.
    property real digitSize: Theme.textHero
    readonly property real markSize: Math.round(digitSize * 0.2)
    readonly property string motion: ClockConfig.motion
    readonly property bool use24Hour: ClockConfig.use24Hour
    readonly property bool marked: !use24Hour && ClockConfig.showPeriod
    readonly property date now: systemClock.date

    property string hourTens: "0"
    property string hourOnes: "0"
    property string minuteTens: "0"
    property string minuteOnes: "0"
    // What the first showing simply puts there; changes after it roll.
    property bool settled: false

    // Clock/Period reads these from its `clock`.
    property string latinMark: "A"
    property string kanaMark: "前"
    property bool animateLatin: false
    property bool animateKana: false

    implicitWidth: row.implicitWidth
    implicitHeight: row.implicitHeight

    function show(moment) {
        const hours = moment.getHours()
        const shown = use24Hour ? hours : (hours % 12 || 12)
        const minutes = moment.getMinutes()
        const nextLatin = hours < 12 ? "A" : "P"
        const nextKana = hours < 12 ? "前" : "後"
        animateLatin = settled && latinMark !== nextLatin
        animateKana = settled && kanaMark !== nextKana
        hourTens = String(Math.floor(shown / 10))
        hourOnes = String(shown % 10)
        minuteTens = String(Math.floor(minutes / 10))
        minuteOnes = String(minutes % 10)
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
        id: row
        anchors.centerIn: parent
        spacing: 0

        // 午前/午後 leads the time.
        Item {
            visible: face.marked && I18n.japanese
            width: visible ? kana.implicitWidth + face.markSize * 0.5 : 0
            height: ones.implicitHeight

            Period {
                id: kana
                clock: face
                kana: true
                fontPixelSize: face.markSize
                y: ones.baselineOffset - baselineOffset
            }
        }

        // A 12-hour clock writes 9:41, not 09:41.
        Digit {
            digit: face.hourTens
            visible: face.use24Hour || face.hourTens !== "0"
        }
        Digit { id: ones; digit: face.hourOnes }
        Text {
            text: ":"
            width: implicitWidth
            height: ones.implicitHeight
            color: Theme.textPrimary
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            font.family: Theme.latinFontFamily
            font.pixelSize: face.digitSize
            font.weight: Theme.clockFontWeight
            font.kerning: false
            renderType: Text.CurveRendering
        }
        Digit { digit: face.minuteTens }
        Digit { digit: face.minuteOnes }

        // AM/PM trails it.
        Item {
            visible: face.marked && !I18n.japanese
            width: visible ? latin.implicitWidth + face.markSize * 0.5 : 0
            height: ones.implicitHeight

            Period {
                id: latin
                clock: face
                fontPixelSize: face.markSize
                x: face.markSize * 0.5
                y: ones.baselineOffset - baselineOffset
            }
        }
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
