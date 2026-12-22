# A display over USB-C, which is what lets the MacBook run closed on the monitor's one cable (picture,
# power, the monitor's USB ports and network).
#
# The released Asahi kernel sends a picture over HDMI only. Asahi's developer branch "fairydust" adds
# DisplayPort over USB-C; for the 14 and 16 inch MacBook Pros its device tree turns it on for one port,
# "USB-C Left Front" (t600x-j314-j316.dtsi: typec1, `displayport = <&dcpext1>`). The monitor's cable is in
# "USB-C Left Back", so usbc-display-left-back.patch moves it there: the one extra display controller
# serves one port, and after this it is that one. The other USB-C ports carry no picture.
#
# In use since 2026-12-11 (ViewSonic VP2768a-4K at 3840x2160, 60 Hz). Asahi's feature table lists this as
# work in progress and the branch is rebased without notice, so the source is pinned below and does not
# move with `nix flake update`: a newer one means a new rev and hash here, and a kernel build of about
# 25 minutes on the MacBook. Not tried: sleep with the monitor attached.
#
# The way back is the host `macbook-pro-released` (the released kernel; HDMI only):
#   sudo nixos-rebuild boot --impure --flake .#macbook-pro-released, then restart
# /boot/m1n1/boot.bin carries the device tree for every entry in the boot menu, the older ones too, and
# is rewritten for the kernel of whichever host was installed last. An older entry therefore starts its
# own kernel on the newest device tree: fine for getting in, not a full way back by itself.
{ config, lib, pkgs, ... }:
let
  asahi = config.hardware.asahi.pkgs;
  # The module's package takes no other source, so the kernel is put together here from the same parts:
  # its Asahi settings are reused as they are. This host's own patches (boot.kernelPatches) are not passed
  # along: NixOS adds them to a kernel built this way by itself, and twice does not apply.
  kernel = asahi.buildLinux {
    inherit (asahi) stdenv lib;
    pname = "linux-asahi";
    version = "7.3.10";
    modDirVersion = "7.3.10";
    extraMeta.branch = "7.3";
    src = asahi.fetchFromGitHub {
      owner = "AsahiLinux";
      repo = "linux";
      # fairydust as of 2026-12-21 (7.3.10, which has the fix for CVE-2026-145930)
      rev = "31f16a7e405993631cefda7a90e7c902f105b5f5";
      hash = "sha256-FEE6avgsWqFVTn75AePl//XuWR3QcAuFaz0jvU6ZEaw=";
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
