# Scheduled agent runs, written as notes in the Obsidian vault.
#
# An automation is a note in "<vault>/Home setup/Automations/". Its properties say when and where it runs,
# its text is the prompt:
#
#   ---
#   enabled: true
#   schedule: Mon 09:00      # a systemd calendar expression: "Mon 09:00", "daily", "*-*-01 08:00", ...
#   machine: desktop         # a host name, or "both"
#   max-cost: 2              # USD; the run stops asking the model once it has spent this (default 1)
#   model: claude-sonnet-5-5 # optional; omp's own default when left out
#   ---
#   What the agent should do, in plain words.
#
# Each run is one `omp -p` under automation@.service, which cannot become root and can write only to the
# vault's "Home setup" folder and the tracker's issues: an automation looks and reports, it does not change
# the machine. Its answer is saved as "<vault>/Home setup/Reports/<name>.md", replacing the previous one.
#
#   automations list          every automation: on or off, when it next runs, when it last ran
#   automations run <name>    run one now, whatever its schedule says
#   automations due           (the timer) run whatever is due on this machine
#   automations exec <name>   (the service) do one run
set -euo pipefail

vault="$HOME/obsidian-vault/Home setup"
notes="$vault/Automations"
reports="$vault/Reports"
# Where an automation may add an issue for Julian (the tracker plugin's notes; one file per issue).
issues="$HOME/obsidian-vault/Tracker/Issues"
state="${XDG_STATE_HOME:-$HOME/.local/state}/automations"
host=$(hostname)

# property <note> <key> [default]: one value from the note's properties, quotes removed.
property() {
  local value
  value=$(awk -v key="$2" '
    NR == 1 && $0 != "---" { exit }
    NR > 1 && $0 == "---" { exit }
    index($0, key ":") == 1 { sub("^[^:]*:[ \t]*", ""); sub("[ \t]+#.*$", ""); gsub(/^["\047]|["\047]$/, ""); print; exit }
  ' "$1")
  printf '%s' "${value:-${3:-}}"
}

# The note without its properties.
body() {
  awk 'NR == 1 && $0 == "---" { inside = 1; next } inside && $0 == "---" { inside = 0; next } !inside' "$1"
}

names() {
  [ -d "$notes" ] || return 0
  find "$notes" -maxdepth 1 -name '*.md' -printf '%f\n' | sed 's/\.md$//' | sort
}

here() {
  local machine
  machine=$(property "$notes/$1.md" machine both)
  [ "$machine" = both ] || [ "$machine" = "$host" ]
}

report_path() {
  if [ "$(property "$notes/$1.md" machine both)" = both ]; then
    printf '%s' "$reports/$1 ($host).md"
  else
    printf '%s' "$reports/$1.md"
  fi
}

# The first scheduled moment after the last run (or after first being seen), as seconds since 1970.
next_due() {
  local last schedule elapse
  last=$(cat "$state/$1.last" 2>/dev/null || date +%s)
  schedule=$(property "$notes/$1.md" schedule)
  [ -n "$schedule" ] || return 1
  elapse=$(systemd-analyze calendar --base-time="@$last" "$schedule" 2>/dev/null | sed -n 's/^ *Next elapse: //p')
  [ -n "$elapse" ] || return 1
  date -d "$elapse" +%s
}

unit() {
  printf 'automation@%s.service' "$(systemd-escape "$1")"
}

case "${1:-list}" in
  list)
    names | while IFS= read -r name; do
      note="$notes/$name.md"
      ran=$(cat "$state/$name.ran" 2>/dev/null || true)
      due=$(next_due "$name" || true)
      if [ "$(property "$note" enabled false)" = true ]; then switch=on; else switch=off; fi
      printf '%s\n  %s, on %s, schedule "%s"\n  last run: %s\n  next run: %s\n' "$name" \
        "$switch" "$(property "$note" machine both)" "$(property "$note" schedule)" \
        "$(if [ -n "$ran" ]; then date -d "@$ran" '+%a %F %H:%M'; else echo never; fi)" \
        "$(if [ -n "$due" ]; then date -d "@$due" '+%a %F %H:%M'; else echo "no valid schedule"; fi)"
    done
    ;;

  run)
    name=${2:?automations run <name>}
    [ -f "$notes/$name.md" ] || { echo "no automation called \"$name\" in $notes" >&2; exit 1; }
    echo "running \"$name\"; this can take some minutes"
    systemctl --user start "$(unit "$name")" || true
    echo "result: $(systemctl --user show "$(unit "$name")" -p Result --value); report: $(report_path "$name")"
    ;;

  due)
    mkdir -p "$state"
    now=$(date +%s)
    names | while IFS= read -r name; do
      note="$notes/$name.md"
      [ "$(property "$note" enabled false)" = true ] || continue
      here "$name" || continue
      # Seen for the first time: it waits for its next scheduled moment instead of running at once.
      [ -f "$state/$name.last" ] || { echo "$now" > "$state/$name.last"; continue; }
      due=$(next_due "$name") || { echo "\"$name\": schedule \"$(property "$note" schedule)\" is not understood" >&2; continue; }
      [ "$due" -le "$now" ] || continue
      echo "due: $name"
      systemctl --user start "$(unit "$name")" || echo "\"$name\" failed" >&2
    done
    ;;

  exec)
    name=${2:?automations exec <name>}
    note="$notes/$name.md"
    [ -f "$note" ] || { echo "no automation called \"$name\"" >&2; exit 1; }
    mkdir -p "$state" "$reports"
    started=$(date +%s)
    # Stamped before the run, so a run that fails waits for its next slot instead of repeating every quarter hour.
    echo "$started" > "$state/$name.last"
    cost=$(property "$note" max-cost 1)
    model=$(property "$note" model)
    report=$(report_path "$name")
    unfinished="${report%.md} (did not finish).md"
    prompt="You are running unattended as the scheduled automation \"$name\" on the machine \"$host\". Nobody is
there to answer questions, so decide for yourself and say what you assumed.

What you can and cannot do:
- You cannot become root (sudo is refused) and every folder is read-only except \"$vault\". Do not try to
  change the system, the repository in ~/dotfiles, or anything else: look, and report.
- Never open or view images, videos or screenshots. Never print secrets; \"$vault/Guide.md\" has the rules
  for handling them and describes this home setup. Read it first.
- Keep to what the task below asks. The whole run may spend at most $cost US dollars on the model, after
  which it is cut off and nothing is saved: read only what you need, and write the report in good time.

Your final message is saved as the note \"$report\" and replaces last week's, so write it as the
whole report in plain Markdown: what needs attention first, each finding with the evidence (the command
and its relevant output) and a suggested action, then what was checked and found fine, then what you could
not check and why. No preamble.

If, and only if, something needs Julian to act, add one issue for it to the tracker: a new note in
\"$issues\", named HOME-<n>.md with <n> one more than the highest number there. It starts with a line
\"---\", then \"title: \" and the title on one line in double quotes (a quote inside it as \\\"), then
\"status: Next\", then \"created: \" and the time now as YYYY-MM-DDTHH:MM, then a line \"---\", and under
that the details as Markdown. Change no other note there, and do not add an issue for something that
already has one.

The task:

$(body "$note")"
    options=(-p --max-cost "$cost")
    [ -z "$model" ] || options+=(--model "$model")
    log=$(mktemp)
    result=finished
    output=$(cd "$HOME/dotfiles" 2>/dev/null || cd "$HOME"; timeout 1800 omp "${options[@]}" "$prompt" < /dev/null 2> "$log") || result="failed (exit $?)"
    cat "$log" >&2
    if grep -q "Cost cap reached" "$log"; then result="stopped at its cost limit of $cost US dollars"; fi
    rm -f "$log"
    took=$(( $(date +%s) - started ))
    properties() {
      echo "---"
      echo "automation: \"[[Automations/$name]]\""
      echo "ran: $(date -d "@$started" '+%F %H:%M')"
      echo "machine: $host"
      echo "result: $result"
      echo "minutes: $(( (took + 59) / 60 ))"
      echo "---"
      echo
    }
    if [ "$result" = finished ] && [ -n "$output" ]; then
      { properties; printf '%s\n' "$output"; } > "$report.new"
      mv "$report.new" "$report"
      rm -f "$unfinished"
      echo "$started" > "$state/$name.ran"
    else
      # The last good report stays as it is; the failure gets a note of its own, removed by the next good run.
      {
        properties
        echo "This run did not finish: $result. The report beside this note is from an earlier run."
        echo
        echo "What it logged: \`journalctl --user -u '$(unit "$name")'\`"
        [ -z "$output" ] || { echo; echo "What it had written so far:"; echo; printf '%s\n' "$output"; }
      } > "$unfinished"
      exit 1
    fi
    ;;

  *)
    echo "automations list | run <name> | due | exec <name>   (see shared/automations.sh)" >&2
    exit 1
    ;;
esac
