# Home server: Beelink Mini S12 Pro (Intel N100, 16 GB RAM, 512 GB SSD). Always on, no desktop session.
{ pkgs, ... }:
{
  imports = [
    ./hardware-configuration.nix
    ../../shared/base.nix
  ];

  # ── Boot ──
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  # ── Disk encryption ──
  # The root partition is LUKS2, unlocked by the TPM together with a PIN, so a start always waits for
  # someone at the keyboard and the disk opens in no other machine. The PIN is enrolled by hand:
  #   sudo systemd-cryptenroll --tpm2-device=auto --tpm2-with-pin=yes --tpm2-pcrs= /dev/disk/by-partlabel/cryptroot
  # Without a usable TPM it asks for the disk's own passphrase, which stays valid.
  boot.initrd.luks.devices.cryptroot = {
    device = "/dev/disk/by-partlabel/cryptroot";
    allowDiscards = true;
    crypttabExtraOpts = [ "tpm2-device=auto" ];
  };
  # The root filesystem appears only once the PIN is typed; do not give up on it after 90 s.
  boot.initrd.systemd.settings.Manager.DefaultDeviceTimeoutSec = "infinity";

  # ── Networking ──
  networking.hostName = "server";
  services.tailscale.enable = true;
  # Other devices find it as server.local, whatever address DHCP hands it.
  services.avahi.settings.publish = {
    disable-publishing = false;
    publish-addresses = true;
  };

  environment.systemPackages = with pkgs; [
    btop
    git
    jq
    neovim
    ripgrep
  ];

  system.stateVersion = "27.05";
}
