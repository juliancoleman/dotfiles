# qs

A Quickshell desktop shell for Niri. One bar per screen holds a clock that opens into a calendar, a status
circle that opens into a control center (Wi‑Fi, Bluetooth, audio, power, fans, running apps, settings), a notification
circle, a weather circle, an application/file/calculator launcher, and a secure prompt that answers sudo,
ssh, git, gpg and polkit requests. It is QML running inside Quickshell plus two small Rust helpers; there is
no user daemon.

## Requirements

- Wayland with the [Niri](https://github.com/YaLTeR/niri) compositor (the shell uses `niri` on `PATH` and
  the Niri keybinds below).
- [Quickshell](https://quickshell.outfoxxed.me/) 0.3.x (the Home Manager module installs `pkgs.quickshell`).
- NixOS + Home Manager for the packaged install. The `qs-shell` wrapper also expects `curl`, `fd`, `file`,
  `nmcli`, `pdftoppm`, `pdfinfo`, `wl-copy`, `systemctl`, `xdg-open`, `xdg-mime`, `matugen` on `PATH`;
  `nix/package.nix` provides them. Terminal apps and text files open in `ghostty`.

## Install (flake)

`flake.nix` exposes, for `aarch64-linux` and `x86_64-linux`:

| Output | Content |
| --- | --- |
| `packages.<system>.default`, `packages.<system>.qs` | `qs-shell` wrapper around `quickshell -p share/qs/shell` plus `share/qs/config/default.json` |
| `packages.<system>.fan-helper` | `qs-fan-helper` (root fan control helper) |
| `packages.<system>.secure-helper` | `qs-secret` with `qs-askpass` and `pinentry-qs` symlinks |
| `packages.<system>.meter-helper` | `qs-meter` (PCM → peak/RMS filter behind the live level rings; on `qs-shell`'s PATH with `pw-record`) |
| `nixosModules.default` / `nixosModules.qs` | `services.qs.*` |
| `homeManagerModules.default` / `homeManagerModules.qs` | `programs.qs.*` |

```nix
inputs.qs.url = "github:<you>/qs";            # the author's dotfiles use `path:../qs`
# nixosConfigurations.<host>.modules:
qs.nixosModules.default
{ services.qs = { enable = true; wallpaper = ./wallpaper.jpg; }; }
# home-manager.users.<you>:
{ imports = [ qs.homeManagerModules.default ]; programs.qs.enable = true; }
```

### `services.qs` (NixOS, `nix/nixos-module.nix`)

| Option | Type | Default |
| --- | --- | --- |
| `enable` | bool | `false` |
| `package` | package | `self.packages.<system>.default` |
| `wallpaper` | nullOr path | `null` — exposed at `/etc/qs/wallpaper` |
| `locationServices.enable` | bool | `false` — GeoClue + `qs-location-on`/`qs-location-off` oneshots, polkit rule, `where-am-i` |
| `lock.enable` | bool | `false` — PAM service `qs-lock` and `qs-lock-before-sleep.service` (locks every session before `sleep.target`), for Home Manager's `programs.qs.lock` |
| `greeter.enable` | bool | `false` — the login screen (`qs-greeter`: the lock screen's face, password checked by greetd) as `services.qs.greeter.program`, to be spawned in a compositor that is greetd's default session; plus `qs-greeter-look`, which copies the user's clock and theme settings to `/var/lib/qs-greeter/config.json` for it |
| `greeter.user` | str | the user it logs in (no picker) |
| `greeter.session` | list of str | the command greetd starts after the password is accepted |
| `greeter.sessionEnvironment` | list of str | `[ "XDG_SESSION_TYPE=wayland" ]` |
| `fanControl.enable` | bool | `false` |
| `fanControl.package` | package | `self.packages.<system>.fan-helper` |
| `fanControl.users` | listOf str | `[ ]` — added to group `qs-fans` |
| `fanControl.leaseSeconds` | ints.between 2 30 | `5` |
| `fanControl.renewalSeconds` | ints.positive | `2` (asserted `< leaseSeconds`) |
| `fanControl.defaultMinimumPercent` | ints.between 0 100 | `0` — floor for discovered fans |
| `fanControl.thermal.warningCelsius` / `.criticalCelsius` | number | `85` / `95` (asserted warning < critical) |
| `fanControl.devices` | listOf device | `[ ]` — empty means discover |
| `fanControl.nvidia.enable` | bool | `true` when `services.xserver.videoDrivers` has `"nvidia"` — NVIDIA GPU fans through NVML (see *Fan control*) |
| `fanControl.nvidia.library` | path | `"${config.hardware.nvidia.package}/lib/libnvidia-ml.so.1"` |

With `devices = [ ]` the helper discovers the hardware itself (see *Fan control*). Each explicit
`fanControl.devices.*` entry instead names `identity` (the hwmon `name`), `channels` (non-empty list of
`{ name: str; channel: 1–16; minimumPercent: 0–100 }`), `thermalSensors` (non-empty list of
`{ identity: str; input: 1–64; warningCelsius: number; criticalCelsius: number }`, warning asserted below
critical). The module also enables `services.upower` and adds udev rules making
`/sys/class/backlight/*/brightness` and the keyboard backlight (`/sys/class/leds/*kbd_backlight/brightness`)
group‑writable by `video`, and DualSense/DualSense Edge lightbars
(`/sys/class/leds/input*:rgb:indicator/multi_intensity`) group‑writable by `users`. The rules run when a
device is added, so a newly switched system needs a reboot (or `udevadm trigger --action=add`) to pick them up.

### `programs.qs` (Home Manager, `nix/home-manager-module.nix`)

| Option | Type | Default |
| --- | --- | --- |
| `enable` | bool | `false` |
| `package` | package | `self.packages.<system>.default` |
| `wallpaper` | nullOr (path or absolute str) | `null` — `qs-wallpaper` user service (swaybg) omitted when null |
| `wallpaperMode` | enum stretch/fit/fill/center/tile | `"fill"` |
| `secureInput.enable` | bool | `true` |
| `secureInput.package` | package | `self.packages.<system>.secure-helper` |
| `secureInput.sudo` | bool | `true` — `SUDO_ASKPASS=qs-askpass`, shell alias `sudo = "sudo -A"` |
| `secureInput.ssh` | bool | `true` — `SSH_ASKPASS=qs-askpass`, `SSH_ASKPASS_REQUIRE=prefer` |
| `secureInput.gpg` | bool | `config.services.gpg-agent.enable` — `services.gpg-agent.pinentry.package` |
| `lock.enable` | bool | `false` — `qs-lock` user service: the lock screen and idle timer (see below) |
| `paths.configFile` | absolute str | `${xdg.configHome}/qs/config.json` |

Enabling installs the package, `quickshell`, `swaybg`, `ibm-plex`, `plemoljp-nf`; defines the `qs-shell`
user service (`PartOf graphical-session.target`, not enabled — niri's `spawn-at-startup` launches the shell;
`QS_CONFIG_FILE` set, and `QS_WALLPAPER` when `wallpaper`
is set — the `matugen` palette generates its colors from it, falling back to `/etc/qs/wallpaper`); exports
`QS_CONFIG_FILE` and the askpass variables to both the login shell and `systemd --user`; and seeds
`paths.configFile` from `default.json` (mode 0600) only if the file does not exist.

`lock.enable` runs `qs-lock` as a user service (`Restart=always`, no core dumps) and exports `QS_LOCK=1` to
`systemd --user`, which is how the shell knows to offer the screen-off setting. `qs-lock` is the same tree
started at `lock.qml`: the lock screen (ext-session-lock through Quickshell's `WlSessionLock`, the password
checked by PAM service `qs-lock`) and the idle timer. It locks on logind's `Lock` signal (`loginctl
lock-session`: the key binding, the control center, and the NixOS module's unit that runs before sleep) and
after `display.screenOff` minutes without input, when it also powers the monitors off; on hosts with a
laptop battery it runs `systemctl suspend` ten minutes later unless the lid is closed on external power.
Idle honors every inhibitor: Wayland idle inhibitors and `org.freedesktop.ScreenSaver` (served by niri)
through ext-idle-notify, and logind `idle` locks. While locked the monitors go off after a minute. It needs
`services.qs.lock.enable` on the NixOS side: without the PAM service nothing unlocks.

## Niri keybinds

`shell.qml` registers four `IpcHandler` targets. Call them with `qs-shell ipc call <target> <function>`:

| Target | Functions |
| --- | --- |
| `launcher` | `toggle`, `open`, `close` |
| `settings` | `toggle` |
| `calendar` | `toggle` (on the focused output's bar) |
| `status` | `next`, `previous`, `playPause`, `brightnessUp`, `brightnessDown`, `keyboardBrightnessUp`, `keyboardBrightnessDown`, `doNotDisturb` (toggles it) |

```kdl
spawn-at-startup "qs-shell"
binds {
    Super+Space { spawn "qs-shell" "ipc" "call" "launcher" "toggle"; }
    Super+Comma { spawn "qs-shell" "ipc" "call" "settings" "toggle"; }
    XF86MonBrightnessUp   allow-when-locked=true { spawn "qs-shell" "ipc" "call" "status" "brightnessUp"; }
    XF86MonBrightnessDown allow-when-locked=true { spawn "qs-shell" "ipc" "call" "status" "brightnessDown"; }
    XF86KbdBrightnessUp   allow-when-locked=true { spawn "qs-shell" "ipc" "call" "status" "keyboardBrightnessUp"; }
    XF86KbdBrightnessDown allow-when-locked=true { spawn "qs-shell" "ipc" "call" "status" "keyboardBrightnessDown"; }
    XF86AudioNext  allow-when-locked=true { spawn "qs-shell" "ipc" "call" "status" "next"; }
    XF86AudioPlay  allow-when-locked=true { spawn "qs-shell" "ipc" "call" "status" "playPause"; }
    XF86AudioPrev  allow-when-locked=true { spawn "qs-shell" "ipc" "call" "status" "previous"; }
}
```

## Configuration

File: `$QS_CONFIG_FILE`, else `~/.config/qs/config.json` (`ClockConfig.qml`). The shell watches it and
reloads on change; Settings pages write it back atomically. A value the shell does not understand is
logged (`qs config: invalid <key>`) and the in-memory value is kept — it is neither replaced by a default
nor rewritten into the file. Keys and accepted values (defaults from `config/default.json`):

| Key | Accepted | Default | Meaning |
| --- | --- | --- | --- |
| `theme.colors` | `pens` `matugen` | `pens` | Colors for every function: the shell's own pens, or generated from the wallpaper by matugen (see `docs/ARCHITECTURE.md`, *Color*) |
| `theme.appearance` | `dark` `light` | `dark` | The Night (dark) or Paper (light) page |
| `bar.placement` | `top` `right` `bottom` `left` | `right` | Screen edge the bar sits on |
| `bar.shadow` | bool | `true` | Drop shadow under the bar |
| `bar.scale` | number 0.75–2 | `1` | Multiplies every size token (`Theme.scale`); 0.05 steps. Output scale stays the compositor's job |
| `clock.hourCycle` | `12` `24` | `24` | Hour cycle |
| `clock.meridiem` | `shown` `hidden` | `shown` | Show AM/PM |
| `clock.locale` | `en` `jp` (`ja` accepted as `jp`) | `en` | Clock/UI language |
| `clock.motion` | `spring` `easeIn` `linear` `easeOut` `none` | `spring` | Animation style for every panel |
| `clock.presentation` | `pill` `notch` | `pill` | Bar housing: floating pill or fused notch with an exclusive zone |
| `clock.duration` | number 50–2000 | `250` | Animation duration in ms (`Theme.motionDuration`) |
| `clock.springOvershoot` | number 0–4 | `2` | Overshoot for `spring` motion |
| `launcher.view` | `list` `large` `small` | `large` | Launcher result layout (written by Settings, absent from `default.json`) |
| `launcher.photos` | `""` or `http(s)://host[:port]` | `""` | Immich library the launcher searches for photos (set by hand; the API key goes in `photos.key` beside this file) |
| `agenda.calendar` | `""` or the `http(s)://…` URL of a CalDAV calendar collection | `""` | Calendar whose events the open calendar lists under the month for the chosen day, with a dot on each day that has any (set by hand, with `agenda.user`; the password goes in `calendar.key` beside this file, mode 600). The server must answer a `calendar-query` REPORT with `expand` (Radicale does) |
| `agenda.user` | string without spaces or `:` | `""` | User to sign in to that calendar as; a login that can only read is enough |
| `agenda.tracker` | `""` or a path (`~/…` allowed) | `""` | An Obsidian tracker folder (the one holding `Issues/`, one note per issue) whose issues the open calendar lists beside the month, as tasks, by their titles: those in `agenda.lanes`, then those done on the chosen day (a status of type `completed` in Cairn's settings, by `completed`) |
| `agenda.lanes` | list of status names | `["Doing", "Next"]` | The statuses whose issues are listed, in this order, each under its name; within a status by the issue's `order`, then by its number |
| `status.batteryPercentage` | `always` `low` | `low` | When the battery percentage is shown |
| `notifications.doNotDisturb` | bool | `false` | No peek card, no badge; notifications still queue |
| `weather.enabled` | bool | `true` | Show the weather circle |
| `weather.units` | `imperial` `metric` | `imperial` | Temperature units |
| `weather.locationMode` | `exact` `automatic` | `exact` | Fixed `weather.location` or GeoClue `where-am-i` |
| `weather.location` | `null` or `{ name, region, latitude, longitude }` | `null` | Location picked in Settings (Open‑Meteo geocoding, US only) |
| `weather.alerts` | bool | `true` | Fetch NWS active alerts |
| `dualsense.<address>` | `{ on: bool, mode: solid\|breathe\|fade\|rainbow, color: "#rrggbb", brightness: 0–1, speed: slow\|medium\|fast }` | absent | A DualSense's lightbar, keyed by lowercase Bluetooth address (written from Bluetooth → ⚙). DualSenses not listed keep the color their driver or Steam sets |
| `display.autoBrightness` | bool | `false` | Backlight follows the ambient light sensor (`/sys/bus/iio/devices/*/in_illuminance_input`); offered only where both exist (written from Brightness → Display) |
| `display.brightnessBias` | number −1–1 | `0` | Offset from the auto-brightness curve, as a fraction of full brightness; set by the brightness keys while auto-brightness is on (the sliders only read then) |
| `display.refreshRates.<output>` | integer mHz (niri's `refresh_rate`) | absent | Refresh rate per niri output name, re-applied at shell start and on hotplug. Outputs not listed keep niri's mode. niri forgets IPC modes when that output's block in its own config changes; the shell puts them back next start |
| `display.screenOff` | `5` `10` `15` `30` `60` (minutes) | `5` | Idle time before the screen locks and turns off (control center → Display); acted on by `qs-lock` when `programs.qs.lock` is on, and offered only then |
| `keyboard.brightness` | number 0–1 | `0.5` | How bright the keys are when lit (the keyboard slider and the keyboard-brightness keys, 10% a step). Offered only where a `/sys/class/leds/*kbd_backlight` this user may write exists |
| `keyboard.adaptive` | bool | `true` | With a light sensor, the keys wait for low light: dark from about 160 lux, lit again under about 80, and dimmed toward half of `keyboard.brightness` as the room goes fully dark. Setting the level in a bright room lights them anyway until the room has been dim once (control center → Keyboard brightness → Keyboard) |
| `keyboard.offAfter` | `0` `5` `10` `30` `60` `300` (seconds) | `30` | Time without key, pointer or touch input before the keys fade out; `0` never. Any input fades them back. They also go dark when the idle screen turns off (`display.screenOff`) |

## Running apps

Control center → **Running** lists what the user has running, as a Force Quit list does: apps first, then
any service started by hand. It is not a process monitor; it answers "what is open, and what is still running after
its window went away".

- An **app** is every process that belongs together, found by what survives a front end exiting: the
  systemd scope the app was started in, the session id, and parentage (`Control/RunningApps.qml`). An app
  with no window says so; that leftover is what keeps a relaunch from showing anything.
- **Quit** sends `SIGTERM` to every process of the app. **Force quit** sends `SIGKILL` and takes a second
  click on the same row. Scopes that hold nothing but that app are signaled whole through
  `systemctl --user kill`, which also reaches processes started in between.
- The launcher starts each app with `systemd-run --user --scope` in a unit named
  `app-qs-<desktop id>-<random>.scope`. Apps started before that (in the shell's own scope) are still
  grouped, by session; their detached helpers, such as crash reporters, can show up as rows of their own
  until the app is next started.
- **Services** are the user's running `*.service` units that are not part of the desktop: transient units
  (`systemd-run`) and unit files written by hand. Units from the system or installed by the home
  configuration (the compositor, audio, portals, the wallpaper) are left out, since stopping one only
  breaks the session until the next login. Listed services can be stopped or force stopped.
- Clicking an app's row focuses its first window.

## Fan control

`services.qs.fanControl` runs `qs-fan-helper` as root behind the systemd socket `/run/qs-fan-helper.sock`
(owner `root`, group `qs-fans`, mode `0660`). Add your user to `fanControl.users` (or to `qs-fans`
yourself). The shell's `FanControl` singleton connects only while the fans page is open or a manual setting
is held; the lease is the open connection, renewed with `status` every `renewalSeconds`; disconnecting,
`leaseSeconds` of silence, or a sensor reaching `criticalCelsius` returns every fan to firmware control.
Policy is written to `/etc/qs/fan-policy.json` and changes restart the helper.

Discovery (`devices = [ ]`): every hwmon `pwmN` with a writable `pwmN_enable` and a spinning `fanN_input`
becomes a fan (label from `fanN_label`, else `Fan N`); headers reading 0 rpm at startup are skipped as
unpopulated. "Auto" is whatever `pwmN_enable` held before the helper touched the channel — recorded per
channel in `/run/qs-fan-helper/baseline.json` so `--restore` after a crash puts the same value back; a
channel that was already manual with no record is returned to full duty instead. Manual control is
guarded by every in-range input on `k10temp`, `coretemp`, `zenpower`, `cpu_thermal`, `soc_thermal`,
`amdgpu`; with none present the helper reports unavailable and the shell stays read-only. Any manual
write enters manual mode first, then sets the duty: nct6775-class chips reject `pwmN` writes while
automatic (EBUSY).

NVIDIA GPUs (`fanControl.nvidia.enable`): the helper loads the driver's NVML (`fanControl.nvidia.library`,
passed as `--nvml`) at run time, and each GPU fan the driver lets it set becomes one more fan: `nvidia<gpu>:fan<n>`,
`kind` `gpu`, labelled `GPU` (`GPU fan N` on a card with several, `GPU N` / `GPU N fan M` with several
cards). It reports the speed NVML reports, as a
percentage of the fan's rated speed (the setpoint while manual), and the rpm where the driver gives one
(otherwise `rpm` is `-1` and the shell shows the percentage). Manual settings stay within NVML's
minimum and maximum (and `defaultMinimumPercent`); "auto" is the driver's own curve
(`nvmlDeviceSetDefaultFanSpeed_v2`), which the helper selects when it starts, on `--restore`, and on every
release. Each GPU's temperature joins the thermal guard at `warningCelsius`, and at `criticalCelsius` or the
GPU's slowdown temperature, whichever is lower. The driver accepts a fan command only from a caller holding
`CAP_SYS_ADMIN` at that moment, so the unit leaves the helper that capability (kept out of its effective set
except around those commands) and access to the NVIDIA device nodes. A driver that won't load, or a GPU
without settable fans, leaves the helper with its hwmon fans; a host whose hwmon offers nothing still gets
its GPU fans.

## Secure prompt

`secure-helper` builds one binary, `qs-secret`, installed with two names (`secure-helper/src/main.rs`):

- `qs-askpass` — used via `SUDO_ASKPASS`, `SSH_ASKPASS` (git follows `SSH_ASKPASS`), as set by
  `programs.qs.secureInput.sudo` / `.ssh`.
- `pinentry-qs` — an Assuan pinentry for gpg-agent, set by `programs.qs.secureInput.gpg`.

Both send one JSON line (`source`, `prompt`, `description`, `title`, `error`, `pid`) to
`$QS_SECURE_SOCKET` or `$XDG_RUNTIME_DIR/qs-secure.sock`, served by the shell's `SecureInput` singleton,
and read one JSON reply. Over SSH (`SSH_CONNECTION`/`SSH_TTY` set) they report unavailable so the caller
falls back to the terminal. See `docs/ARCHITECTURE.md` for the trust model.
