#!/usr/bin/env bash
# One-off: moves the home services' data from the MacBook to the server. Run on the MacBook, once the server
# has been rebuilt with the services:
#
#   bash ~/dotfiles/nixos/tools/server-migrate.sh
#
# It asks for the MacBook's sudo password and then the server's. Calendar, contacts and Immich stop on the
# MacBook and are not started again here: two Immich servers must never use the library at once, so take the
# services out of the MacBook's configuration before restarting it. Secrets go over SSH straight into place
# and are never written anywhere else. Safe to run again after a failure.
#
# The server installs this as `server-migrate` for the receiving half. Delete it once the move is done.
set -euo pipefail

server=server.local
collections=var/lib/radicale/collections
secrets=(radicale.htpasswd calendar-reader.key restic-password nas.credentials immich-api-key)

die() { echo "server-migrate: $*" >&2; exit 1; }

send() {
  [ "$HOSTNAME" = macbook-pro ] || die "run this on the MacBook"
  sudo -v
  local pw started dumps=/mnt/nas/Photos/backups dump=""
  IFS= read -r -s -p "Password for julian on the server: " pw
  echo
  printf '%s\n' "$pw" | ssh "julian@$server" "sudo -S -k -p '' true" || die "the server did not accept that"
  ssh "julian@$server" "command -v server-migrate" >/dev/null || die "rebuild the server first"

  echo "Dumping Immich's database…"
  started=$(mktemp)
  sudo systemctl start immich-database-backup.service
  for _ in $(seq 180); do
    if [ -z "$(find "$dumps" -maxdepth 1 -name '*.tmp' -newer "$started")" ]; then
      dump=$(find "$dumps" -maxdepth 1 -name 'immich-db-backup-*.sql.gz' -newer "$started" -printf '%f\n' | sort | tail -n 1)
      [ -z "$dump" ] || break
    fi
    sleep 5
  done
  rm -f "$started"
  [ -n "$dump" ] || die "no finished dump after 15 minutes; nothing was stopped"
  gzip -t "$dumps/$dump" || die "the dump is damaged; nothing was stopped"

  echo "Stopping the services here and copying their data…"
  sudo systemctl stop immich-when-home.timer immich-server.service immich-machine-learning.service \
    contacts-export.timer tracker-export.timer radicale.service
  { printf '%s\n' "$pw"; sudo tar -C / -c "$collections" "${secrets[@]/#/var/lib/secrets/}"; } |
    ssh "julian@$server" "sudo -S -k -p '' server-migrate receive $dump"
}

receive() {
  [ "$(id -u)" = 0 ] && [ "$HOSTNAME" = server ] || die "this half runs on the server, as root"
  local dump=$1
  cd /
  systemctl stop immich-when-home.timer immich-server.service immich-machine-learning.service \
    contacts-export.timer tracker-export.timer radicale.service

  tar -C / -x --no-same-owner --no-overwrite-dir
  chown -R radicale:radicale "/$collections"
  (
    cd /var/lib/secrets
    chown root:root calendar-reader.key restic-password nas.credentials immich-api-key
    chmod 600 calendar-reader.key restic-password nas.credentials immich-api-key
    chown root:radicale radicale.htpasswd
    chmod 640 radicale.htpasswd
  )
  systemctl restart calendar-reader-login.service caddy.service
  systemctl start radicale.service contacts-export.timer tracker-export.timer
  echo "Calendar and contacts are in place."

  # The rebuild tried to mount the library before there was a NAS login.
  systemctl reset-failed
  echo "Restoring Immich's database…"
  local file=/mnt/photos/backups/$dump
  gzip -t "$file"
  db() { runuser -u postgres -- psql -q -v ON_ERROR_STOP=1 "$@"; }
  db -c 'DROP DATABASE IF EXISTS immich WITH (FORCE);' -c 'CREATE DATABASE immich OWNER immich;'
  gunzip --stdout "$file" |
    sed "s/SELECT pg_catalog.set_config('search_path', '', false);/SELECT pg_catalog.set_config('search_path', 'public, pg_catalog', true);/g" |
    db -d immich --single-transaction -f - >/dev/null
  systemctl restart postgresql-setup.service
  systemctl start immich-server.service immich-machine-learning.service immich-when-home.timer

  users() {
    runuser -u gitea -- env GITEA_WORK_DIR=/var/lib/gitea gitea --config /var/lib/gitea/custom/conf/app.ini admin user "$@"
  }
  if ! users list --admin | grep -qw julian; then
    echo "Your Gitea login (save this password in Bitwarden now):"
    users create --admin --username julian --email "julian@$HOSTNAME.local" --random-password
  fi

  echo "Running the first backup…"
  systemctl start restic-backups-nas.service
  for unit in radicale caddy immich-server immich-machine-learning gitea brave-sync brave-sync-db syncthing; do
    echo "  $unit: $(systemctl is-active "$unit.service" || true)"
  done
}

case "${1:-send}" in
  send) send ;;
  receive) receive "${2:?dump name}" ;;
  *) die "usage: server-migrate.sh" ;;
esac
