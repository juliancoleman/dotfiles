{ self }:
{
  config,
  lib,
  pkgs,
  ...
}:

let
  inherit (lib) mkEnableOption mkIf mkOption types;
  cfg = config.services.qs;
  fans = cfg.fanControl;
  packages = self.packages.${pkgs.stdenv.hostPlatform.system};
  socketPath = "/run/qs-fan-helper.sock";
  fanGroup = "qs-fans";

  # While this marker exists GeoClue refuses to start, so nothing on the system can look up its location.
  locationOffMarker = "/var/lib/qs/location-off";
  systemctl = "${pkgs.systemd}/bin/systemctl";
  whereAmI = pkgs.writeShellScriptBin "where-am-i" ''
    exec ${config.services.geoclue2.package}/libexec/geoclue-2.0/demos/where-am-i "$@"
  '';

  policy = {
    schemaVersion = 3;
    inherit (fans) leaseSeconds renewalSeconds defaultMinimumPercent thermal devices;
  };
  helperArgs = lib.optionals fans.nvidia.enable [ "--nvml" fans.nvidia.library ];

  channelType = types.submodule {
    options = {
      name = mkOption {
        type = types.str;
        description = "Stable user-facing name for this fan header.";
      };
      channel = mkOption {
        type = types.ints.between 1 16;
        description = "One-based hwmon PWM channel number.";
      };
      minimumPercent = mkOption {
        type = types.ints.between 0 100;
        description = "Lowest manual duty cycle allowed for this channel.";
      };
    };
  };

  sensorType = types.submodule {
    options = {
      identity = mkOption {
        type = types.str;
        description = "Stable hwmon identity providing the safety temperature.";
      };
      input = mkOption {
        type = types.ints.between 1 64;
        description = "One-based hwmon temperature input number.";
      };
      warningCelsius = mkOption {
        type = types.number;
        description = "Temperature at which the helper begins warning.";
      };
      criticalCelsius = mkOption {
        type = types.number;
        description = "Temperature at which manual control is revoked and every fan returns to firmware control.";
      };
    };
  };

  deviceType = types.submodule {
    options = {
      identity = mkOption {
        type = types.str;
        description = "Stable hwmon identity (`/sys/class/hwmon/*/name`) of the fan controller, never a raw sysfs path.";
      };
      channels = mkOption {
        type = types.nonEmptyListOf channelType;
        description = "Explicitly allowed PWM channels and their safe minimums.";
      };
      thermalSensors = mkOption {
        type = types.nonEmptyListOf sensorType;
        description = "Temperature sensors that guard manual fan control.";
      };
    };
  };
in
{
  options.services.qs = {
    enable = mkEnableOption "the QS system integration";

    package = mkOption {
      type = types.package;
      default = packages.default;
      defaultText = lib.literalExpression "self.packages.\${pkgs.stdenv.hostPlatform.system}.default";
      description = "QS package installed system-wide.";
    };

    wallpaper = mkOption {
      type = types.nullOr types.path;
      default = null;
      example = lib.literalExpression "./wallpaper.jpg";
      description = "Optional immutable wallpaper exposed at /etc/qs/wallpaper for user configuration.";
    };

    locationServices.enable = mkEnableOption "GeoClue location services with a system-wide on/off switch in the shell";

    lock.enable = mkEnableOption ''
      what the shell's lock screen (Home Manager's `programs.qs.lock`) needs from the system: the PAM
      service `qs-lock` its password check runs against, and a unit that has every session lock before the
      computer sleeps'';

    greeter = {
      enable = mkEnableOption ''
        the shell's login screen: the lock screen's face, with greetd checking the password. This only
        provides the program (`services.qs.greeter.program`); running it full screen in a compositor as
        greetd's default session is the configuration's part'';

      user = mkOption {
        type = types.str;
        example = "alice";
        description = "The user the login screen logs in; it shows no user picker.";
      };

      session = mkOption {
        type = types.nonEmptyListOf types.str;
        example = lib.literalExpression ''[ "${pkgs.niri}/bin/niri-session" ]'';
        description = "The command greetd starts once the password is accepted.";
      };

      sessionEnvironment = mkOption {
        type = types.listOf types.str;
        default = [ "XDG_SESSION_TYPE=wayland" ];
        description = "`NAME=value` entries added to the session's environment.";
      };

      program = mkOption {
        type = types.path;
        readOnly = true;
        description = "The login screen, to be spawned inside the greeter's compositor.";
      };
    };

    fanControl = {
      enable = mkEnableOption "manual fan control from the shell through a fail-safe root helper";

      package = mkOption {
        type = types.package;
        default = packages.fan-helper;
        defaultText = lib.literalExpression "self.packages.\${pkgs.stdenv.hostPlatform.system}.fan-helper";
        description = "Package containing bin/qs-fan-helper.";
      };

      users = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = "Users added to the `${fanGroup}` group, which may connect to the helper socket.";
      };

      leaseSeconds = mkOption {
        type = types.ints.between 2 30;
        default = 5;
        description = "Seconds of client silence after which every fan returns to firmware control.";
      };

      renewalSeconds = mkOption {
        type = types.ints.positive;
        default = 2;
        description = "Interval at which the shell renews its lease.";
      };

      defaultMinimumPercent = mkOption {
        type = types.ints.between 0 100;
        default = 0;
        description = "Lowest manual duty cycle for discovered fans. 0 lets a fan be stopped.";
      };

      thermal = {
        warningCelsius = mkOption {
          type = types.number;
          default = 85;
          description = "Temperature on any discovered CPU/GPU sensor at which the helper logs a warning.";
        };
        criticalCelsius = mkOption {
          type = types.number;
          default = 95;
          description = "Temperature on any discovered CPU/GPU sensor at which every fan returns to firmware control.";
        };
      };

      devices = mkOption {
        type = types.listOf deviceType;
        default = [ ];
        description = ''
          Explicit per-host allowlist. Empty (the default) means the helper discovers every hwmon PWM
          channel with a spinning fan, remembers each channel's firmware mode as its "auto", and guards
          manual control with every k10temp/coretemp/zenpower/cpu_thermal/soc_thermal/amdgpu input.
        '';
      };

      nvidia = {
        enable = mkOption {
          type = types.bool;
          default = builtins.elem "nvidia" config.services.xserver.videoDrivers;
          defaultText = lib.literalExpression ''builtins.elem "nvidia" config.services.xserver.videoDrivers'';
          description = ''
            Also drive the fans of NVIDIA GPUs, through the driver's NVML, with the same lease, thermal
            guard (each GPU's own temperature, up to its slowdown temperature) and return to the driver's
            own curve. The driver takes a fan command only from a caller holding CAP_SYS_ADMIN, so this
            leaves the helper that one capability (raised only around those commands) and the NVIDIA
            device nodes.
          '';
        };
        library = mkOption {
          type = types.path;
          default = "${config.hardware.nvidia.package}/lib/libnvidia-ml.so.1";
          defaultText = lib.literalExpression ''"''${config.hardware.nvidia.package}/lib/libnvidia-ml.so.1"'';
          description = "NVML of the installed driver, loaded by the helper at run time.";
        };
      };
    };
  };

  config = mkIf cfg.enable (lib.mkMerge [
    {
      environment.systemPackages = [ cfg.package ];
      # Battery state in the shell comes from UPower.
      services.upower.enable = true;
      # The shell writes the screen and keyboard backlights directly; members of `video` may set them. It also
      # paints DualSense and DualSense Edge lightbars (hid-playstation's `inputN:rgb:indicator`), which any
      # local user may.
      services.udev.extraRules = ''
        ACTION=="add", SUBSYSTEM=="backlight", RUN+="${pkgs.coreutils}/bin/chgrp video /sys%p/brightness", RUN+="${pkgs.coreutils}/bin/chmod g+w /sys%p/brightness"
        ACTION=="add", SUBSYSTEM=="leds", KERNEL=="*kbd_backlight", RUN+="${pkgs.coreutils}/bin/chgrp video /sys%p/brightness", RUN+="${pkgs.coreutils}/bin/chmod g+w /sys%p/brightness"
        ACTION=="add", SUBSYSTEM=="leds", KERNEL=="input*:rgb:indicator", KERNELS=="*:054C:0CE6.*|*:054C:0DF2.*", RUN+="${pkgs.coreutils}/bin/chgrp users /sys%p/multi_intensity", RUN+="${pkgs.coreutils}/bin/chmod g+w /sys%p/multi_intensity"
      '';
      environment.etc."qs/wallpaper" = mkIf (cfg.wallpaper != null) {
        source = cfg.wallpaper;
      };
    }

    (mkIf cfg.lock.enable {
      security.pam.services.qs-lock = { };

      # Sleep waits for this: every session is asked to lock (logind's Lock signal, which qs-lock hears), and
      # each graphical one is given up to three seconds to report that it is (LockedHint, which the
      # compositor sets once the lock holds). So the lid, the Sleep button and idle sleep all wake to a lock.
      systemd.services.qs-lock-before-sleep = {
        description = "Lock every session before sleep";
        before = [ "sleep.target" ];
        wantedBy = [ "sleep.target" ];
        path = [ pkgs.systemd pkgs.coreutils pkgs.gawk ];
        serviceConfig.Type = "oneshot";
        script = ''
          loginctl lock-sessions
          for try in $(seq 30); do
            waiting=no
            for session in $(loginctl list-sessions --no-legend | awk '{ print $1 }'); do
              [ "$(loginctl show-session "$session" -p Type --value)" = wayland ] || continue
              [ "$(loginctl show-session "$session" -p Class --value)" = user ] || continue
              [ "$(loginctl show-session "$session" -p LockedHint --value)" = yes ] || waiting=yes
            done
            [ "$waiting" = no ] && exit 0
            sleep 0.1
          done
          exit 0
        '';
      };
    })

    (mkIf cfg.greeter.enable (
      let
        look = "/var/lib/qs-greeter/config.json";
        settings = "${config.users.users.${cfg.greeter.user}.home}/.config/qs/config.json";
      in
      {
        services.qs.greeter.program = pkgs.writeShellScript "qs-greeter" ''
          export QS_GREETER_USER=${lib.escapeShellArg cfg.greeter.user}
          export QS_GREETER_SESSION=${lib.escapeShellArg (builtins.toJSON cfg.greeter.session)}
          export QS_GREETER_ENVIRONMENT=${lib.escapeShellArg (builtins.toJSON cfg.greeter.sessionEnvironment)}
          export QS_CONFIG_FILE=${look}
          exec ${cfg.package}/bin/qs-greeter
        '';

        # The login screen runs as the greeter's user and cannot read the user's settings, so the part of
        # them its face follows (the clock, the theme, the screen-off time) is copied to where it can, at boot
        # and whenever the settings change. Nothing else in the file leaves the home directory.
        systemd.services.qs-greeter-look = {
          description = "Copy the shell's clock and theme settings for the login screen";
          wantedBy = [ "multi-user.target" ];
          before = [ "greetd.service" ];
          path = [ pkgs.jq pkgs.coreutils ];
          serviceConfig = {
            Type = "oneshot";
            StateDirectory = "qs-greeter";
            StateDirectoryMode = "0755";
          };
          script = ''
            [ -r ${lib.escapeShellArg settings} ] || exit 0
            jq '{ clock, theme, display: { screenOff: .display.screenOff } }' ${lib.escapeShellArg settings} > ${look}.new \
              && chmod 0644 ${look}.new && mv ${look}.new ${look}
          '';
        };
        systemd.paths.qs-greeter-look = {
          wantedBy = [ "multi-user.target" ];
          pathConfig.PathChanged = settings;
        };
      }
    ))

    (mkIf cfg.locationServices.enable {
      services.geoclue2 = {
        enable = true;
        appConfig."geoclue-where-am-i" = {
          isAllowed = true;
          isSystem = false;
        };
      };
      environment.systemPackages = [ whereAmI ];

      systemd.services.geoclue.unitConfig.ConditionPathExists = "!${locationOffMarker}";

      systemd.services.qs-location-off = {
        description = "Turn off location services";
        serviceConfig.Type = "oneshot";
        script = ''
          ${pkgs.coreutils}/bin/mkdir -p ${dirOf locationOffMarker}
          ${pkgs.coreutils}/bin/touch ${locationOffMarker}
          ${systemctl} stop geoclue.service
        '';
      };

      systemd.services.qs-location-on = {
        description = "Turn on location services";
        serviceConfig.Type = "oneshot";
        script = "${pkgs.coreutils}/bin/rm -f ${locationOffMarker}";
      };

      # The person at the machine may flip the switch without a password, and nothing else.
      security.polkit.extraConfig = ''
        polkit.addRule(function (action, subject) {
          if (action.id == "org.freedesktop.systemd1.manage-units"
              && (action.lookup("unit") == "qs-location-on.service" || action.lookup("unit") == "qs-location-off.service")
              && action.lookup("verb") == "start"
              && subject.local && subject.active) {
            return polkit.Result.YES;
          }
        });
      '';
    })

    (mkIf fans.enable {
      assertions = [
        {
          assertion = fans.renewalSeconds < fans.leaseSeconds;
          message = "services.qs.fanControl.renewalSeconds must be shorter than leaseSeconds";
        }
        {
          assertion = fans.thermal.warningCelsius < fans.thermal.criticalCelsius;
          message = "services.qs.fanControl.thermal.warningCelsius must be below criticalCelsius";
        }
        {
          assertion = lib.all (device: lib.all (sensor: sensor.warningCelsius < sensor.criticalCelsius) device.thermalSensors) fans.devices;
          message = "each QS fan warning temperature must be below its critical temperature";
        }
      ];

      users.groups.${fanGroup} = { };
      users.users = lib.genAttrs fans.users (_: {
        extraGroups = [ fanGroup ];
      });

      environment.etc."qs/fan-policy.json" = {
        mode = "0444";
        text = builtins.toJSON policy;
      };

      systemd.sockets.qs-fan-helper = {
        description = "QS fan control socket";
        wantedBy = [ "sockets.target" ];
        socketConfig = {
          ListenStream = socketPath;
          SocketUser = "root";
          SocketGroup = fanGroup;
          SocketMode = "0660";
          Accept = false;
        };
      };

      systemd.services.qs-fan-helper = {
        description = "QS fail-safe fan control helper";
        requires = [ "qs-fan-helper.socket" ];
        after = [ "qs-fan-helper.socket" ];
        restartTriggers = [ config.environment.etc."qs/fan-policy.json".source ];
        startLimitIntervalSec = 30;
        startLimitBurst = 5;
        serviceConfig = {
          ExecStart = lib.escapeShellArgs ([ (lib.getExe fans.package) ] ++ helperArgs);
          ExecStopPost = lib.escapeShellArgs ([ (lib.getExe fans.package) "--restore" ] ++ helperArgs);
          Restart = "on-failure";
          RestartSec = "2s";
          UMask = "0077";
          # Remembers each channel's firmware mode so `--restore` after a crash can put it back.
          RuntimeDirectory = "qs-fan-helper";
          RuntimeDirectoryMode = "0700";
          RuntimeDirectoryPreserve = true;

          AmbientCapabilities = "";
          # NVIDIA's driver checks CAP_SYS_ADMIN on every fan command; the helper keeps it out of its
          # effective set except around them.
          CapabilityBoundingSet = if fans.nvidia.enable then "CAP_SYS_ADMIN" else "";
          LockPersonality = true;
          MemoryDenyWriteExecute = true;
          NoNewPrivileges = true;
          # NVML speaks to /dev/nvidiactl and /dev/nvidiaN, which share the driver's major ("nvidia" in
          # /proc/devices); no other device is reachable.
          PrivateDevices = !fans.nvidia.enable;
          DevicePolicy = "closed";
          DeviceAllow = lib.optionals fans.nvidia.enable [ "char-nvidia rw" ];
          PrivateNetwork = true;
          PrivateTmp = true;
          ProtectClock = true;
          ProtectControlGroups = true;
          ProtectHome = true;
          ProtectHostname = true;
          ProtectKernelLogs = true;
          ProtectKernelModules = true;
          ProtectProc = "invisible";
          ProtectSystem = "strict";
          ReadOnlyPaths = [ "/sys" ];
          ReadWritePaths = [ "/sys/devices" ];
          RemoveIPC = true;
          RestrictAddressFamilies = [ "AF_UNIX" ];
          RestrictNamespaces = true;
          RestrictSUIDSGID = true;
          SystemCallArchitectures = "native";
          SystemCallFilter = [ "@system-service" ];
          SystemCallErrorNumber = "EPERM";
        };
      };
    })
  ]);
}
