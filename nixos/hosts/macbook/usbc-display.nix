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
{ config, lib, pkgs, ... }:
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

  # A monitor already on the cable when the laptop starts is announced by the port's controller before the
  # display driver is there to hear it, and it is not announced again: the connector stays "disconnected"
  # (seen 2026-12-11) until the cable is pulled and put back. Detaching the port's driver and attaching it
  # again makes it announce what is plugged in. The controller itself is not reset by that, so the power
  # the monitor supplies stays; USB devices behind the port drop out for a second, which is why this
  # happens only when something is plugged in and no display was found, and before the login screen.
  systemd.services.usbc-display-coldplug = {
    description = "Announce a USB-C monitor that was attached before start";
    wantedBy = [ "multi-user.target" ];
    before = [ "greetd.service" ];
    path = [ pkgs.coreutils ];
    serviceConfig.Type = "oneshot";
    script = ''
      controller=0-0038 # "USB-C Left Back", the port usbc-display-left-back.patch gives the display to
      driver=/sys/bus/i2c/drivers/tps6598x
      for try in $(seq 30); do
        connector=$(echo /sys/class/drm/card*-DP-1)
        [ -e "$connector/status" ] && break
        sleep 1
      done
      [ -e "$connector/status" ] || exit 0
      [ "$(cat "$connector/status")" = connected ] && exit 0
      plugged=no
      for port in /sys/class/typec/port[0-9]; do
        case "$(readlink -f "$port/device")" in
          */$controller) [ -e "$port-partner" ] && plugged=yes ;;
        esac
      done
      [ "$plugged" = yes ] || exit 0
      echo "$controller" > "$driver/unbind"
      sleep 1
      echo "$controller" > "$driver/bind"
    '';
  };
}
