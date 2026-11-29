#!/usr/bin/env bash
# The whole before-and-after check for a change to the shell.
#   paint-check.sh <old qs store path> <new qs store path>
# 1. Both builds side by side in one process: the three panels in every state (exact, shares live data).
# 2. Each build on its own, then the two listings compared: catches what side-by-side cannot (the launcher
#    and the prompt take the keyboard, so two at once disturb each other).
set -u
OLD=$1; NEW=$2; T=$(dirname "$(readlink -f "$0")"); H=$(mktemp -d "${TMPDIR:-/var/tmp}/qs-paint-check.XXXXXX")
echo "== side by side"
"$T/paint-compare.sh" "$OLD" "$NEW" 2>&1 | grep -v -E 'DIFF (launcher|password prompt)' | grep -E 'DIFF|states identical|ERROR|TypeError|ReferenceError|caused|NOT LOADED|cannot' | cut -c1-420 | head -n 16
echo "== each on its own"
DUMPFILE=$H/old.dump "$T/paint-compare.sh" "$OLD" "$OLD" >/dev/null 2>&1
DUMPFILE=$H/new.dump "$T/paint-compare.sh" "$NEW" "$NEW" >/dev/null 2>&1
echo "painted things listed: before $(wc -l < $H/old.dump), after $(wc -l < $H/new.dump)"
diff "$H/old.dump" "$H/new.dump" > "$H/dump.diff"
echo "lines that differ: $(grep -c '^[<>]' "$H/dump.diff")"
grep '^[<>]' "$H/dump.diff" | sed -E 's/^([<>]) DUMP ([^:]*) :: (.*)$/\2/' | sort | uniq -c | sort -rn | head -n 12
grep '^[<>]' "$H/dump.diff" | head -n 10 | cut -c1-200
rm -rf "$H"
