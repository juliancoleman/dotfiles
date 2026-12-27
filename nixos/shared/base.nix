# What every host needs, with or without a screen: login, Nix, and the home services.
# The desktop session and its apps are in system.nix, which builds on this.
{ lib, pkgs, ... }:
{
  # ── Time ──
  time.timeZone = "America/Denver";

  # ── SSH ──
  # Keys only. The keys are declared here so every host accepts them without a password ever being needed
  # to put one in place.
  services.openssh = {
    enable = true;
    settings = {
      PermitRootLogin = "no";
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
    };
  };
  # OpenSSH's own agent rather than the keyring's. A key joins it the first time it is used.
  services.gnome.gcr-ssh-agent.enable = false;
  programs.ssh = {
    startAgent = true;
    extraConfig = "AddKeysToAgent yes";
    # 10.6p2 (2026-11-05) is a security release that the pinned nixpkgs does not carry yet. The server,
    # the agent and `ssh` use it; this steps aside by itself once nixpkgs is at or past that version.
    package =
      if lib.versionOlder pkgs.openssh.version "10.6p2" then
        pkgs.openssh.overrideAttrs (old: rec {
          version = "10.6p2";
          src = pkgs.fetchurl {
            url = "mirror://openbsd/OpenSSH/portable/openssh-${version}.tar.gz";
            hash = "sha256-muRIcgkM8vBrPPn/FH5/FvMJZxNAdj7S+ZJIOYrinVs=";
          };
        })
      else
        pkgs.openssh;
  };

  # ── Fish ──
  programs.fish.enable = true;

  # ── User ──
  users.users.julian = {
    shell = pkgs.fish;
    isNormalUser = true;
    extraGroups = [ "wheel" "video" "render" ];
    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIKTAb71YzUdWLk+hh7H9ebO/MMibcBc50uQ1jkuvPpwP"
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAINL3Z21QY/cIzOG9JP+mtcoFpvCUJT1U3SVWDWd0x+xW julian@macbook-pro"
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDxF/F6bhTxPDpVXpaEFL5B7PEiqYyfS7Tsito2TAL5x julian@desktop"
    ];
  };

  # ── Home services (what every machine needs to use them) ──
  # The MacBook serves contacts and calendar at https://macbook-pro.local (hosts/macbook/services.nix).
  # That name resolves over mDNS, and its certificate comes from the MacBook's own one-certificate CA.
  services.avahi = {
    enable = true;
    nssmdns4 = true;
  };
  security.pki.certificateFiles = [ ../hosts/macbook/home-ca.crt ];

  # ── Vault and game-save sync ──
  # Syncthing keeps ~/obsidian-vault and ~/game-saves the same on every machine. It stays on the home
  # network: no public discovery servers, relays or port mapping. Devices and folders are paired in the
  # GUI (http://127.0.0.1:8384) and kept as paired.
  services.syncthing = {
    enable = true;
    user = "julian";
    dataDir = "/home/julian";
    configDir = "/home/julian/.config/syncthing";
    openDefaultPorts = true;
    overrideDevices = false;
    overrideFolders = false;
    settings.options = {
      globalAnnounceEnabled = false;
      relaysEnabled = false;
      natEnabled = false;
      urAccepted = -1;
      crashReportingEnabled = false;
    };
  };

  # ── NAS ──
  # The drive on the router, mounted when something looks into /mnt/nas. Its login is not in the repo:
  # /var/lib/secrets/nas.credentials holds two lines, username=… and password=…, mode 600.
  systemd.tmpfiles.settings."10-secrets"."/var/lib/secrets".d = { mode = "0751"; user = "root"; group = "root"; };
  fileSystems."/mnt/nas" = {
    device = "//192.168.0.1/H";
    fsType = "cifs";
    options = [
      "credentials=/var/lib/secrets/nas.credentials"
      # The router's file server speaks SMB 2.0 and nothing newer; the kernel's default asks for 2.1+.
      "vers=2.0"
      "noauto"
      "nofail"
      "x-systemd.automount"
      "x-systemd.idle-timeout=10min"
      "x-systemd.mount-timeout=20s"
      "uid=julian"
      "gid=users"
      "file_mode=0600"
      "dir_mode=0700"
    ];
  };

  # ── Nix settings ──
  nixpkgs.config.allowUnfree = true;
  nix.settings.experimental-features = [ "nix-command" "flakes" ];
  # Everything comes from the flake; no channels.
  nix.channel.enable = false;

  # ── Generation pruning ──
  # A week of generations stays to roll back to; older ones and what only they used are collected daily.
  nix.gc = {
    automatic = true;
    dates = "daily";
    options = "--delete-older-than 7d";
  };
  boot.loader.systemd-boot.configurationLimit = 10;
}
