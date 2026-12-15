# Desktop host — Nvidia GTX 1080, B450 Tomahawk Max, dual SSD
{ config, lib, pkgs, ... }:
let
  # PCSX2 overlay: patches assertion crash (FQC=0 on VIF FIFO READ) and
  # signal handler robustness (sigaltstack for SIGSEGV during JIT execution).
  pcsx2Overlay = import ../../overlays/pcsx2.nix;
in
{
  nixpkgs.overlays = [ pcsx2Overlay ];

  imports = [
    ./hardware-configuration.nix
    ./steam-mount.nix
    ../../shared/system.nix
  ];

  # ── Boot ──
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;
  boot.kernelPackages = pkgs.linuxPackages_6_18;
  # Expose the sensor/controller to QS's privileged, policy-gated fan helper.
  boot.kernelModules = [ "nct6775" ];
  # Bind nvidia-drm before userspace. Otherwise greetd can start niri while simpledrm (card0) is still
  # the only GPU; nvidia then replaces it and niri is left with no renderer (blank session).
  boot.initrd.kernelModules = [ "nvidia" "nvidia_modeset" "nvidia_uvm" "nvidia_drm" ];

  # ── Networking ──
  networking.hostName = "desktop";
  networking.networkmanager.enable = true;

  # ── Nvidia GTX 1080 ──
  hardware.nvidia = {
    modesetting.enable = true;
    open = false;
    package = config.boot.kernelPackages.nvidiaPackages.legacy_580;
    nvidiaSettings = true;
  };
  hardware.graphics.enable = true;
  hardware.graphics.enable32Bit = true;
  services.xserver.videoDrivers = [ "nvidia" ];

  # The driver never returns niri's freed buffers to the VRAM pool: over days niri grows from ~20 MiB to
  # several GiB, until Xwayland cannot allocate a buffer and X11 games freeze on their last frame. NVIDIA
  # ships this setting for Hyprland, kwin, mutter and wlroots, but not for niri.
  # https://github.com/niri-wm/niri/wiki/Nvidia
  environment.etc."nvidia/nvidia-application-profiles-rc.d/50-niri-vram.json".text = builtins.toJSON {
    rules = [{
      pattern = { feature = "procname"; matches = "niri"; };
      profile = "Limit Free Buffer Pool On Wayland Compositors";
    }];
    profiles = [{
      name = "Limit Free Buffer Pool On Wayland Compositors";
      settings = [{ key = "GLVidHeapReuseRatio"; value = 0; }];
    }];
  };

  # Steam and the WhatsApp launcher below are X11 clients; niri starts xwayland-satellite for them when
  # it finds it on PATH.
  programs.xwayland.enable = true;

  environment.sessionVariables = {
    GBM_BACKEND = "nvidia-drm";
    __GLX_VENDOR_LIBRARY_NAME = "nvidia";
    NIXOS_OZONE_WL = "1";
  };

  # ── Steam + gaming ──
  programs.steam.enable = true;

  # ── Local LLM runtime ──
  # GTX 1080: Nixpkgs CUDA builds target newer SMs; use Vulkan for Pascal GPU offload. Expose on LAN for
  # laptop clients while keeping the model store on the desktop.
  services.ollama = {
    enable = true;
    package = pkgs.ollama-vulkan;
    host = "0.0.0.0";
    port = 11434;
    openFirewall = true;
  };

  # ── Desktop-only packages ──
  environment.systemPackages = with pkgs; [
    lm_sensors
    llama-cpp
    pcsx2
    spotify
    xwayland-satellite
    # Not in the binary cache: it and its pinned wxwidgets compile here (long build); the wrapper
    # around it does not rebuild it.
    # On the NVIDIA driver under Wayland its 3D view (plate, models, slice preview) can stay a blank
    # white panel. Upstream (https://github.com/bambulab/BambuStudio/issues/7338) draws it with
    # Mesa's Zink instead (OpenGL on top of Vulkan, still on the card); that is what this wrapper sets.
    # Seen here 2026-12-13: windows started this way mostly showed the view, sometimes only after a
    # click in it, and one stayed blank until it was closed and opened again with no other Bambu
    # Studio window open. So this helps but is not proven to be the whole fix; which of the four
    # settings are needed was not narrowed down either.
    (symlinkJoin {
      name = "${bambu-studio.name}-zink";
      paths = [ bambu-studio ];
      nativeBuildInputs = [ makeWrapper ];
      postBuild = ''
        wrapProgram $out/bin/bambu-studio \
          --set __GLX_VENDOR_LIBRARY_NAME mesa \
          --set __EGL_VENDOR_LIBRARY_FILENAMES /run/opengl-driver/share/glvnd/egl_vendor.d/50_mesa.json \
          --set MESA_LOADER_DRIVER_OVERRIDE zink \
          --set GALLIUM_DRIVER zink
      '';
    })
  ];

  # Bambu Studio finds a printer on the network by the announcements the printer sends (SSDP, to UDP 1990
  # by multicast and UDP 2021 by broadcast). Everything after that is the desktop calling the printer.
  networking.firewall.allowedUDPPorts = [ 1990 2021 ];

  # ── Fans ──
  # Discovery mode: the shell's helper finds the nct6797 headers itself and guards with k10temp. The
  # GTX 1080's fan comes too, through NVML (`fanControl.nvidia.enable` follows the "nvidia" video driver),
  # guarded by the card's own temperature. No X server here, so nvidia-settings cannot set it.
  services.qs.fanControl = {
    enable = true;
    users = [ "julian" ];
  };

  # ── EGL library path for Electron apps on Nvidia ──
  environment.variables.LD_LIBRARY_PATH = [
    "${pkgs.curl.out}/lib"
    "${pkgs.libglvnd}/lib"
    "${config.hardware.nvidia.package}/lib"
  ];

  # WhatsApp via XWayland on Nvidia.
  home-manager.users.julian = { pkgs, lib, config, ... }: {
    home.packages = [ pkgs.whatsapp-electron ];

    # A burst of GPU errors is how the desktop's two freezes began (2026-11-26 and 27: some 330 `Xid` lines
    # within one second, on every program's channel at once). Electron apps were taken off the graphics
    # card for it, and put back on 2026-12-15 (HOME-72); this says so at once if a burst comes again. Single
    # errors, which hit a program in its first seconds and nothing else, are left to the weekly disk check.
    systemd.user.services.gpu-error-watch = {
      Unit = {
        Description = "Notify on a burst of NVIDIA Xid errors";
        PartOf = [ "graphical-session.target" ];
        After = [ "graphical-session.target" ];
      };
      Service = {
        ExecStart = pkgs.writeShellScript "gpu-error-watch" ''
          last= n=0
          ${pkgs.systemd}/bin/journalctl -k -f -n 0 -o short-unix --grep 'NVRM: Xid' | while read -r stamp _; do
            second=''${stamp%.*}
            if [ "$second" = "$last" ]; then n=$((n + 1)); else last=$second n=1; fi
            if [ "$n" -eq 10 ]; then
              at=$(${pkgs.coreutils}/bin/date -d "@$second" '+%F %T')
              echo "burst: 10 or more Xid lines in the second $at"
              ${pkgs.libnotify}/bin/notify-send -u critical -a "GPU" "GPU errors in a burst" \
                "10 or more NVIDIA Xid errors in one second at $at. The November freezes began like this; Electron apps went back on the card on 2026-12-15 (HOME-72)."
            fi
          done
        '';
        Restart = "always";
        RestartSec = "5s";
      };
      Install.WantedBy = [ "graphical-session.target" ];
    };

    # omp's long-term memory, kept and worked on this machine: finished turns are stored in a local
    # database and what is relevant is recalled into a new session's first turn. A model on the computer
    # (815 MB, fetched once with `omp tiny-models download lfm2-1.2b`) does the extracting, and the empty
    # fallback chain keeps it from ever falling through to a paid one. One bank for everything: sessions
    # here start in many directories and are all about the same household. Desktop only until it has been
    # seen to work; not retroactive (the backend that reads past sessions, `local`, uses the default
    # model). Tried first 2026-12-14.
    programs.omp.settings = {
      memory.backend = "mnemopi";
      mnemopi.scoping = "global";
      modelRoles.memory = "local/lfm2-1.2b";
      retry.fallbackChains.memory = [ ];
    };

    # Official Signal AppImage — self-updating; avoids stale nixpkgs auth failures. x86_64 only.
    home.activation.installSignalAppImage = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      set -eu
      mkdir -p "$HOME/.local/opt/signal"
      APPIMAGE="$HOME/.local/opt/signal/signal-desktop.AppImage"
      if [ ! -f "$APPIMAGE" ]; then
        ${pkgs.curl}/bin/curl -fsSL -o "$APPIMAGE" https://updates.signal.org/desktop/signal-desktop.AppImage
        chmod +x "$APPIMAGE"
      fi
    '';

    home.file.".local/bin/signal-desktop" = {
      executable = true;
      text = ''
        #!/bin/sh
        exec ${pkgs.appimage-run}/bin/appimage-run         "$HOME/.local/opt/signal/signal-desktop.AppImage"         --password-store=gnome-libsecret         "$@"
      '';
    };

    # The AppImage keeps its icon inside itself, where no launcher looks; this one is from Signal's source.
    xdg.dataFile."icons/hicolor/512x512/apps/signal-desktop.png".source = pkgs.fetchurl {
      url = "https://raw.githubusercontent.com/signalapp/Signal-Desktop/01e59719454fec204b3f7902fb663d68419848c9/build/icons/png/512x512.png";
      hash = "sha256-OxYUu6Y2KX8c14cBvuS8DcYY+gsC2lx6TEXtGYR4kRQ=";
    };

    xdg.dataFile."applications/signal-desktop.desktop".text = ''
      [Desktop Entry]
      Type=Application
      Name=Signal
      Comment=Private messenger
      Exec=signal-desktop %U
      Icon=signal-desktop
      Categories=Network;InstantMessaging;
      Terminal=false
      StartupWMClass=Signal
    '';

    home.file.".local/bin/whatsapp-launch" = {
      executable = true;
      text = ''
        #!/bin/sh
        export NIXOS_OZONE_WL=0
        export DISPLAY="''${DISPLAY:-:0}"
        exec ${pkgs.whatsapp-electron}/bin/whatsapp-electron --ozone-platform=x11 "$@"
      '';
    };

    # Same file name as the package's own entry, so this replaces it instead of listing WhatsApp twice.
    xdg.dataFile."applications/com.github.dagmoller.whatsapp-electron.desktop".text = ''
      [Desktop Entry]
      Type=Application
      Name=WhatsApp
      Comment=WhatsApp Desktop
      Exec=whatsapp-launch %U
      Icon=whatsapp
      Categories=Network;InstantMessaging;
      Terminal=false
      StartupWMClass=com.github.dagmoller.whatsapp-electron
    '';

    # Steam's CEF UI must use XWayland; native Ozone Wayland can map a blank window.
    xdg.dataFile."applications/steam.desktop".text = ''
      [Desktop Entry]
      Type=Application
      Name=Steam
      Exec=${pkgs.coreutils}/bin/env NIXOS_OZONE_WL=0 steam -cef-disable-gpu %U
      Icon=steam
      Categories=Game;
      Terminal=false
      MimeType=x-scheme-handler/steam;
    '';
  };

  # ── Console ──
  console = {
    earlySetup = true;
    font = "${pkgs.terminus_font}/share/consolefonts/ter-v16n.psf.gz";
    packages = with pkgs; [ terminus_font ];
    keyMap = "us";
  };

  system.stateVersion = "25.11";
}
