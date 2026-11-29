#!/usr/bin/env bash
# What would an update change? Prints a Markdown report for every machine in the flake and changes
# nothing: the inputs are updated in a throwaway copy of the repository, and both states are only
# evaluated, never built. It lists what is installed by name plus the kernel, drivers and a few core
# libraries, not every library underneath. Needs the network. Takes a minute or two.
#
#   nixos/tools/update-scan.sh > report.md
#
# To actually update: `nix flake update` in nixos/, rebuild the MacBook first, then the desktop.
set -euo pipefail

repo=$(git -C "$(dirname "$(readlink -f "$0")")" rev-parse --show-toplevel)
work=$(mktemp -d "${TMPDIR:-/var/tmp}/update-scan.XXXXXX")
trap 'rm -rf "$work"' EXIT

git clone -q "$repo" "$work/repo"
# The copy starts from what is committed; carry over a lock that was changed but not committed.
cp "$repo/nixos/flake.lock" "$work/repo/nixos/flake.lock"
(cd "$work/repo/nixos" && nix flake update >/dev/null 2>&1)

echo "# Update scan, $(date +%F)"
echo
nix eval --impure --raw --expr "import $repo/nixos/tools/update-scan.nix { old = \"$repo\"; new = \"$work/repo\"; }" \
  2> >(grep -v -E "^warning: Git tree .* is dirty" >&2)
echo
echo "## This machine ($(hostname))"
echo
echo "- Running kernel $(uname -r); $([ "$(readlink -f /run/booted-system/kernel)" = "$(readlink -f /run/current-system/kernel)" ] && echo "it is the installed one" || echo "a newer one is installed and waits for a reboot")"
echo "- Up $(awk '{ printf "%d days, %d hours", $1 / 86400, ($1 % 86400) / 3600 }' /proc/uptime)"
