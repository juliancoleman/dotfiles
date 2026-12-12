# Login: greetd shows the shell's login screen, which is its lock screen's face (qs: greeter.qml). Nobody is
# logged in until the password is typed; PAM unlocks the keyring with it (modules/messaging.nix).
#
# If the login screen ever fails to come up: Ctrl+Alt+F2 is a text console to log in on, and
# `sudo nixos-rebuild switch --rollback` brings back the last configuration.
{ config, lib, pkgs, ... }:
let
  niri = lib.getExe config.programs.niri.package;
  cursor = "catppuccin-latte-light-cursors";

  # The greeter's compositor is niri with nothing in it but the login screen, on every screen: the
  # session's own compositor, so the screens come up the way they will after login. When the login
  # screen exits niri quits, which hands the seat back to greetd: to start the session if the password
  # was accepted, to start the login screen again if it ended any other way.
  greeterConfig = pkgs.writeText "greeter.kdl" ''
    input {
        keyboard {
            xkb {
                layout "us"
            }
        }
        touchpad {
            tap
            natural-scroll
        }
    }

    // The desktop's panel prefers 60Hz, as in the session's config.
    output "DP-2" {
        mode "2560x1440@165.000"
    }

    cursor {
        xcursor-theme "${cursor}"
        xcursor-size 24
    }

    hotkey-overlay {
        skip-at-startup
    }

    xwayland-satellite {
        off
    }

    prefer-no-csd

    layout {
        gaps 0
        focus-ring {
            off
        }
        border {
            off
        }
    }

    animations {
        off
    }

    // Nothing is bound: the greeter can't start or close anything.
    binds {
    }

    // A login screen that ends at once would be started again at once; three seconds between tries.
    spawn-at-startup "${pkgs.runtimeShell}" "-c" "${config.services.qs.greeter.program}; [ $SECONDS -lt 3 ] && sleep 3; ${niri} msg action quit --skip-confirmation"
  '';
in
{
  services.greetd.settings.default_session.command =
    "${pkgs.dbus}/bin/dbus-run-session ${niri} -c ${greeterConfig}";

  services.greetd.enable = true;

  services.qs.greeter = {
    enable = true;
    user = "julian";
    session = [ "${config.programs.niri.package}/bin/niri-session" ];
  };

  # The pointer over the login screen is the session's.
  environment.systemPackages = [ pkgs.catppuccin-cursors.latteLight ];
}
