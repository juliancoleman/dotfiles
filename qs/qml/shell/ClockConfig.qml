pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import "Common"

Singleton {
    id: root

    readonly property string path: Quickshell.env("QS_CONFIG_FILE")
        || (Quickshell.env("HOME") || "") + "/.config/qs/config.json"

    property bool loaded: false
    property var document: ({})
    property string placement: "right"
    property bool use24Hour: true
    property bool showPeriod: true
    property string locale: "en"
    property string motion: "easeOut"
    property string presentation: "pill"
    property bool shadow: true
    // Multiplies every size token in Theme; a 2K panel at scale 1 wants the bar a quarter larger.
    property real scale: 1
    // "list", "large", or "small" grid.
    property string launcherView: "large"
    // The Immich library the launcher searches for photos, as "http://host:port"; empty for none.
    property string photosUrl: ""
    // The calendar's agenda (Agenda/AgendaService), each part off while empty: the CalDAV calendar whose
    // events it lists, as its collection's URL, with the user to sign in as; the Obsidian tracker folder
    // whose issues it lists as tasks, as a path; and the statuses an issue is listed in, in the list's order.
    property string agendaCalendar: ""
    property string agendaUser: ""
    property string agendaTracker: ""
    property var agendaLanes: ["Doing", "Next"]
    property int duration: 250
    property real springOvershoot: 2
    property string batteryPercentage: "low"
    property bool doNotDisturb: false
    property bool weatherEnabled: true
    property string weatherUnits: "imperial"
    property string weatherLocationMode: "exact"
    // { name, region, latitude, longitude } chosen in Settings, or null.
    property var weatherLocation: null
    property bool weatherAlerts: true
    // "pens" (the shell's own inks) or "matugen" (generated from the wallpaper).
    property string themePalette: "pens"
    // "dark" or "light" (the Night and Paper pages).
    property string themeAppearance: "dark"
    // DualSense lightbars by Bluetooth address (lowercase): { on, mode, color, brightness, speed }. Only
    // controllers listed here are painted; the rest keep whatever their driver or Steam sets.
    property var dualsense: ({})
    // The backlight follows the light sensor (AutoBrightness), shifted by `brightnessBias`: the user's last
    // correction to its curve, as a fraction of full brightness.
    property bool autoBrightness: false
    property real brightnessBias: 0
    // Refresh rate per output (niri's connector name) in mHz, as niri reports it: { "eDP-1": 60000 }.
    // Outputs not listed keep whatever niri chose.
    property var refreshRates: ({})
    // Idle minutes before the screen locks and turns off (Lock/LockIdle, in the lock's process, acts on them).
    property int screenOffMinutes: 5
    // The keyboard backlight (KeyboardBacklight): how bright the keys are when lit, whether they wait for low
    // light, and the seconds without input before they go dark (0 for never).
    property real keyboardBrightness: 0.5
    property bool keyboardAdaptive: true
    property int keyboardOffAfter: 30

    onMotionChanged: Theme.motion = motion
    onDurationChanged: Theme.motionDuration = duration
    onSpringOvershootChanged: Theme.springOvershoot = springOvershoot
    onScaleChanged: Theme.scale = scale
    // A panel lent to the notch is drawn inside the clock's zoom, which glyphs drawn at their size would blur.
    onPresentationChanged: Theme.readingRender = presentation === "notch" ? Text.QtRendering : Text.NativeRendering
    onLocaleChanged: I18n.locale = locale
    onThemePaletteChanged: {
        Theme.palette = themePalette
        // Recomputed on every switch to matugen, so a changed wallpaper is picked up then.
        if (themePalette === "matugen")
            Matugen.regenerate()
    }
    onThemeAppearanceChanged: Theme.dark = Theme.nightOnly || themeAppearance === "dark"

    function oneOf(...allowed) {
        return raw => allowed.indexOf(raw) >= 0
    }

    function within(low, high) {
        return raw => typeof raw === "number" && raw >= low && raw <= high
    }

    // One value from the file: the default when it's absent, the value itself when the shell understands
    // it, and otherwise the value already in memory, with a warning, so a hand-edited typo is neither
    // silently swapped for a default nor rewritten into the file by the next save.
    function pick(key, raw, valid, fallback, current) {
        if (raw === undefined)
            return fallback
        if (valid(raw))
            return raw
        console.warn("qs config: invalid " + key + " '" + raw + "', keeping " + current)
        return current
    }

    // One DualSense's light settings, field by field like `pick`, falling back to what's in memory.
    function dualSenseEntry(address, raw, current) {
        const base = current || {}
        const field = (key, valid, fallback) => pick("dualsense." + address + "." + key, raw[key], valid, fallback,
                                                     base[key] === undefined ? fallback : base[key])
        return {
            on: field("on", oneOf(true, false), true),
            mode: field("mode", oneOf("solid", "breathe", "fade", "rainbow"), "solid"),
            color: field("color", value => typeof value === "string" && /^#[0-9a-f]{6}$/.test(value), "#0000ff"),
            brightness: field("brightness", within(0, 1), 0.5),
            speed: field("speed", oneOf("slow", "medium", "fast"), "medium")
        }
    }

    function apply(parsed) {
        const bar = parsed && parsed.bar ? parsed.bar : {}
        const clock = parsed && parsed.clock ? parsed.clock : {}
        const status = parsed && parsed.status ? parsed.status : {}
        const notifications = parsed && parsed.notifications ? parsed.notifications : {}
        const launcher = parsed && parsed.launcher ? parsed.launcher : {}
        const weather = parsed && parsed.weather ? parsed.weather : {}
        const theme = parsed && parsed.theme ? parsed.theme : {}
        const display = parsed && parsed.display ? parsed.display : {}
        const keyboard = parsed && parsed.keyboard ? parsed.keyboard : {}
        const flag = oneOf(true, false)
        document = parsed || {}
        themePalette = pick("theme.colors", theme.colors, oneOf("pens", "matugen"), "pens", themePalette)
        themeAppearance = pick("theme.appearance", theme.appearance, oneOf("dark", "light"), "dark", themeAppearance)
        doNotDisturb = pick("notifications.doNotDisturb", notifications.doNotDisturb, flag, false, doNotDisturb)
        weatherEnabled = pick("weather.enabled", weather.enabled, flag, true, weatherEnabled)
        weatherUnits = pick("weather.units", weather.units, oneOf("imperial", "metric"), "imperial", weatherUnits)
        weatherLocationMode = pick("weather.locationMode", weather.locationMode, oneOf("exact", "automatic"),
                                   "exact", weatherLocationMode)
        const spot = weather.location
        if (spot === undefined || spot === null) {
            weatherLocation = null
        } else if (!isFinite(spot.latitude) || !isFinite(spot.longitude)) {
            console.warn("qs config: invalid weather.location '" + JSON.stringify(spot) + "', keeping "
                         + (weatherLocation ? weatherLocation.name : "none"))
        } else if (!weatherLocation || weatherLocation.latitude !== spot.latitude
                   || weatherLocation.longitude !== spot.longitude || weatherLocation.name !== spot.name) {
            weatherLocation = { name: String(spot.name || ""), region: String(spot.region || ""),
                                latitude: Number(spot.latitude), longitude: Number(spot.longitude) }
        }
        weatherAlerts = pick("weather.alerts", weather.alerts, flag, true, weatherAlerts)
        batteryPercentage = pick("status.batteryPercentage", status.batteryPercentage, oneOf("always", "low"),
                                 "low", batteryPercentage)
        placement = pick("bar.placement", bar.placement, oneOf("top", "right", "bottom", "left"), "right", placement)
        shadow = pick("bar.shadow", bar.shadow, flag, true, shadow)
        scale = Math.round(pick("bar.scale", bar.scale, within(0.75, 2), 1, scale) * 20) / 20
        launcherView = pick("launcher.view", launcher.view, oneOf("list", "large", "small"), "large", launcherView)
        photosUrl = pick("launcher.photos", launcher.photos,
                         raw => typeof raw === "string" && /^(https?:\/\/[^\s\/]+)?$/.test(raw), "", photosUrl)
        const agenda = parsed && parsed.agenda ? parsed.agenda : {}
        agendaCalendar = pick("agenda.calendar", agenda.calendar,
                              raw => typeof raw === "string" && /^(https?:\/\/\S+)?$/.test(raw), "", agendaCalendar)
        agendaUser = pick("agenda.user", agenda.user, raw => typeof raw === "string" && /^[^\s:]*$/.test(raw), "",
                          agendaUser)
        agendaTracker = pick("agenda.tracker", agenda.tracker, raw => typeof raw === "string", "", agendaTracker)
        const nextLanes = pick("agenda.lanes", agenda.lanes,
                               raw => Array.isArray(raw) && raw.every(lane => typeof lane === "string"),
                               ["Doing", "Next"], agendaLanes)
        if (JSON.stringify(nextLanes) !== JSON.stringify(agendaLanes))
            agendaLanes = nextLanes
        use24Hour = pick("clock.hourCycle", clock.hourCycle, oneOf(12, 24), 24, use24Hour ? 24 : 12) === 24
        showPeriod = pick("clock.meridiem", clock.meridiem, oneOf("shown", "hidden"), "shown",
                          showPeriod ? "shown" : "hidden") === "shown"
        locale = pick("clock.locale", clock.locale, oneOf("en", "jp", "ja"), "en", locale) === "en" ? "en" : "jp"
        motion = pick("clock.motion", clock.motion, name => Theme.normalizeMotion(name) === name, "spring", motion)
        presentation = pick("clock.presentation", clock.presentation, oneOf("pill", "notch"), "pill", presentation)
        duration = Math.round(pick("clock.duration", clock.duration, within(50, 2000), 250, duration))
        springOvershoot = Math.round(pick("clock.springOvershoot", clock.springOvershoot, within(0, 4), 2,
                                          springOvershoot) * 10) / 10
        autoBrightness = pick("display.autoBrightness", display.autoBrightness, flag, false, autoBrightness)
        brightnessBias = Math.round(pick("display.brightnessBias", display.brightnessBias, within(-1, 1), 0,
                                         brightnessBias) * 100) / 100
        const ratesRaw = display.refreshRates && typeof display.refreshRates === "object" ? display.refreshRates : {}
        const nextRates = {}
        for (const name in ratesRaw) {
            const rate = pick("display.refreshRates." + name, ratesRaw[name], value => Number.isInteger(value) && value > 0,
                              undefined, refreshRates[name])
            if (rate !== undefined)
                nextRates[name] = rate
        }
        refreshRates = nextRates
        screenOffMinutes = pick("display.screenOff", display.screenOff, oneOf(5, 10, 15, 30, 60), 5, screenOffMinutes)
        keyboardBrightness = Math.round(pick("keyboard.brightness", keyboard.brightness, within(0, 1), 0.5,
                                             keyboardBrightness) * 100) / 100
        keyboardAdaptive = pick("keyboard.adaptive", keyboard.adaptive, flag, true, keyboardAdaptive)
        keyboardOffAfter = pick("keyboard.offAfter", keyboard.offAfter, oneOf(0, 5, 10, 30, 60, 300), 30,
                                keyboardOffAfter)
        const padsRaw = parsed && parsed.dualsense && typeof parsed.dualsense === "object" ? parsed.dualsense : {}
        const nextPads = {}
        for (const address in padsRaw) {
            if (padsRaw[address] && typeof padsRaw[address] === "object")
                nextPads[address] = dualSenseEntry(address, padsRaw[address], dualsense[address])
        }
        dualsense = nextPads
    }

    function toggleDoNotDisturb() {
        doNotDisturb = !doNotDisturb
        save()
    }

    function save() {
        if (!loaded)
            return
        const next = document || {}
        if (!next.bar)
            next.bar = {}
        if (!next.clock)
            next.clock = {}
        if (!next.status)
            next.status = {}
        if (!next.notifications)
            next.notifications = {}
        next.status.batteryPercentage = batteryPercentage
        next.notifications.doNotDisturb = doNotDisturb
        next.weather = {
            enabled: weatherEnabled,
            units: weatherUnits,
            locationMode: weatherLocationMode,
            location: weatherLocation,
            alerts: weatherAlerts
        }
        next.theme = Object.assign({}, next.theme, { colors: themePalette, appearance: themeAppearance })
        delete next.theme.style
        delete next.theme.ink
        next.bar.placement = placement
        next.bar.shadow = shadow
        next.bar.scale = scale
        next.launcher = Object.assign({}, next.launcher, { view: launcherView })
        next.clock.hourCycle = use24Hour ? 24 : 12
        next.clock.meridiem = showPeriod ? "shown" : "hidden"
        next.clock.locale = locale
        next.clock.motion = motion
        next.clock.presentation = presentation
        next.clock.duration = duration
        next.clock.springOvershoot = springOvershoot
        next.dualsense = dualsense
        next.display = Object.assign({}, next.display, {
            autoBrightness: autoBrightness,
            brightnessBias: brightnessBias,
            refreshRates: refreshRates,
            screenOff: screenOffMinutes
        })
        next.keyboard = Object.assign({}, next.keyboard, {
            brightness: keyboardBrightness,
            adaptive: keyboardAdaptive,
            offAfter: keyboardOffAfter
        })
        delete next.clock.presentationMotion
        document = next
        writer.setText(JSON.stringify(next, null, 2) + "\n")
    }

    FileView {
        id: reader
        path: root.path
        watchChanges: true
        printErrors: false
        onLoaded: {
            try {
                root.apply(JSON.parse(text()))
                root.loaded = true
            } catch (error) {
                console.log("qs config:", error)
            }
        }
        onFileChanged: reload()
    }

    FileView {
        id: writer
        path: root.path
        atomicWrites: true
        printErrors: false
    }
}
