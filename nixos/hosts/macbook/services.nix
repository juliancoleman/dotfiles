# Home services hosted on this machine: contacts and calendar (Radicale) behind TLS (Caddy),
# the vault → phone address book exporter, and a nightly backup of the service data to the NAS.
# What a machine needs to use them (name resolution, the CA, Syncthing) is in shared/system.nix.
#
# Secrets stay out of the repo, in /var/lib/secrets:
#   radicale.htpasswd     home-secret radicale (the reader's line is added by calendar-reader-login)
#   restic-password       home-secret backup
#   nas.credentials       two lines by hand: username=…  password=…
#   calendar-reader.key   generated here; each computer's shell has a copy in ~/.config/qs/calendar.key
{ config, lib, pkgs, ... }:
let
  site = "${config.networking.hostName}.local";
  davUser = "julian";
  # The login a desktop shell lists the calendar's events with: it may read the calendar and nothing else.
  calendarReader = "reader";
  storage = "/var/lib/radicale/collections";
  collections = "${storage}/collection-root/${davUser}";
  vaultContacts = "/home/julian/obsidian-vault/Contacts";
  # The tracker's issue notes, and Cairn's settings that say which statuses count as open.
  vaultIssues = "/home/julian/obsidian-vault/Tracker/Issues";
  vaultTrackerSettings = "/home/julian/obsidian-vault/.obsidian/plugins/cairn-tracker/data.json";
  tlsDir = "/var/lib/home-tls";

  exportPython = pkgs.python3.withPackages (ps: [ ps.pyyaml ]);
  owned = { user = "radicale"; group = "radicale"; };

  # The NAS itself is mounted at /mnt/nas by shared/system.nix; this is its address, for reachability checks.
  nasAddress = builtins.elemAt (lib.splitString "/" config.fileSystems."/mnt/nas".device) 2;
  homeSecret = pkgs.writeShellApplication {
    name = "home-secret";
    runtimeInputs = [ pkgs.mkpasswd ];
    text = builtins.replaceStrings [ "@davUser@" ] [ davUser ] (builtins.readFile ./home-secret.sh);
  };
  homePage = pkgs.writeTextDir "index.html" ''
    <!doctype html>
    <html lang="en">
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <title>Home</title>
    <style>
      body { font: 16px/1.5 system-ui, sans-serif; max-width: 34rem; margin: 3rem auto; padding: 0 1rem; }
      a { display: block; padding: .6rem 0; font-size: 1.15rem; }
      p { color: #666; margin: 0 0 1rem; }
      @media (prefers-color-scheme: dark) { body { background: #111; color: #eee; } a { color: #8ab4f8; } p { color: #999; } }
    </style>
    <h1>Home</h1>
    <a href="${config.services.immich.settings.server.externalDomain}/">Photos</a>
    <p>Immich. The phone app uses this same address.</p>
    <a href="/.web/">Calendars and address books</a>
    <p>Radicale's own page, for creating or removing them. Events are edited in a calendar app.</p>
    <a href="http://127.0.0.1:8384/">Syncthing on this device</a>
    <p>Each device has its own; this link opens the one you are sitting at.</p>
    </html>
  '';
in
{
  # ── Contacts + calendar ──
  services.radicale = {
    enable = true;
    settings = {
      server.hosts = [ "127.0.0.1:5232" ];
      auth = {
        type = "htpasswd";
        htpasswd_filename = "/var/lib/secrets/radicale.htpasswd";
        htpasswd_encryption = "bcrypt";
      };
      storage.filesystem_folder = storage;
    };
    # First matching section wins, and sections are written in name order.
    rights = {
      "05-reader-reads-the-calendar" = { user = calendarReader; collection = "${davUser}/calendar"; permissions = "r"; };
      "06-reader-nothing-else" = { user = calendarReader; collection = ".*"; permissions = ""; };
      # The phone address book is a mirror of the vault: clients may read it, only the exporter writes it.
      "10-phone-read-only" = { user = davUser; collection = "${davUser}/phone"; permissions = "r"; };
      "20-root" = { user = ".+"; collection = ""; permissions = "R"; };
      "30-principal" = { user = ".+"; collection = "{user}"; permissions = "RW"; };
      "40-collections" = { user = ".+"; collection = "{user}/[^/]+"; permissions = "rw"; };
    };
  };

  # The reader's password is made here, not chosen: 48 letters and digits in a root-only file, and its
  # bcrypt line beside the owner's. Delete the key file and restart this unit for a new one, then copy
  # the key to each computer again.
  systemd.services.calendar-reader-login = {
    description = "Read-only calendar login for the desktop shells";
    wantedBy = [ "multi-user.target" ];
    before = [ "radicale.service" ];
    path = [ pkgs.mkpasswd ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      UMask = "0077";
    };
    script = ''
      set -eu
      key=/var/lib/secrets/calendar-reader.key
      logins=/var/lib/secrets/radicale.htpasswd
      if [ ! -s "$key" ]; then
        head -c 512 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | head -c 48 > "$key"
        # A line left from an earlier key no longer matches. The file is rewritten only in that case,
        # and only once the other logins have been read back whole.
        if grep -q '^${calendarReader}:' "$logins"; then
          others=$(grep -v '^${calendarReader}:' "$logins") || others=""
          if [ -n "$others" ]; then printf '%s\n' "$others" > "$logins"; else : > "$logins"; fi
        fi
      fi
      if ! grep -q '^${calendarReader}:' "$logins"; then
        printf '%s:%s\n' '${calendarReader}' "$(mkpasswd --method=bcrypt --rounds=10 --stdin < "$key")" >> "$logins"
      fi
    '';
  };

  systemd.tmpfiles.settings."10-home-services" = {
    # Empty until filled in: nobody can log in, and Radicale still starts.
    "/var/lib/secrets/radicale.htpasswd".f = { mode = "0640"; user = "root"; group = "radicale"; };

    "${storage}".d = owned // { mode = "0750"; };
    "${storage}/collection-root".d = owned // { mode = "0750"; };
    "${collections}".d = owned // { mode = "0750"; };
    "${collections}/phone".d = owned // { mode = "0750"; };
    "${collections}/phone/.Radicale.props".f = owned // {
      mode = "0640";
      argument = builtins.toJSON { "D:displayname" = "Phone"; tag = "VADDRESSBOOK"; };
    };
    "${collections}/calendar".d = owned // { mode = "0750"; };
    "${collections}/calendar/.Radicale.props".f = owned // {
      mode = "0640";
      argument = builtins.toJSON {
        "C:supported-calendar-component-set" = "VEVENT,VTODO";
        "D:displayname" = "Calendar";
        tag = "VCALENDAR";
      };
    };
  };

  # ── Vault contacts tagged `phone` → the phone address book ──
  systemd.services.contacts-export = {
    description = "Mirror vault contacts tagged `phone` into the Radicale address book";
    # Skipped, not failed, until Syncthing has delivered the vault.
    unitConfig.ConditionPathIsDirectory = vaultContacts;
    serviceConfig = {
      Type = "oneshot";
      User = "radicale";
      Group = "radicale";
      ExecStart = lib.concatStringsSep " " [
        "${exportPython}/bin/python ${./contacts-export.py}"
        "--source ${vaultContacts}"
        "--storage ${storage}"
        "--collection ${davUser}/phone"
      ];
      # The service user sees nothing of /home except the contact notes, read-only.
      ProtectHome = "tmpfs";
      BindReadOnlyPaths = [ vaultContacts ];
      ProtectSystem = "strict";
      ReadWritePaths = [ storage ];
      PrivateTmp = true;
      NoNewPrivileges = true;
    };
  };
  systemd.timers.contacts-export = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnBootSec = "2min";
      OnUnitActiveSec = "5min";
    };
  };

  # ── The tracker's dated open issues → events on the calendar ──
  systemd.services.tracker-export = {
    description = "Put the tracker's dated open issues on the Radicale calendar";
    serviceConfig = {
      Type = "oneshot";
      User = "radicale";
      Group = "radicale";
      ExecStart = lib.concatStringsSep " " [
        "${pkgs.python3}/bin/python ${./tracker-export.py}"
        "--issues /run/tracker/issues"
        "--settings /run/tracker/data.json"
        "--storage ${storage}"
        "--collection ${davUser}/calendar"
      ];
      # The service user sees nothing of /home except the issue notes and the plugin's settings,
      # read-only. A vault that has not synced yet leaves them missing, which the script takes in stride.
      ProtectHome = "tmpfs";
      BindReadOnlyPaths = [
        "-${vaultIssues}:/run/tracker/issues"
        "-${vaultTrackerSettings}:/run/tracker/data.json"
      ];
      ProtectSystem = "strict";
      ReadWritePaths = [ storage ];
      PrivateTmp = true;
      NoNewPrivileges = true;
    };
  };
  systemd.timers.tracker-export = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnBootSec = "3min";
      OnUnitActiveSec = "5min";
    };
  };

  # ── TLS ──
  # A certificate authority that signs exactly one certificate and then loses its key: trusting
  # ca.crt on other devices trusts this site and nothing else, even if this machine is stolen.
  # Renew by deleting ${tlsDir} and re-distributing ca.crt (expiry: 5 years from first start).
  systemd.services.home-tls = {
    description = "One-time TLS certificate for ${site}";
    wantedBy = [ "multi-user.target" ];
    requiredBy = [ "caddy.service" ];
    before = [ "caddy.service" ];
    unitConfig.ConditionPathExists = "!${tlsDir}/server.crt";
    path = [ pkgs.openssl ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = ''
      set -eu
      umask 027
      work=$(mktemp -d)
      trap 'rm -rf "$work"' EXIT
      cd "$work"
      openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -days 1825 \
        -subj "/CN=${site} home CA" -keyout ca.key -out ca.crt \
        -addext "basicConstraints=critical,CA:TRUE,pathlen:0" -addext "keyUsage=critical,keyCertSign"
      openssl req -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes \
        -subj "/CN=${site}" -keyout server.key -out server.csr
      printf 'subjectAltName=DNS:${site}\nbasicConstraints=CA:FALSE\nkeyUsage=digitalSignature\nextendedKeyUsage=serverAuth\n' > leaf.ext
      openssl x509 -req -in server.csr -CA ca.crt -CAkey ca.key -CAcreateserial -days 1825 \
        -extfile leaf.ext -out server.crt
      rm ca.key
      # ca.crt is public and has to be copied to other devices; only server.key is private.
      install -d -m 0755 -o root -g caddy ${tlsDir}
      install -m 0644 -o root -g caddy ca.crt ${tlsDir}/ca.crt
      install -m 0640 -o root -g caddy server.key ${tlsDir}/server.key
      cat server.crt ca.crt > chain.crt
      install -m 0644 -o root -g caddy chain.crt ${tlsDir}/server.crt
    '';
  };

  # One address to remember: the front page links to everything served here. Only a browser's plain
  # request for "/" gets it; calendar and contact clients talk to Radicale as before.
  services.caddy = {
    enable = true;
    virtualHosts.${site}.extraConfig = ''
      tls ${tlsDir}/server.crt ${tlsDir}/server.key
      @front {
        method GET
        path /
      }
      handle @front {
        root * ${homePage}
        rewrite * /index.html
        file_server
      }
      handle {
        reverse_proxy 127.0.0.1:5232
      }
    '';
  };
  networking.firewall.allowedTCPPorts = [ 443 ];

  # `${site}` has to resolve for the phone whatever address DHCP hands this machine.
  services.avahi = {
    enable = true;
    openFirewall = true;
    settings.publish = {
      disable-publishing = false;
      publish-addresses = true;
    };
  };

  # ── Backup to the NAS ──
  environment.systemPackages = [ homeSecret ];

  # Encrypted before it leaves this machine; the NAS only ever holds the repository.
  services.restic.backups.nas = {
    repository = "/mnt/nas/backups/${config.networking.hostName}";
    passwordFile = "/var/lib/secrets/restic-password";
    initialize = true;
    paths = [
      "/var/lib/radicale"
      tlsDir
      "/home/julian/obsidian-vault"
      # PCSX2 memory cards and other emulator saves, which Syncthing brings here from the desktop.
      "/home/julian/game-saves"
      # The bare repositories every computer pushes its code to (`git clone julian@macbook-pro.local:git/<name>.git`).
      "/home/julian/git"
      "/home/julian/.config/syncthing/config.xml"
      "/home/julian/.config/syncthing/cert.pem"
      "/home/julian/.config/syncthing/key.pem"
    ];
    pruneOpts = [ "--keep-daily 14" "--keep-weekly 8" "--keep-monthly 12" ];
    timerConfig = {
      OnCalendar = "daily";
      Persistent = true;
      RandomizedDelaySec = "20min";
    };
  };
  systemd.services.restic-backups-nas = {
    # Skipped, not failed, until `home-secret backup` has been run.
    unitConfig.ConditionFileNotEmpty = "/var/lib/secrets/restic-password";
    # Skipped, not failed, away from home. The timer catches up at the instant of waking, seconds before
    # Wi-Fi is back, so the NAS gets 90 s to answer before the run is given up for the day.
    serviceConfig.ExecCondition = pkgs.writeShellScript "nas-reachable" ''
      for attempt in {1..18}; do
        ${pkgs.coreutils}/bin/timeout 3 ${pkgs.bash}/bin/bash -c 'exec 3<>/dev/tcp/${nasAddress}/445' 2>/dev/null && exit 0
        ${pkgs.coreutils}/bin/sleep 5
      done
      exit 1
    '';
  };
}
