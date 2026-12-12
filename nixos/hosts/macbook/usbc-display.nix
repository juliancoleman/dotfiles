# EXPERIMENT, not the MacBook's normal system: a display over USB-C.
#
# The released Asahi kernel sends a picture over HDMI only. Asahi's developer branch "fairydust" adds
# DisplayPort over USB-C; for the 14 and 16 inch MacBook Pros its device tree turns it on for one port,
# "USB-C Left Front" (t600x-j314-j316.dtsi: typec1, `displayport = <&dcpext1>`). The monitor's cable is in
# "USB-C Left Back", so usbc-display-left-back.patch moves it there: the one extra display controller
# serves one port, and after this it is that one. Asahi's feature table lists all of this as work in
# progress, and the branch is rebased without notice.
#
# This is its own host so that the normal one is untouched:
#   nixos-rebuild build --impure --flake .#macbook-pro-usbc     builds it, changes nothing
#   nixos-rebuild boot  --impure --flake .#macbook-pro-usbc     makes it what the next start runs
# BEFORE the second: sudo cp /boot/m1n1/boot.bin /boot/m1n1/boot.bin.good
# /boot/m1n1/boot.bin carries the device tree for every entry in the boot menu, the older ones too. If the
# laptop no longer reaches the boot menu, start macOS, mount the "EFI - NIXOS" partition and copy
# boot.bin.good over boot.bin. If it reaches the menu, an older entry starts the released kernel.
{ config, lib, ... }:
let
  asahi = config.hardware.asahi.pkgs;
  # The module's package takes no other source, so the kernel is put together here from the same parts:
  # its Asahi settings are reused as they are. This host's own patches (boot.kernelPatches) are not passed
  # along: NixOS adds them to a kernel built this way by itself, and twice does not apply.
  kernel = asahi.buildLinux {
    inherit (asahi) stdenv lib;
    pname = "linux-asahi";
    version = "7.3.8";
    modDirVersion = "7.3.8";
    extraMeta.branch = "7.3";
    src = asahi.fetchFromGitHub {
      owner = "AsahiLinux";
      repo = "linux";
      # fairydust as of 2026-12-07
      rev = "db9cdf3dbac359ab05efc0acb7e9745e076a0de5";
      hash = "sha256-5gs1Fnz3TtQblmdj29zX1cvjpUDbjJZh6bOshGq/zvo=";
    };
    kernelPatches = asahi.linux-asahi.kernel.kernelPatches ++ [
      {
        name = "usbc-display-left-back";
        patch = ./usbc-display-left-back.patch;
      }
    ];
  };
in
{
  boot.kernelPackages = lib.mkForce (lib.recurseIntoAttrs (asahi.linuxPackagesFor kernel));
}
