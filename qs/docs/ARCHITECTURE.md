# Architecture

Everything below is read from the source tree as it is; nothing is planned behavior.
Prose (comments, docs, log messages, UI strings) is American English: "color", "center", "behavior".

## Process topology

These processes exist:

1. **`qs-shell`** — `quickshell -p share/qs/shell` (`nix/package.nix`). `qml/shell/shell.qml` is a
   `ShellRoot` with a `Variants { model: Quickshell.screens }` that instantiates one `ClockBar`
   (`PanelWindow`, `WlrLayer.Overlay`) per output, plus three `IpcHandler`s (`launcher`, `settings`,
   `status`). All state is QML singletons inside this one process; compositor services come from
   Quickshell's native modules (`Quickshell.Services.*`, `FileView`, `Socket`, `Process`).
2. **`qs-fan-helper`** (`fan-helper/`, root, systemd socket‑activated at `/run/qs-fan-helper.sock`). It drives
   hwmon PWM channels (`sysfs.rs`) and, given `--nvml`, NVIDIA GPU fans through the driver's NVML loaded at
   run time (`nvml.rs`, `gpu.rs`); `controller.rs` puts both behind one set of fans and one thermal guard.
3. **`qs-secret`** (`secure-helper/`, invoked as `qs-askpass` or `pinentry-qs`), a short‑lived client that
   connects to the shell's secure socket and exits.
4. **`qs-meter`** (`meter-helper/`), a stdin→stdout filter: raw s16 mono PCM in, `peak rms` lines out at
   a fixed cadence. The shell runs `pw-record … | qs-meter` per metered device, only while a meter is on
   screen (`Status/Meter`); closing the read end tears the pipeline down.
5. **`qs-lock`** — `quickshell -p share/qs/shell/lock.qml`, a user service that is always restarted: the lock
   screen and the idle timer. The same tree as the shell (`Common`, `Clock`, `Status`, `ClockConfig` read
   but never written), with nothing of the shell's running in it: no bar, no notifications, no network, no
   `IpcHandler`. A shell that restarts or crashes does not take the lock with it.
6. **`qs-greeter`** — `quickshell -p share/qs/shell/greeter.qml`: the login screen, which is the lock's face
   asked by greetd. It runs as the greeter's user in a compositor of its own that binds no keys, as layer
   surfaces on every screen, and ends once greetd has been told what session to start.

### Singletons (from each directory's `qmldir`)

**`Shell` (`qml/shell/`)**
- `ClockConfig` — the config file: reads, validates, owns every setting, and is the only writer.
- `LocationServices` — system-wide GeoClue switch via `systemctl start qs-location-on/off.service`.

**`Common`**
- `Theme` — colors, metrics, and the motion vocabulary (`normalizeMotion`, `durationFor`, `easingFor`).
- `I18n` — `tr()` keyed on `locale` (`en`/`jp`) so bindings retranslate live; `ja.js` holds strings.
- `FocusedOutput` — the output Niri has focused, for "open on this screen" shortcuts.

**`Control`**
- `FanControl` — client of the fan helper socket; holds the lease while fans are shown or manually set.
  `fastest`, the grid's summary, is the fastest measured fan, GPU included; a fan reported with rpm -1
  (nothing measures it) leaves it alone, and its row shows its percentage instead (`FanSource.speedText`).
- `FanSource` — fan RPM straight from sysfs when the helper isn't reporting them (hwmon only: no GPU fan
  of NVIDIA's is in sysfs).
- `DualSenseLights` — DualSense/DualSense Edge lightbars (`/sys/class/leds/inputN:rgb:indicator` under a
  `054C:0CE6`/`054C:0DF2` HID device, matched to the Bluetooth address by `/sys/class/input/inputN/uniq`, looked
  up only when a gamepad connects); paints each controller saved in `dualsense`, running its effect at 25 fps
  and easing every change over 400 ms, writing `multi_intensity` through one long-lived `sh` fed over stdin.
- `SystemSource` — the usage tiles' readings, sampled every 1.5 s while the grid shows: CPU, memory and disk
  use; the CPU's temperature (k10temp Tctl/Tdie, coretemp's package, found once); memory pressure (PSI
  `some avg10` from `/proc/pressure/memory`); and, where `nvidia-smi` exists, the card's use, temperature and
  draw (no X server needed). What a machine doesn't report stays NaN and its column or line isn't drawn
  (`hasPressure`, `hasCpuTemperature`, `hasGpu`). `UsageTile` takes the columns and the numbers apart
  (`readings`, `values`), so a new sample rolls the digits instead of rebuilding the tile. Hardware
  temperatures are in °C whatever `weather.units` says (Julian, 2026-12-15).
- `WiredSource` — NetworkManager global switch and default route via `nmcli`/`ip`.
- `RunningApps` — the user's apps and services for the control center's Running page, polled while it or
  the grid shows. One `sh` pass over `/proc` (builtins only) lists this user's processes with parent,
  session id and cgroup; `niri msg --json windows` and one `systemctl --user show` over the running services
  complete it (a service is listed only if its unit file is neither under `/etc` or the store nor a link
  the home configuration installed). Scoped
  processes are merged into apps by union: same scope (except the shell's own, which also holds what the
  launcher started before it used scopes), same session (except the one niri shares with everything it
  spawns), and parent to child. The group holding the shell is left out. X11 windows, which niri reports
  under xwayland-satellite's pid, are matched by app id. `Opener.start` (what `AppSearch.launch` uses)
  starts apps through `systemd-run --user --scope` in `app-qs-<escaped desktop id>-<random>.scope` so later
  groupings are exact. Each app also has its use (`usage`, kept apart from `apps` so a new reading rolls
  the row's digits instead of rebuilding the row): memory as PSS summed over its processes
  (`smaps_rollup`, so what a browser's processes share is counted once rather than in each, as RSS would;
  each read walks the process's page tables, about a second of kernel time for Brave and a few Electron
  apps together, so it is weighed every 15 s while shown, in a pass of its own); its run time from its
  earliest process's start (`stat` field 22 against `/proc/uptime`), in whole minutes; and its median CPU
  over the last hour, a share of the whole machine as the CPU ring is. The median needs the hour before
  the page opens, so a sampler runs from the shell's start: every 30 s one `sh` pass (builtins only, about
  20 ms of CPU) reads each of the user's processes' utime + stime and start. An interval holds what every
  process present at both ends used (a pid whose start moved is another process); intervals older than
  an hour, and dead pids, are dropped, and a pass that comes late (the machine slept) starts over. An
  app's median is over the intervals that began after it started, so its CPU is a dash until one has;
  processes that ended within the hour no longer count toward it.

**`Launcher`**
- `LauncherState` — open/closed and which output (`screenName`) the launcher is on.
- `AppSearch` — installed applications ranked against the query; launch counts bias ties.
- `FileSearch` — home-folder search through `fd`.
- `PhotoSearch` — an Immich library asked in plain words (`launcher.photos`): people named there narrow the
  search (`personIds`), the remaining words go to `/api/search/smart`, a name alone to `/api/search/metadata`.
  Every request is a `curl` that reads the API key from `photos.key` beside the config file
  (`--variable key@… --expand-header`), so the key is never in the shell's memory or on a command line.
- `Opener` — what a chosen file, folder or link is handed to: the desktop entry `xdg-mime` names for its
  type, started in a scope like any app (`start`), with two rules of its own. A file in an Obsidian vault
  (`~/.config/obsidian/obsidian.json`) that Obsidian shows without a plugin goes to Obsidian by
  `obsidian://open?path=`; a text file whose type has no default goes where `text/plain` goes, so every
  source file reaches the editor. Then `Common/AppWindows` goes to the window: niri gives the focus to
  nothing that asks for it, and a window rule may open a window on a workspace out of view, so the shell
  tells niri to focus the window that appears (asked for some six seconds), or the app's last used one
  when it took the request into a window it already had. A terminal app is always a new window.
  A clicked notification raises its app the same way (`NotificationRow.activate`).
- `FilePreview` — the pane beside the results: two `PreviewFace`s, one fading in over the other as the
  selection changes. A face is a stage of fixed size (image, a PDF's first page, the head of a text file,
  a photo's thumbnail under its larger rendition, an icon) over a title and at most five labelled facts,
  for every kind of result. Facts a file must be asked for (`stat`, `file`, `pdfinfo`, `wc`) are a dash
  until they arrive, so no row appears late.
- `Calculator` — arithmetic parser for typed expressions; never evaluates input as code.

**`Agenda`**
- `AgendaService` — what the open calendar lists with the month (`Agenda/EventsPane` under it,
  `Agenda/TasksPane` beside it), each part off until the config names it. Events (`agenda.calendar`,
  `agenda.user`): one CalDAV `calendar-query` REPORT
  for last month through the next twelve, asked with `expand` so the server works out the repeats and the
  shell reads no recurrence rule; asked at start, every ten minutes, and as the calendar opens if the last
  answer is over a minute old or failed. It is a `curl` that reads the password from `calendar.key` beside
  the config file (`--variable key@… --expand-user`). A time written in a named zone is turned into a
  moment by `date` (`TZ="…"`), since the QML engine knows no zones. Events are filed by day (`days`), which
  the month grid reads for its dots. Tasks (`agenda.tracker`, `agenda.lanes`): the issues of an Obsidian
  tracker folder, one note each in `<tracker>/Issues` with its properties between `---` lines. `tasks` are
  those whose `status` is one of the lanes, by `title`, in the lanes' order, then by `order`, then by the
  identifier's number; `done` are the others whose status is done, latest `completed` first (a moment, or
  a day alone, local time), then by number. A status is done when its type in Cairn's settings
  (`<vault>/.obsidian/plugins/cairn-tracker/data.json`, the vault being the nearest folder above the
  tracker with an `.obsidian`) is `completed`, so a canceled issue is not done; without the settings, or for
  a status they do not name, an issue with `completed` set is, as Cairn's FORMAT.md allows. A note with
  `deleted` set is skipped. One `sh` prints the five properties' lines of every note (`grep`) and then the
  settings, and `Agenda/issues.js` reads them line by line, values as text (no YAML is parsed); a long-lived
  `gio monitor` on the folder says when to read again, and the calendar opening does too (which is when a
  change to the settings alone is seen).

**`Settings`**
- `SettingsModel` — every setting's control, `get`/`set` against `ClockConfig`, shared by pages and launcher.
- `SettingsState` — `toggleRequested(screenName)` for Super+Comma on the focused output.

**`Notifications`**
- `NotificationService` — the session's only notification daemon; keeps each notification until it's
  dismissed, acted on, or closed by its app (nothing expires; the arrival peek is the center's own).

**`Secure`**
- `SecureInput` — serves `$XDG_RUNTIME_DIR/qs-secure.sock`, polkit agent flows, the prompt queue.
- `SecureRequest` — turns requester metadata plus `/proc` lineage into prompt text, icon, kind.

**`Status`**
- `Brightness` — reads/writes `/sys/class/backlight/*/brightness` through `FileView`; sysfs has no inotify, so
  it polls only while a slider shows it, and a key step reads the live value first. `chosen()` marks the
  user's own changes (keys, slider) apart from `follow()`, AutoBrightness's writes. Not `available` while the
  lid is shut (`Lid`): the control center then shows the Display tile, and AutoBrightness stops reading the
  sensor.
- `Lid` — logind's `LidClosed` (it announces changes), read once and then through `gdbus monitor`; `known`
  once logind has answered, which the backlight and the keyboard's light wait for.
- `AmbientLight` — the IIO light sensor (`in_illuminance_input`), read once a second while `watchers > 0` and
  smoothed in log space (`level` = `log10(1+lux)`); `sampled()` after each reading.
- `AutoBrightness` — while `display.autoBrightness` is on, follows `AmbientLight` and ramps the backlight to
  `0.06 + 0.22·level` plus `display.brightnessBias` (3% deadband). The brightness sliders go read-only
  (`SliderTile.adjustable`) meanwhile; a key step (`chosen()`) becomes the new bias instead of being
  overridden.
- `KeyboardBacklight` — sole writer of `/sys/class/leds/*kbd_backlight/brightness`. `present` says there is
  a light; `available` adds that the lid is open, and only then is the control offered. `wanted` is 0 with
  the lid shut, else `keyboard.brightness` while in use and 0 while `resting`: an `IdleWatch` (ext-idle-notify) at
  `keyboard.offAfter` that ignores inhibitors, or one at `display.screenOff` that honors them, as hypridle's
  listener does. `IdleWatch` is Quickshell's `IdleMonitor` re-armed whenever its wait changes, since the
  monitor keeps the timeout it was enabled with. With `keyboard.adaptive` it follows `AmbientLight` only
  while not resting: 0 once the room passes `log10(1+lux)` 2.2, lit again under 1.9, and scaled from all of
  the level there to half in the dark (5% deadband); `set()` in a bright room marks it `forced` until the
  room is dim. `shown` fades to `wanted` over 500 ms and each step is written; `set()`/`step()` land at once.
- `Displays` — `niri msg --json outputs`, reduced to one rate per whole hertz at each output's current size;
  sets modes with `niri msg output <name> mode WxH@R` and re-applies `display.refreshRates` on start, config
  load and screen changes, asking each saved rate at most once per change so a refused mode can't loop.
- `Idle` — whether the session has `qs-lock` (`QS_LOCK=1`, from Home Manager's `programs.qs.lock`); the
  screen-off setting is hidden without it, and the keyboard backlight rests with the screen only with it.
- `Session` — logind's view of the session's lock, one `gdbus monitor` per process: `locked` is
  `LockedHint`, which niri keeps (true once a lock holds, and still true after the lock program has died);
  `lockRequested` is logind's `Lock` signal (`loginctl lock-session`). The bar leaves and arrives by
  `locked`; `qs-lock` locks on `lockRequested` and, started into a locked session, takes the lock over.
- `Media` — selects the active MPRIS player and emits `mediaEvent`.
- `Meter` — live output/input signal (dB-scaled peak, 60 dB range) via `pw-record | qs-meter` taps that
  run while `watchers > 0`; `inputInUse` is true when a program other than the taps or a filter chain
  (`node.link-group`) is capturing. Taps are named `qs-meter` so they can exclude themselves. A device that
  `Audible` says nothing can be heard through is not tapped.
- `Audible` — the audio devices, outputs and inputs, nothing can be heard through, judged from one `pw-dump`
  (asked again when PipeWire's nodes or links change, or the lid), recording nothing: a port that reports
  nothing plugged in (`available: no`, from the active `Route`, else `EnumRoute`, since an empty jack is
  never made active; the MacBook's headphone sink with no headphones); with the lid shut, an input on an
  internal card's port without a jack (`available: unknown`), as Apple disconnects the built-in microphone
  in hardware then; and a filter chain whose other half (the source's capture stream, the sink's playback
  stream) reaches only such devices, or targets a node that doesn't exist. The audio pages leave them out
  ("No input can be heard" / "No output can be heard" when that is all there is); while the default device
  is one, its fader is read-only, with a struck glyph and no level.

**`Weather`**
- `WeatherService` — NWS points/stations/forecast/alerts, Open‑Meteo daily and air quality, GeoClue `where-am-i`.
- `WeatherAlerts` — converts alerts and imminent precipitation into shell notifications; remembers sent keys.

**`Lock`** (no singletons; instantiated by `lock.qml` in the `qs-lock` process)
- `LockContext` — the entry shared by every screen, checked by its `checker`: `PamCheck` (PAM service
  `qs-lock` through `PamContext`) for the lock, `GreetdCheck` (a greetd login through Quickshell's `Greetd`,
  which starts the session once the password is accepted) for the login screen. The entry leaves the field
  when submitted and is handed to the checker once. An entry submitted during a check is queued. From the fifth refusal in a row each further one must be waited out (10 s
  doubling to five minutes); only a right password clears the count.
- `LockSurface` — one screen's face, a poster drawn in units of a 960th of the screen's height: the wallpaper
  printed dark in two of the theme's inks (`duotone.frag`), the time at the left of a 1040-unit band in the middle of the screen as panes of frosted
  glass (`pane.frag`, over that part of the wallpaper only) with the date over it, and at the band's right,
  with its last line on the minutes' line, a greeting by the hour, the entry and whose session it is.
  Nothing has a box; a soft shadow of the page color keeps the writing readable. The lock has one look:
  its process sets `Theme.nightOnly`, so it is in the Night inks whatever `theme.appearance` says.
- `LockClock` — the time on `Clock/DigitTicker`s at display size (outlines, a slower roll): the hour over
  the minutes, in the bar's inks: all `textPrimary`, an hour's leading zero `textSecondary`.
- `duotone.frag`, `pane.frag` — the two fragment shaders, baked to `.qsb` by `nix/package.nix` (`qsb` from
  qtshadertools) and by `tools/lock-preview.sh`. The glass is flat: only a few pixels at a numeral's edge
  lean, which bends what shows through, lights the side toward the top left a little and darkens the other.
  Its outline is a slightly blurred copy of the numeral cut at half, which rounds the corners.
- The face comes up whole in one short fade. `lock.qml` keeps the wallpaper decoded per screen, exactly as
  the face asks for it (same width, same `fillMode`), so Qt hands a new lock its picture in its first frame.
- `LockIdle` — `IdleWatch`es: lock and monitors off at `display.screenOff`, `systemctl suspend` ten minutes
  later when a laptop battery exists (not with the lid closed on external power), monitors off after a
  minute while locked. logind `idle` block inhibitors are asked for when the time is up and every minute
  after.

## State ownership

| State | Owner | Persistence |
| --- | --- | --- |
| All user settings | `ClockConfig` | `$QS_CONFIG_FILE` / `~/.config/qs/config.json`; read with `FileView { watchChanges: true }`, written with `FileView { atomicWrites: true }` from `save()` |
| Per-screen panel state (calendar, control center, notes, weather open) | each `ClockBar` instance | none |
| Launcher open + screen | `LauncherState` | none |
| Launcher app usage counts | `AppSearch` | `$XDG_CACHE_HOME/qs-launcher.json` (else `~/.cache/`) |
| File preview renders | `PreviewFace` | `$XDG_RUNTIME_DIR/qs-preview/<md5>.png` (else `/tmp`) |
| Photo thumbnails and previews | `PhotoSearch` | `$XDG_RUNTIME_DIR/qs-photos/<asset id>.webp`/`.jpg` (else `/tmp`); cleared at logout |
| Weather alert "already notified" keys | `WeatherAlerts` | `$XDG_CACHE_HOME/qs-weather-alerts.json`, atomic writes |
| The calendar's events as last answered | `AgendaService` | `$XDG_CACHE_HOME/qs-agenda.json`, atomic writes; shown until the server answers again, so a server that is asleep empties nothing |
| Fan lease / manual set | `FanControl` ↔ helper | none; the helper's own state dies with the connection |
| Location on/off | NixOS oneshots | `/var/lib/qs/location-off` marker, read by `LocationServices` |

Config write path: a Settings control calls its `set` → assigns a `ClockConfig` property → `ClockConfig.save()`
serializes the whole document (preserving unknown keys it read) and writes atomically. `apply()` runs on every
file change; a value failing validation logs `qs config: invalid <key>` and keeps the in-memory value, so a
hand‑typed mistake is never rewritten into the file. `Theme.motionDuration`, `Theme.springOvershoot`,
`Theme.palette`/`dark`, and `I18n.locale` mirror `ClockConfig` so `Common` never imports the shell module.

## Design language

One language, the notebook: a ruled instrument, a page with gauges on it. Two pages — Night (black) and
Paper (`paper`, ePaper-like) — written in pens. Every component is built from the shared parts below, so a
panel never mixes idioms. Principles kept from the platform HIGs: one primary reading per panel, content
over chrome, every state visible (hover, press, focus, on), and three sizes for what is pressed: a tile
`Theme.rowHeight` (44), any other row `Theme.listRowHeight` (40), a small button `Theme.buttonSize` (26).
These are logical pixels, so the smallest clears the 24 that WCAG 2.2 asks of a pointer target. The
calendar's header line grows from the date's height to a button's as the calendar opens
(`ClockWidget.headerH`), so its month arrows are drawn whole.

### Color

- **By function.** Each color has one job. Readings `textPrimary`; labels, captions and functions
  `textSecondary`; `today` for the one active/armed state per surface (an "on" knob, today's date, a chosen
  option's underline, a mic being listened to) with `todayInk` for content on it; `danger`/`dangerMark` only
  for destructive or warning states; `charging` for charging and good air. Never color for decoration.
- **Black and white on purpose.** The shell is meant to be plain so that it does not take attention: no
  hue for the active state (`today` is the pencil), none for decoration, and a hue only where something has
  to be noticed (`danger`, `charging`). Visual interest comes from form, motion and material (the lock's
  glass), not from color. Julian's rule, 2026-12-12; the wallpaper is black and white for the same reason.
- **Palettes** (`theme.colors`) fill those functions. `pens` is the shell's own: Uni-ball Signo's colored
  blacks, lightened for Night — Bordeaux is `danger`, Green Black is `charging` — with graphite and pencil
  for the writing; the pencil is also `today`. `matugen` fills the same slots from roles generated from the wallpaper
  (`Common/Matugen`: primary → `today`, error → `danger`, tertiary → `charging`, surface/on-surface → the
  page and its writing), regenerated each time it's chosen and cached in `$XDG_CACHE_HOME/qs-matugen.json`;
  until a scheme exists the pens stand in. Another engine is a new set in `Theme` filling the same slots.
- **Light and dark.** `theme.appearance` flips every slot; nothing assumes a black surface (overlays are
  `lift`/`press`, never literal white).

### Rules

- **Tokens, not literals.** Colors come only from `Theme`'s semantic slots (`surface`, `textPrimary`/
  `textSecondary`, `rule`/`stroke`/`edge`, `track`, `statusTrack`/`statusDim`, `lift`/`press`/`clear`,
  `today`/`todayInk`/`todayDim`, `danger`/`dangerMark`/`dangerInk`, `charging`, `aqi*`); faces from
  `fontFamily`/`latinFontFamily`/`fontWeightStrong`; shape from
  `radius` (housings), `radiusInput` (rows, fields, hover boxes), `knobSize`, `rowHeight`, `tileGap`; lines
  from `line`/`lineStrong` (a 0.38 pen's line and a fader's track); sizes via `Theme.px`.
- **Shared parts.** `Common/SectionHeader`, `Common/Rule`, `Common/Field`, `Common/Note` (what an empty
  list says), `Common/PanelTitle` (the name in a panel's header row), `Common/KeyCaps` (a key binding, a cap per key;
  the bindings themselves are read from niri's configuration by `Status/Shortcuts`, never copied), `Status/Knob`, `Control/Tile`/
  `ToggleTile`/`SliderTile`/`ListRow`, `Settings/Options`/`Stepper`/`Toggle`. The three panels share one
  header: `diameter` tall, `panelHeaderInset` inside the gutter, `panelHeaderGap` above the content, and
  one content width (`Theme.px(298)`).
- **One button.** `Common/HoverButton` is every button that is not a tile or a row: its content on a box
  that lifts under the pointer, deepens when pressed and outlines on focus; Return, Enter and Space press
  it. `on` fills it like a lit knob, `outlined` rings it like an unlit one, `round` makes it a disc.
  `Clock/BackButton`, `SettingsButton`, `MonthArrow` and `PanelCloseButton` are that button with their
  content; so are a row's actions, a notification's actions and its clear mark, "Clear all", the
  launcher's view switches, a stepper's ends, a found place, and the prompt's submit.
- **One housing.** `Common/PanelHousing` is what the control center, the notifications and the weather
  are built on: an *anchor* resting in the bar that grows into a panel and folds back. A panel supplies
  what the anchor shows (`anchor:`), the panel itself (its children), their sizes (`anchorWidth`,
  `panelWidth`, `panelHeight`) and whether it sits `beforeClock`. The housing owns `opened`,
  `openProgress`, `hoverProgress`, `presence`, `open()`/`close()`/`toggle()`, the corner radii and their
  squaring while fusing (`attach`), the hover growth, and lending to the notch: `docked` with
  `anchorSlot`/`bodySlot` puts the anchor and the panel in the clock's housing (`lent`), where the anchor
  itself shows the X (`closeInAnchor`). `anchorRight`/`anchorBottom` say which corner of the open panel
  the anchor holds. A panel hooks in with `onOpening`/`onClosing`/`onFolded`, `canOpen`, `hoverable`,
  `present` and, for a second way of showing (the notification peek), `showing` and `aimOpen()`.
- **A panel's contents do not rearrange.** The control center's header reads the same on every edge and
  in both housings: where you are at the left (battery, or Back and the page's name), the actions at the
  right in one order (Do Not Disturb, Power, Settings). Only the close action follows the anchor, on
  every page; the end it lands on starts one slot further in (`header.leftReach`/`rightReach`).
- **The X means one thing.** It closes a panel you opened, and it sits where you clicked to open it. What
  arrives by itself (a notification peeking out of its badge) has no X: it leaves by itself. Clearing a
  notification is a different act with its own mark (`check`, in `NotificationRow`), the same in the open
  list and on a peeking card.
- **Every list scrolls the same way.** `Common/WheelScroll` inside the Flickable (it is what
  `Control/MomentumFlickable` and the launcher's grid use). A mouse wheel moves `Theme.px(120)` per notch,
  glided; a touchpad moves with the fingers and coasts when they lift. The two are told apart by the
  event's scroll phase: Qt on Wayland reports a wheel notch with a 15-pixel delta as well, so the pixel
  delta alone cannot tell them apart, and a wheel taken for fingers crawls. Positions are counted from
  the view's `originY`, which a grid moves when it is laid out again around what it shows. An edge with
  more beyond it fades over `Theme.scrollFade` (the view is drawn through a mask while it can scroll);
  at either end of the list that edge is whole.
- **A control-center page is one declaration.** `Control/ControlPage { panel; name; title; <content> }`
  inside `ControlCenter`: it shows while `page` is its `name`, and the panel reads its height and header
  title from whichever page is showing (`currentPage`). Adding a page is that block plus a tile that sets
  `page`; there is no table of pages to keep in step.
- **Page, not cards.** Groups are separated by `Rule`s; side-by-side cells by a vertical rule. No filled
  containers. Rows take `lift`/`press` and a `line` outline in `today` on focus.
- **Knob, then row.** Every actionable row starts with a `Status/Knob`: clicking it acts at once (mute,
  disable Wi‑Fi, flip a fan to manual); clicking the rest of the row goes deeper. Off an unfilled `stroke`
  circle, on a `today` disc.
- **On/off is a `Toggle`.** A state that is only on or off, with nothing deeper to open, is a `Settings/Toggle`
  row (title on a rule, switch at the end; the whole row flips it), never a two-choice `Options` row or a
  knob without a page. Settings declare these as `kind: "toggle"` with a bool `get`/`set`.
- **Faders are rulers** (`lineStrong` track, quarter ticks, no thumb) and run to the digits: a fader with no
  page to open gives the chevron's column back. **Scales are graph paper** (gridlines
  at round values, spans with end ticks, the current value a short tick); **fields are written on a line**
  (`Field` underline, `today` on focus). AQI bands appear as a marker, never a gradient.
- **Reel digits.** Any number that can change is a `Clock/TickerNumber`, so values roll the way the time
  does. Digits set in `latinFontFamily`, so a locale switch doesn't resize numbers. On a panel they are drawn
  with FreeType at their size (`Theme.readingRender`: Qt's distance-field glyphs left IBM Plex's 4 dim and
  blurred at a label's size); in the notch, whose zoom only distance fields survive, and in the bar's circles,
  which zoom on hover, they stay distance fields. A reading not known yet
  is a dash on the same reel, so it rolls in when it arrives: the weather circle is there from the start
  whenever a place is set (`WeatherService.expected`), and opens once it has a reading.
- **The month and its agenda.** The open calendar is a month. A calendar's events go under it, in its
  own column: an "Events" caption that names the chosen day, then that day's events. A day with events
  carries a dot. With a calendar or a tracker a day is a `HoverButton` (not a Tab stop: the arrow keys turn
  months): the chosen day wears a ring, today keeps its ink. A tracker's issues go in a second column
  beside the month across a vertical rule, headed "Tasks" on the month header's line and rule; along a side
  bar the month keeps the side next to the time, under a top or bottom bar the tasks are to its right.
  There each lane with issues has its status's name as a `SectionHeader`, then come the issues done on the
  chosen day under "Done today" or "Done" and the day, or a `Note` when none was; picking a day scrolls
  the column to that list. The panel is as tall as the taller column asks, up to `ClockWidget.agendaLimit`,
  past which that column scrolls; the month never moves. Events lead with their time, tasks with an open
  circle, filled and in `textSecondary` once done; neither is pressed, so neither is a row. Without an
  agenda the calendar is drawn as it always was.
- **Tasks move as the tracker changes.** `Agenda/TasksPane` keeps its rows in a `ListModel` by key (the
  issue's note name), so a reading that changes nothing moves nothing. A row that arrives grows and fades
  in, one that leaves fades out and collapses, and one that changes place (an issue done, from its lane to
  the done list, its circle filling) is laid out at once and drawn from where it stood, easing into place.
  What the calendar opens on, and a newly picked day, arrive whole; the picked day's done list fades in.
  The column tells the clock the height it will have at rest, so the panel moves once per change.
- **Ring readouts.** A live 0..1 reading (meter, usage, battery) may ring its glyph (`Status/StatusArc`);
  never the setpoint its own slider already shows.
- **Drawn glyphs.** Icons are `StatusGlyph` stroke paths (Lucide), never an icon font.
- **Type.** IBM Plex; sentence-case captions on their rule.

## Motion system

- `clock.motion` is one of `spring | easeIn | linear | easeOut | none` (`Theme.normalizeMotion`, unknown → `spring`).
- `Theme.durationFor(motion)` is `0` for `none`, else `Theme.motionDuration` (`clock.duration`).
  `Theme.easingFor(motion)` maps to `Easing.OutBack` (spring), `InCubic`, `Linear`, `OutCubic`.
- **Two kinds of motion, one setting.** What moves (a size, a position) takes the chosen curve, overshoot
  included: `Theme.easingFor`, written as `Move { motion }` in a `Behavior`. What must not pass its target
  (a color, an opacity, a level) takes the same curve with a spring settling instead of overshooting:
  `Theme.settleFor`, written as `Settle { motion }`. Both accept `factor`, a share of the duration; hover
  and press layers pass `Theme.hoverFade`. No site names an easing constant or a duration in milliseconds.
- `Common/Tween.qml` is a `NumberAnimation` with `aim(next)`: snaps when motion is `none`, ignores aims at
  the resting value, and restarts from the current value otherwise. Panels drive progress reals
  (`openProgress`, `hoverProgress`, `presenceP`, `notchAmount`, …) with Tweens rather than `Behavior`s;
  every bar trigger grows by `Theme.hoverZoom` under the pointer through one.
- Left as fixed shapes on purpose, with durations still scaled by the setting: the cross-fade between two
  glyphs or digits (`InOutQuad`), and the refusal shake of the password prompt and of the lock screen. A busy pulse beats at
  `Theme.pulseBeat`, a rhythm rather than a transition. The keyboard backlight's fade is hardware, not UI.
- `Neck.qml` is the surface strip between adjacent bar circles: its cross thickness follows `release`
  (a water‑drop neck letting a circle go as it opens) and `join` (pill→notch fusion), both smoothstepped.

## Panel coordination (`ClockBar.qml`)

- One bar per screen; `calendarOpen | controlsOpen | notesOpen | weatherOpen` → `anyOpen`.
- The bar arrives from its edge (`arrival`, a `Tween` moving the whole scene) when the shell starts and when
  the session is unlocked, and waits beyond the edge while `Session.locked`. The notch arrives without
  overshoot, since it must stay on its edge; the pill keeps the spring.
- `closeExcept(kept)` closes every other panel; the `on*OpenChanged` handlers call it so opening one closes
  the rest. `closePanels()` = `closeExcept(null)`; `closeAll()` also closes the launcher.
- The secure prompt (`secureShown`, first screen only) and the launcher (`launcherShown`, on
  `LauncherState.screenName`) *cover* the bar: `coverFade` dims everything under them and opening either
  closes the panels.
- `WlrLayershell.keyboardFocus` is `Exclusive` while `anyOpen || covered`, else `None`, so only one
  keyboard grab exists per screen.
- `exclusiveZone` is non‑zero only for the `notch` housing while it is not moving.
- Dismiss window: a second full‑screen, transparent `PanelWindow` (`WlrLayer.Top`, no keyboard focus) is
  mapped `2 × Theme.motionDuration` after something opens (`dismissReady`) and only while no panel has the
  pointer down; any click on it calls `closeAll()`. It is unmapped as soon as closing starts so the
  compositor doesn't blend a screen‑sized layer during the animation.
- Switching `clock.presentation` while the control center is open folds the panel first, moves the housing,
  then reopens the same page (`reopenPage`).

## Trust boundaries

**Secure socket** (`SecureInput`, `$QS_SECURE_SOCKET` or `$XDG_RUNTIME_DIR/qs-secure.sock`). Any process
running as the same uid can connect and request a prompt. The client sends `pid`; the shell reads that
process's lineage itself via a `/proc` probe (`SecureInput.readLineage` → `SecureRequest.parseLineage`) and
builds title/icon from that, never from client‑supplied names beyond the prompt text. A missing or bogus pid
yields a generic title. Repeated requests from the same pid within 15 s are shown as "Wrong password". This
is **same‑user trust**, not a privilege boundary: a malicious same‑uid process can already read the user's
files and could spoof a prompt. Over SSH the helper refuses to use the graphical prompt.

**Fan socket**. `/run/qs-fan-helper.sock` is `root:qs-fans 0660`; group membership is the whole
authorization. The helper never trusts the client beyond that: the request schema is `status | set | auto |
release` (`deny_unknown_fields`), at most 8 clients and 4 KiB per request, one lease holder at a time, the
policy (discovery defaults or an explicit device/channel allowlist with `minimumPercent`) comes from
root‑owned `/etc/qs/fan-policy.json`, and a 200 ms watchdog revokes manual control on lease expiry,
disconnect, or a thermal sensor at `criticalCelsius`. "Auto" is the `pwmN_enable` value the firmware had
before the helper first touched a channel, remembered in `/run/qs-fan-helper/baseline.json`
(`RuntimeDirectoryPreserve`) so `ExecStopPost --restore` after a crash can put it back. For a GPU fan it
is the driver's own curve (`nvmlDeviceSetDefaultFanSpeed_v2`), which needs nothing remembered; each GPU's
temperature guards with the hwmon sensors (critical at `criticalCelsius` or the GPU's slowdown
temperature, whichever is lower), and a critical reading anywhere returns every fan to auto. The service
runs under a strict systemd sandbox with an empty capability set, except that with NVIDIA fans
(`fanControl.nvidia.enable`) it keeps `CAP_SYS_ADMIN` and may open the driver's device nodes
(`DeviceAllow = char-nvidia`): the driver refuses a fan command from a caller not holding that capability
at the moment of the call. The helper keeps it permitted but not effective, and raises it on the calling
thread only around `nvmlDeviceSetFanSpeed_v2`/`SetDefaultFanSpeed_v2` (capabilities are per thread).

**Backlights and lightbars**. The NixOS udev rules `chgrp video` + `chmod g+w` on
`/sys/class/backlight/*/brightness` and `/sys/class/leds/*kbd_backlight/brightness`, and `chgrp users` +
`chmod g+w` on hid-playstation's `inputN:rgb:indicator/multi_intensity`, let the shell write them directly; no
helper is involved.

**Location**. `LocationServices` can only `systemctl start qs-location-on/off.service`; the polkit rule in
`nixos-module.nix` allows exactly those two units for a local, active session.

**Lock screen**. The compositor holds the lock (ext-session-lock-v1), not `qs-lock`: niri unlocks only on
the lock client's own request, keeps the session locked and blank if the client dies, and lets a new
client take a dead one's place, which is what a restarted `qs-lock` does on finding `LockedHint` set.
Killing or stopping `qs-lock` therefore never opens the session. The only path to that request is a PAM
success in `LockContext`; the process has no `IpcHandler`, and logind's `Unlock` signal is ignored. Every
seat keyboard types into the entry (a hardware key that types the password is a USB keyboard); nothing
deauthorizes USB devices while locked. The entry is a JS string: it cannot be wiped, so it is dropped as
early as possible and the service allows no core dumps. Same-uid processes are trusted, as everywhere in
the shell: one could already read the session's files or ask niri to quit.

**Calendar**. The agenda reads a calendar with whatever login `agenda.user` and `calendar.key` give it
and only ever sends a REPORT, so a read-only login is enough and is what it should be given. Event text
is drawn as plain text, never interpreted.

## Checking a change that should not change the look

`tools/paint-check.sh <old> <new>` takes two built shells (`nix build --no-link --print-out-paths .#qs`)
and compares what each would paint: every text, mark, picture and filled or outlined box, with its place,
size, opacity and corner radii. It runs off screen, beside the running shell, on a copy of the config.

- It walks the control center, notifications and weather on all four edges, as a pill and lent to the
  notch, through: closed, half arrived, pointer over it, fusing into the notch, 40% open, open, and three
  control-center pages; plus the launcher and the password prompt. Progress values are set directly, so a
  part-way state is a frame of the animation.
- Side by side in one process the two builds share live readings, so that half is exact. The launcher and
  the prompt take the keyboard and disturb each other, so each build is also run alone and the two
  listings compared; there a reading that changed between the runs (a count, a percentage) can show as
  one differing line.
- It does not see color changes inside pictures, the clock and its calendar, or a notification peeking
  out; those still need eyes.

## Known limitations

- Weather is **US‑only**: conditions, hourly/daily forecast and alerts come from `api.weather.gov`;
  Open‑Meteo supplies only the 10‑day outlook, sunrise/sunset and air quality; the location picker
  geocodes with `countryCode=US`. This is a stated scope, not a bug.
- The secure prompt is same‑uid trust (above). Neither socket uses `SO_PEERCRED`: the fan helper relies on
  filesystem group permissions and the shell relies on the client‑supplied `pid` plus `/proc`.
- Secrets are prompted on `Quickshell.screens[0]` only.
- Discovery guards manual control only with sensors from a fixed driver list (`k10temp`, `coretemp`,
  `zenpower`, `cpu_thermal`, `soc_thermal`, `amdgpu`); a host with none of them has read-only hwmon fans
  unless `fanControl.devices` names its sensors explicitly (its NVIDIA GPU fans, guarded by the GPU's own
  temperature, are still offered).
- The helper returns every NVIDIA GPU fan to the driver's curve when it starts, so a manual GPU fan speed
  another tool set before it is undone.
- The config file is reloaded on every change but a parse error leaves the previous document in place and
  logs `qs config: <error>`.
- The agenda knows events from the first of last month to thirteen months on; months outside that show
  no dots. An event in a zone the system's `date` does not know is read as local time. Tasks (`VTODO`)
  in the calendar are not listed.

## Decisions

- **No Rust user daemon.** Quickshell native modules cover what it was for (`Quickshell.Services.*`:
  Networking, Bluetooth, Pipewire, UPower, Notifications, Polkit; `FileView` atomic writes). Only two
  out‑of‑process pieces exist: `fan-helper` (root, group `qs-fans` socket at `/run/qs-fan-helper.sock`,
  lease = open socket) and `secure-helper` (askpass/pinentry client of the shell's
  `$XDG_RUNTIME_DIR/qs-secure.sock`). The shell (`ClockConfig.qml`) is the sole config writer; invalid
  values are warned and kept in memory, never persisted.
- **Weather is NWS‑first (US only)** with Open‑Meteo for the 10‑day outlook and air quality; a stated
  limitation, not a bug.
- **Do Not Disturb exists** and means: no peek card, no badge; notifications still queue. Arrival feedback
  = the circle plus a 5 s peek card (`NotificationCenter.peekDwell`).
- **Secure prompt trust boundary:** any same‑uid process may connect to the secure socket; the shell
  derives the requester's process lineage itself from the `pid` the client sends via `/proc`; it never
  trusts client‑supplied titles beyond the prompt text. This is same‑user trust, not a privilege boundary.
