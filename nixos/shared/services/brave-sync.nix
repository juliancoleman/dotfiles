# Brave's sync server (github.com/brave/go-sync), so that bookmarks, history and tabs sync through our own
# machine. Each browser is pointed at it before joining the sync chain: brave://flags, "Override sync server
# URL", https://<server>:8445/v2. There is no account; devices join with the chain's code, and what they
# store here is encrypted by the browser.
#
# It keeps its data in DynamoDB Local and caches in Redis, both only for itself. Neither is backed up: every
# browser in the chain holds the data and can fill a new server.
{ config, lib, pkgs, ... }:
let
  site = "${config.networking.hostName}.local";
  httpsPort = 8445;
  # go-sync's port is fixed in its code; this and DynamoDB's listen on every interface and stay behind the
  # firewall.
  syncPort = 8295;
  dynamoPort = 8000;
  redisPort = 6380;
  table = "client-entity";

  go-sync = pkgs.buildGoModule {
    pname = "go-sync";
    version = "0-unstable-2026-11-06";
    src = pkgs.fetchFromGitHub {
      owner = "brave";
      repo = "go-sync";
      rev = "76745a639255f81c5a4a3d5093d6a3f0fa53f50e";
      hash = "sha256-A+lgOSVFyWJwEdIF1z2E/P8Pwta3cYzEn4KnYfTZzX8=";
    };
    vendorHash = "sha256-zZ6cHNtR94KWvSuCuc5D0VV+MQwwTlV2C1Tmc42+U7o=";
    # The tests need a running DynamoDB.
    doCheck = false;
    postInstall = ''
      install -Dm444 schema/dynamodb/table.json $out/share/go-sync/table.json
    '';
  };

  # Credentials DynamoDB Local only uses to tell databases apart.
  aws = {
    AWS_ACCESS_KEY_ID = "GOSYNC";
    AWS_SECRET_ACCESS_KEY = "GOSYNC";
    AWS_REGION = "us-west-2";
  };
  endpoint = "http://127.0.0.1:${toString dynamoPort}";
in
{
  services.redis.servers.brave-sync = {
    enable = true;
    port = redisPort;
  };

  systemd.services.brave-sync-db = {
    description = "DynamoDB Local for the Brave sync server";
    wantedBy = [ "multi-user.target" ];
    serviceConfig = {
      ExecStart = "${pkgs.dynamodb-local}/bin/dynamodb-local -sharedDb -dbPath /var/lib/brave-sync-db -port ${toString dynamoPort} -disableTelemetry";
      DynamicUser = true;
      StateDirectory = "brave-sync-db";
      Restart = "on-failure";
    };
  };

  # Makes the table on first start; later starts find it there.
  systemd.services.brave-sync-table = {
    description = "Create the Brave sync server's table";
    requires = [ "brave-sync-db.service" ];
    after = [ "brave-sync-db.service" ];
    environment = aws // { HOME = "/tmp"; };
    path = [ pkgs.awscli2 pkgs.jq ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      DynamicUser = true;
      PrivateTmp = true;
    };
    script = ''
      set -eu
      db() { aws --endpoint-url ${endpoint} dynamodb "$@"; }
      for _ in $(seq 60); do db list-tables >/dev/null 2>&1 && break; sleep 1; done
      if ! db describe-table --table-name ${table} >/dev/null 2>&1; then
        db create-table --cli-input-json "$(jq '.TableName = "${table}"' ${go-sync}/share/go-sync/table.json)" >/dev/null
        db update-time-to-live --table-name ${table} \
          --time-to-live-specification "Enabled=true, AttributeName=ExpirationTime" >/dev/null
      fi
    '';
  };

  systemd.services.brave-sync = {
    description = "Brave sync server";
    wantedBy = [ "multi-user.target" ];
    requires = [ "brave-sync-table.service" "redis-brave-sync.service" ];
    after = [ "brave-sync-table.service" "redis-brave-sync.service" ];
    environment = aws // {
      # "local" makes it talk to one Redis rather than a cluster.
      ENV = "local";
      AWS_ENDPOINT = endpoint;
      TABLE_NAME = table;
      REDIS_URL = "127.0.0.1:${toString redisPort}";
    };
    serviceConfig = {
      ExecStart = "${go-sync}/bin/go-sync";
      DynamicUser = true;
      Restart = "on-failure";
    };
  };

  services.caddy.virtualHosts."${site}:${toString httpsPort}".extraConfig = ''
    tls /var/lib/home-tls/server.crt /var/lib/home-tls/server.key
    reverse_proxy 127.0.0.1:${toString syncPort}
  '';
  networking.firewall.allowedTCPPorts = [ httpsPort ];
}
