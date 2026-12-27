# The nightly backup to the NAS, encrypted before it leaves the machine. Other modules add their own data
# to its paths.
#
# The repository password is /var/lib/secrets/restic-password (`home-secret backup`), and the NAS login is
# /var/lib/secrets/nas.credentials; neither is in the repo.
{ config, lib, pkgs, ... }:
let
  # The NAS itself is mounted at /mnt/nas by shared/base.nix; this is its address, for reachability checks.
  nasAddress = builtins.elemAt (lib.splitString "/" config.fileSystems."/mnt/nas".device) 2;
in
{
  # The NAS only ever holds the repository.
  services.restic.backups.nas = {
    repository = "/mnt/nas/backups/${config.networking.hostName}";
    passwordFile = "/var/lib/secrets/restic-password";
    initialize = true;
    paths = [
      "/home/julian/obsidian-vault"
      # PCSX2 memory cards and other emulator saves, which Syncthing brings here from the desktop.
      "/home/julian/game-saves"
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
