# Gitea, behind the same certificate as the calendar, on a port of its own. Every computer pushes and pulls
# from its own clone (https://<server>:8444/… or gitea@<server>:…); nothing syncs working trees.
#
# The nightly backup takes a dump (repositories, database, data and config), never the live storage.
{ config, pkgs, ... }:
let
  site = "${config.networking.hostName}.local";
  httpsPort = 8444;
  dumpFile = "gitea-dump.tar";
in
{
  services.gitea = {
    enable = true;
    database.type = "sqlite3";
    settings = {
      server = {
        SSH_DOMAIN = site;
        ROOT_URL = "https://${site}:${toString httpsPort}/";
        HTTP_ADDR = "127.0.0.1";
        HTTP_PORT = 3000;
      };
      service.DISABLE_REGISTRATION = true;
      session.COOKIE_SECURE = true;
    };
    # Uncompressed, so that restic stores only what changed between nights.
    dump = {
      enable = true;
      type = "tar";
      file = dumpFile;
      interval = "23:00";
    };
  };

  # Gitea stands still while it is copied, so the database and the repositories in one dump match. The
  # dump keeps one name; restic keeps the older ones.
  systemd.services.gitea-dump.serviceConfig = {
    ExecStartPre = [
      "+${config.systemd.package}/bin/systemctl stop gitea.service"
      "${pkgs.coreutils}/bin/rm -f ${config.services.gitea.dump.backupDir}/${dumpFile}"
    ];
    ExecStopPost = "+${config.systemd.package}/bin/systemctl start gitea.service";
  };
  # A fresh dump for every backup, whatever time the backup runs.
  systemd.services.restic-backups-nas = {
    wants = [ "gitea-dump.service" ];
    after = [ "gitea-dump.service" ];
  };
  services.restic.backups.nas.paths = [ config.services.gitea.dump.backupDir ];

  services.caddy.virtualHosts."${site}:${toString httpsPort}".extraConfig = ''
    tls /var/lib/home-tls/server.crt /var/lib/home-tls/server.key
    reverse_proxy 127.0.0.1:${toString config.services.gitea.settings.server.HTTP_PORT}
  '';
  networking.firewall.allowedTCPPorts = [ httpsPort ];
}
