#!/usr/bin/env bash
# Writes firmware to the Voyager. The keyboard has to be put into its bootloader by hand, which is the
# point: nothing on the computer can reflash it without someone at the keyboard.
#
#   ./flash.sh              the firmware build.sh made (~/.cache/zsa-qmk/voyager.bin)
#   ./flash.sh --original   the Oryx firmware the keyboard had before (original/)
#   ./flash.sh --which      only ask the keyboard which layout it runs
#   ./flash.sh --leave      take it out of the bootloader again without writing anything
set -euo pipefail

here=$(dirname "$(readlink -f "$0")")
repo=$(git -C "$here" rev-parse --show-toplevel)
tools=$(nix build --impure --no-link --print-out-paths --expr "import $here/toolchain.nix { repo = \"$repo\"; }" 2>/dev/null)
PATH="$tools/bin:$PATH"

which_layout() { python3 "$here/layout-id.py" 2>/dev/null || echo "no answer"; }

case "${1:-}" in
  --which) echo "the keyboard runs: $(which_layout)"; exit 0 ;;
  --leave)
    # Reading a few bytes is the smallest thing the bootloader accepts a "leave" after; nothing is written.
    scratch=$(mktemp -u)
    dfu-util -d 3297:0791 -a 0 -s 0x08002000:16:leave -U "$scratch" >/dev/null
    rm -f "$scratch"
    sleep 3
    echo "the keyboard runs: $(which_layout)"
    exit 0 ;;
  --original) firmware="$here/original/oryx-YlKva-QzXnDn.bin" ;;
  "") firmware="${XDG_CACHE_HOME:-$HOME/.cache}/zsa-qmk/voyager.bin" ;;
  *) sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'; exit 2 ;;
esac
[ -f "$firmware" ] || { echo "no firmware at $firmware; run ./build.sh first" >&2; exit 1; }

in_bootloader() {
  for d in /sys/bus/usb/devices/*; do
    [ "$(cat "$d/idVendor" 2>/dev/null)" = 3297 ] && [ "$(cat "$d/idProduct" 2>/dev/null)" = 0791 ] && return 0
  done
  return 1
}

echo "now on the keyboard: $(which_layout)"
echo "to write: $firmware ($(stat -c %s "$firmware") bytes)"
if ! in_bootloader; then
  echo
  echo "Put the keyboard into its bootloader:"
  echo "  - press the small reset button at the top left of the left half with a pen or paperclip, or"
  echo "  - with this repository's firmware on it: hold Esc and press the bottom-left key."
  echo "Waiting up to five minutes…"
  for _ in $(seq 1 300); do
    in_bootloader && break
    sleep 1
  done
  in_bootloader || { echo "the keyboard did not enter its bootloader; nothing was written" >&2; exit 1; }
fi

# ZSA's own settings for this board (keyboards/zsa/voyager/rules.mk in their QMK).
dfu-util -d 3297:0791 -a 0 -s 0x08002000:leave -D "$firmware"

echo "written; waiting for the keyboard to come back…"
for _ in $(seq 1 20); do
  sleep 1
  answer=$(which_layout)
  [ "$answer" != "no answer" ] && break
done
echo "the keyboard now runs: $answer"
