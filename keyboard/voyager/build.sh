#!/usr/bin/env bash
# Builds the Voyager's firmware from keymap/ against ZSA's QMK, the revision Oryx built the original
# with. The source is fetched once into ~/.cache/zsa-qmk; the result is ~/.cache/zsa-qmk/voyager.bin.
set -euo pipefail

here=$(dirname "$(readlink -f "$0")")
cache="${XDG_CACHE_HOME:-$HOME/.cache}/zsa-qmk"
qmk="$cache/qmk_firmware"
branch=firmware24
commit=5456d00 # 2025-07-10; move it on purpose, not by accident

if [ ! -d "$qmk/.git" ]; then
  mkdir -p "$cache"
  git clone -q --depth 50 -b "$branch" https://github.com/zsa/qmk_firmware "$qmk"
  git -C "$qmk" checkout -q "$commit"
  git -C "$qmk" submodule update --init --depth 1 lib/chibios lib/chibios-contrib lib/printf lib/lufa
fi

keymap="$qmk/keyboards/zsa/voyager/keymaps/dotfiles"
rm -rf "$keymap"
mkdir -p "$keymap"
cp "$here"/keymap/* "$keymap/"

cd "$qmk"
repo=$(git -C "$here" rev-parse --show-toplevel)
tools=$(nix build --impure --no-link --print-out-paths --expr "import $here/toolchain.nix { repo = \"$repo\"; }")
PATH="$tools/bin:$PATH" QMK_HOME="$qmk" qmk compile -kb zsa/voyager -km dotfiles

cp "$qmk/zsa_voyager_dotfiles.bin" "$cache/voyager.bin"
echo "built: $cache/voyager.bin ($(stat -c %s "$cache/voyager.bin") bytes)"
