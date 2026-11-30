import QtQuick
import ".."
import "../Clock"
import "../Common"
import "../Control"
import "../Status"

// What the weather capsule opens into: the place row with its close action, and below it the forecast
// (WeatherBody), which reads the shared helpers here through `panel`.
Item {
    id: root

    signal closeRequested()

    // The place row shares the capsule's height in the pill; its close action takes the capsule's place, like
    // the control center's ring, so it sits where the pointer already is. anchorWidth is 0 when the capsule isn't
    // in this panel (lent to the notch, where the capsule itself becomes the close action).
    property real rowHeight: 26
    property real anchorWidth: 0
    // Which corner the capsule holds: below a bottom or side bar's pill the place row moves to the bottom with
    // it, and along a left bar the close action sits at the left end.
    property bool anchorLeft: false
    property bool anchorBottom: false
    // Where the screen runs out first, everything but the place row scrolls.
    property real maxHeight: Infinity
    // The notched weather trigger becomes the close action while this panel is open.
    property bool closeInAnchor: false
    // How far open the panel is, 0 to 1; the close action comes in with it.
    property real openProgress: 1
    property string motion: "easeOut"
    property real pad: Theme.panelPad
    readonly property real innerWidth: width - pad * 2
    readonly property bool clock24: ClockConfig.use24Hour
    readonly property var today: WeatherService.daily.length > 0 ? WeatherService.daily[0] : null

    implicitHeight: placeRow.height + Theme.panelHeaderGap + scroller.height + pad

    function degrees(celsius) {
        return celsius === null || celsius === undefined || isNaN(celsius) ? "–" : WeatherService.toUnits(celsius) + "°"
    }

    // Hourly entries carry their own offset; anything else (sun, alert ends) looks its offset up.
    function timeLabel(epoch, minutes, offset) {
        const local = WeatherService.wallClock(epoch, offset === undefined ? WeatherService.offsetAt(epoch) : offset)
        return I18n.timeOfDay(local.getUTCHours(), local.getUTCMinutes(), clock24, minutes)
    }

    function speed(kmh) {
        return WeatherService.imperial ? Math.round(kmh / 1.609344) + " mph" : Math.round(kmh) + " km/h"
    }

    function dayName(day, index) {
        return index === 0 ? I18n.tr("Today") : Qt.locale(I18n.qtLocale).dayName(day.weekday, Locale.ShortFormat)
    }

    readonly property var windNow: {
        const observed = WeatherService.wind
        if (observed)
            return observed
        const next = WeatherService.hourly[0]
        return next && next.windKmh !== null ? { kmh: next.windKmh, gustKmh: null, from: next.windFrom } : null
    }
    readonly property string windText: !windNow ? ""
        : I18n.tr("Wind %1%2").arg(speed(windNow.kmh)).arg(windNow.from ? " " + I18n.tr(windNow.from) : "")
          + (windNow.gustKmh ? I18n.tr(", gusts %1").arg(speed(windNow.gustKmh)) : "")

    // The week's coldest low and warmest high, the scale every day's range bar reads against.
    readonly property var weekRange: {
        let low = Infinity
        let high = -Infinity
        for (const d of WeatherService.daily) {
            low = Math.min(low, WeatherService.toUnits(d.low))
            high = Math.max(high, WeatherService.toUnits(d.high))
        }
        return low === Infinity ? { low: 0, high: 1 } : { low: low, high: Math.max(low + 1, high) }
    }

    // US AQI bands; the axis runs to 300 and everything past it sits at the end.
    readonly property var aqiBands: [50, 100, 150, 200, 300]
    readonly property int aqi: WeatherService.airQuality ? WeatherService.airQuality.aqi : 0
    function aqiColor(aqi) {
        if (aqi <= 50)
            return Theme.aqiGood
        if (aqi <= 100)
            return Theme.aqiModerate
        if (aqi <= 150)
            return Theme.aqiSensitive
        if (aqi <= 200)
            return Theme.aqiUnhealthy
        if (aqi <= 300)
            return Theme.aqiVeryUnhealthy
        return Theme.aqiHazardous
    }

    function severe(alert) {
        return alert.severity === "Extreme" || alert.severity === "Severe"
    }

    Item {
        id: placeRow
        x: root.pad
        y: root.anchorBottom ? scroller.y + scroller.height + Theme.panelHeaderGap : 0
        width: root.innerWidth
        height: root.rowHeight

        // The header row of the other panels: the same title, as far inside the gutter, and beside the close
        // action by the trigger's own width when that sits at the left.
        Row {
            readonly property real room: Math.max(0, root.innerWidth - x
                - (root.closeInAnchor || root.anchorLeft ? 0 : closeButton.width + Theme.px(8)) - Theme.px(14))
            x: root.anchorLeft && closeButton.visible ? root.rowHeight : Theme.panelHeaderInset
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.px(4)

            PanelTitle {
                id: placeName
                text: WeatherService.place || I18n.tr("Weather")
                elide: Text.ElideRight
                width: Math.min(implicitWidth, parent.room)
            }

            StatusGlyph {
                anchors.verticalCenter: placeName.verticalCenter
                visible: WeatherService.automatic
                width: Theme.px(10)
                height: Theme.px(10)
                icon: "navigation"
                ink: Theme.textSecondary
            }
        }

        PanelCloseButton {
            id: closeButton
            opened: root.openProgress
            visible: !root.closeInAnchor
            label: I18n.tr("Close weather")
            motion: root.motion
            // Centered on the capsule's corner of the panel, whichever it is; at the row's end without one.
            triggerCenter: root.anchorWidth > 0
                ? (root.anchorLeft ? root.anchorWidth / 2 : root.width - root.anchorWidth / 2) - root.pad
                : parent.width - width / 2
            onActivated: root.closeRequested()
        }
    }

    // A panel opened again is read from the top: once it has closed, out of sight, it goes back there.
    readonly property bool shut: openProgress <= 0.001
    onShutChanged: {
        if (shut) {
            scroller.scroller.glide.stop()
            scroller.cancelFlick()
            scroller.contentY = 0
        }
    }

    MomentumFlickable {
        id: scroller
        x: root.pad
        y: root.anchorBottom ? root.pad : placeRow.height + Theme.panelHeaderGap
        width: root.innerWidth
        height: Math.max(0, Math.min(body.implicitHeight,
            root.maxHeight - placeRow.height - Theme.panelHeaderGap - root.pad))
        contentHeight: body.implicitHeight
        clip: true

        WeatherBody {
            id: body
            width: root.innerWidth
            panel: root
        }
    }
}
