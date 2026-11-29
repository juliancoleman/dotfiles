#!/usr/bin/env bash
# Screenshot window: capture the focused window, copy to clipboard, notify

export WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-wayland-1}"
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"

SCREENSHOT_PATH="$HOME/Pictures/Screenshots"
mkdir -p "$SCREENSHOT_PATH"

FILENAME="Screenshot from $(date '+%Y-%m-%d %H-%M-%S').png"
FILEPATH="$SCREENSHOT_PATH/$FILENAME"

# The compositor draws the window itself, so the parts of it scrolled off the screen are in the picture,
# and it copies the picture to the clipboard. The file appears a moment after the command returns.
niri msg action screenshot-window --path "$FILEPATH" 2>/dev/null
for _ in $(seq 1 30); do
    [ -s "$FILEPATH" ] && break
    sleep 0.1
done

if [ -s "$FILEPATH" ]; then
    notify-send "Screenshot" "Saved to $FILENAME and copied to clipboard" 2>/dev/null
else
    notify-send "Screenshot" "Failed to capture" 2>/dev/null
fi
