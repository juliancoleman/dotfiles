#!/bin/sh
# niri runs this when the lid closes or opens (switch-events in config.kdl).
# A laptop closed while on power keeps running (logind: HandleLidSwitchExternalPower). With another display
# attached niri turns the panel off by itself; with none it leaves the panel lit under the closed lid (seen
# 2026-12-11: dpms On, backlight at 81), so it is turned off here.
case "$1" in
closed)
    [ "$(niri msg outputs | grep -c '^Output ')" -le 1 ] && niri msg action power-off-monitors
    ;;
open)
    niri msg action power-on-monitors
    ;;
esac
