{ config, lib, pkgs, inputs, ... }:
let
  wallpaper = ../niri/wallpapers/tj-holowaychuk-mist-over-banff-ave.jpg;
  # The session's helper scripts, on PATH under the names niri/config.kdl binds.
  script = name: pkgs.writeScriptBin "niri-${name}" (builtins.readFile (../niri + "/${name}.sh"));
  # The machine that hosts the home services, and its one-site certificate authority.
  server = "server.local";
  homeCa = ./home-ca.crt;
  open = "${pkgs.xdg-utils}/bin/xdg-open";
  # What opens in the editor. The shell sends any other text it can read there too (Launcher/Opener).
  textTypes = [
    "text/plain" "text/markdown" "text/csv" "text/tab-separated-values" "text/calendar" "text/x-log"
    "text/x-nix" "text/x-qml" "text/x-python" "text/x-python3" "text/rust" "text/x-go" "text/x-lua"
    "text/x-csrc" "text/x-chdr" "text/x-c++src" "text/x-c++hdr" "text/x-java" "text/x-kotlin" "text/x-ruby"
    "text/javascript" "application/javascript" "application/typescript" "text/css" "text/x-scss"
    "text/x-patch" "text/x-diff" "text/x-tex" "text/x-makefile" "text/x-cmake" "text/x-readme"
    "text/x-shellscript" "application/x-shellscript" "application/x-fishscript"
    "application/json" "application/toml" "application/yaml" "application/x-yaml" "application/xml" "text/xml"
    "application/sql" "application/x-desktop" "application/x-kdl"
  ];
  # Video and audio open in Brave: what yazi's "play" and anything else using xdg-open hands them to. Only the
  # formats Brave plays itself.
  mediaTypes = [
    "video/mp4" "video/webm" "video/ogg"
    "audio/mpeg" "audio/ogg" "audio/opus" "audio/flac" "audio/x-flac" "audio/wav" "audio/x-wav"
    "audio/mp4" "audio/x-m4a" "audio/webm"
  ];
  # Scheduled agent runs written as notes in the vault; see automations.sh.
  automations = pkgs.writeShellApplication {
    name = "automations";
    runtimeInputs = with pkgs; [ coreutils findutils gawk gnused systemd nettools ];
    text = builtins.readFile ./automations.sh;
  };
in
{
  home.username = "julian";
  home.homeDirectory = "/home/julian";
  home.stateVersion = "25.11";
  imports = [
    inputs.omp.homeManagerModules.default
    inputs.qs.homeManagerModules.default
    ./obsidian-plugins.nix
  ];
  # -- OMP --------------------------------------------------------
  # The module rewrites ~/.omp/agent/config.yml from these settings at every Home Manager activation
  # (each boot and each rebuild), so anything OMP saves there itself is lost, including that onboarding
  # was finished. The wizard is turned off here instead; `omp setup` still runs it by hand.
  programs.omp = {
    enable = true;
    settings.startup = {
      quiet = true;
      setupWizard = false;
    };
  };
  # What every session is told before it starts: a note in the vault, so it is private, the same on both
  # computers (Syncthing), and Julian can read and change it. omp reads its user-level AGENTS.md from
  # here; a link straight to the note keeps the note the only copy. Memories proper are off
  # (`memory.backend`), see the tracker's issue on sharing them.
  home.file.".omp/agent/AGENTS.md".source =
    config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/obsidian-vault/Home setup/Assistant.md";
  # ── Shell ──────────────────────────────────────────────────────
  programs.fish = {
    enable = true;
    plugins = [
      {
        name = "foreign-env";
        src = pkgs.fishPlugins.foreign-env.src;
      }
    ];
    # Aliases (from config.fish.backup personal section)
    shellAliases = {
      gg = "lazygit";
      t = "tar -czf";
      ls = "eza";   # we almost never want to use coreutils ls
      cd = "z";     # we almost never want to use coreutils cd
    };
    interactiveShellInit = ''
      # Disable the fish greeting
      set -g fish_greeting
    '';
    # Custom functions (from conf.d/ and functions/)
    functions = {
      # Override eza with --icons (from conf.d/eza.fish)
      eza = "command eza $argv --icons";
      # Custom lambda prompt (from functions/fish_prompt.fish)
      fish_prompt = ''
        set -l __last_command_exit_status $status
        if not set -q -g __fish_arrow_functions_defined
          set -g __fish_arrow_functions_defined
          function _git_branch_name
            set -l branch (git symbolic-ref --quiet HEAD 2>/dev/null)
            if set -q branch[1]
              echo (string replace -r '^refs/heads/' ''' $branch)
            else
              echo (git rev-parse --short HEAD 2>/dev/null)
            end
          end
          function _is_git_dirty
            not command git diff-index --cached --quiet HEAD -- &>/dev/null
            or not command git diff --no-ext-diff --quiet --exit-code &>/dev/null
          end
          function _is_git_repo
            type -q git
            or return 1
            git rev-parse --git-dir >/dev/null 2>&1
          end
          function _repo_branch_name
            _$argv[1]_branch_name
          end
          function _is_repo_dirty
            _is_$argv[1]_dirty
          end
          function _repo_type
            if _is_git_repo
              echo git
              return 0
            end
            return 1
          end
        end
        set -l cyan (set_color -o cyan)
        set -l yellow (set_color -o yellow)
        set -l red (set_color -o red)
        set -l green (set_color -o green)
        set -l blue (set_color -o blue)
        set -l normal (set_color normal)
        set -l arrow_color "$green"
        if test $__last_command_exit_status != 0
          set arrow_color "$red"
        end
        set -l lambda (printf "\u03bb")
        set -l arrow "$arrow_color\n$lambda "
        if fish_is_root_user
          set arrow_color "$red"
          set arrow "$arrow_color\n# "
        end
        set -l cwd $cyan (prompt_pwd | path basename)
        set -l repo_info
        if set -l repo_type (_repo_type)
          set -l repo_branch $red(_repo_branch_name $repo_type)
          set repo_info "$blue $repo_type:($repo_branch$blue)"
          if _is_repo_dirty $repo_type
            set -l dirty "$yellow x"
            set repo_info "$repo_info$dirty"
          end
        end
        echo -n -s -e $cwd $repo_info $normal $arrow
      '';
    };
  };
  # ── Completion / tool integrations (native home-manager) ──────
  programs.zoxide.enable = true;
  programs.carapace.enable = true;
  programs.pay-respects.enable = true;
  # ── Font rendering ─────────────────────────────────────────────
  fonts.fontconfig = {
    antialiasing = true;
    hinting = "full";
  };
  # ── Packages ───────────────────────────────────────────────────
  home.packages = with pkgs; [
    brave
    catppuccin-cursors.latteLight
    lock
    automations
    (script "open-usb")
    (script "screenshot")
    (script "screenshot-region")
    (script "screenshot-window")
    (script "record-toggle")
    (script "lid")
  ];

  # ── Automations ────────────────────────────────────────────────
  # One unattended agent run. It may look at everything the user can and write a report into the vault,
  # and nothing else: no root (sudo is refused), every folder read-only but the vault's "Home setup", the
  # tracker's issues (to add one when something needs doing), the agent's own state and caches.
  systemd.user.services."automation@" = {
    Unit.Description = "Automation: %I";
    Service = {
      Type = "oneshot";
      ExecStart = ''${automations}/bin/automations exec "%I"'';
      Environment = "PATH=/etc/profiles/per-user/%u/bin:/run/current-system/sw/bin";
      TimeoutStartSec = "45min";
      NoNewPrivileges = true;
      ProtectSystem = "strict";
      ProtectHome = "read-only";
      PrivateTmp = true;
      StateDirectory = "automations";
      ReadWritePaths = [
        "%h/.omp" "%h/.cache" ''-"%h/obsidian-vault/Home setup"'' ''-"%h/obsidian-vault/Tracker/Issues"''
      ];
    };
  };
  # Every quarter hour: start whichever automations are due on this machine, one after the other.
  systemd.user.services.automations = {
    Unit.Description = "Run the vault's automations that are due";
    Service = {
      Type = "oneshot";
      ExecStart = "${automations}/bin/automations due";
      TimeoutStartSec = "infinity";
    };
  };
  systemd.user.timers.automations = {
    Unit.Description = "Check the vault's automations";
    Timer = {
      OnCalendar = "*:0/15";
      Persistent = true;
    };
    Install.WantedBy = [ "timers.target" ];
  };
  # ── Home services ──────────────────────────────────────────────
  # In the launcher by name, so no address or port has to be remembered.
  xdg.desktopEntries = {
    home-photos = {
      name = "Photos";
      genericName = "Immich photo library";
      exec = "${open} https://${server}:8443/";
      icon = "image-x-generic";
    };
    home-services = {
      name = "Home services";
      genericName = "Photos, calendars, contacts";
      exec = "${open} https://${server}/";
      icon = "network-server";
    };
    # The file manager is yazi, in a terminal window; this is also what opens when an app shows a folder.
    # Closing that window should just close it, not ask about the program still running in it.
    files = {
      name = "Files";
      genericName = "File manager";
      exec = "ghostty --confirm-close-surface=false -e yazi %f";
      icon = "folder";
      mimeType = [ "inode/directory" ];
    };
    # Text opens in Neovim, in a terminal window: what a file manager, a browser or the shell hands a text
    # file to. Also Neovim's place in the launcher, which lists no terminal apps.
    editor = {
      name = "Neovim";
      genericName = "Text editor";
      exec = "ghostty -e nvim %F";
      icon = "nvim";
      mimeType = textTypes;
    };
    # The OnlyKey app ships no launcher entry of its own.
    onlykey = {
      name = "OnlyKey";
      genericName = "Set up the key's slots";
      exec = "onlykey";
      icon = "${pkgs.onlykey}/share/onlykey/icon.png";
    };
  };
  # Written with xdg-mime, so the defaults that apps recorded in the same file stay.
  home.activation.defaultApps = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    ${pkgs.xdg-utils}/bin/xdg-mime default files.desktop inode/directory
    ${pkgs.xdg-utils}/bin/xdg-mime default editor.desktop ${lib.concatStringsSep " " textTypes}
    ${pkgs.xdg-utils}/bin/xdg-mime default com.brave.Browser.desktop ${lib.concatStringsSep " " mediaTypes}
  '';
  # `g n` in yazi goes to the NAS, as `g h` goes home.
  xdg.configFile."yazi/keymap.toml".text = ''
    [[mgr.prepend_keymap]]
    on = ["g", "n"]
    run = "cd /mnt/nas"
    desc = "Go to the NAS"
  '';
  # Brave keeps its own list of trusted authorities and ignores the system's, so the server's goes in too.
  home.activation.trustHomeServer = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    db="$HOME/.pki/nssdb"
    [ -f "$db/cert9.db" ] || { mkdir -p "$db"; ${pkgs.nss.tools}/bin/certutil -d "sql:$db" -N --empty-password; }
    # An earlier server's certificate under this name would keep the new one out.
    ${pkgs.nss.tools}/bin/certutil -d "sql:$db" -D -n "Home server" 2>/dev/null || true
    ${pkgs.nss.tools}/bin/certutil -d "sql:$db" -A -t "C,," -n "Home server" -i ${homeCa}
  '';
  # ── Session variables & paths ──────────────────────────────────
  home.sessionVariables = {
    XDG_CONFIG_HOME = "$HOME/.config";
    # Carapace also offers what fish's own completions know.
    CARAPACE_BRIDGES = "fish";
  };
  home.sessionPath = [
    "$HOME/.local/bin"
  ];
  # Hide terminal/system apps from app launchers by overriding their .desktop files
  xdg.dataFile = lib.mkMerge [
    (builtins.listToAttrs (map (name: {
      name = "applications/${name}.desktop";
      value.text = ''
        [Desktop Entry]
        Type=Application
        Name=${name}
        NoDisplay=true
      '';
    }) [
      "btop"
      "vim"
      "gvim"
      "nvim"
      "yazi"
      "nixos-manual"
      "nvidia-settings"
      "org.freedesktop.Xwayland"
      "xdg-desktop-portal-gnome"
      "xdg-desktop-portal-gtk"
    ]))
  ];

  # ── Niri compositor config ────────────────────────────────────
  xdg.configFile."niri/config.kdl".source = ../niri/config.kdl;

  # ── Shell ─────────────────────────────────────────────────────
  # Quickshell bar and wallpaper, and its lock screen and idle timer (qs-lock, a user service): the shell's
  # Display settings pick when the screen locks and turns off.
  programs.qs = {
    enable = true;
    inherit wallpaper;
    lock.enable = true;
  };
}
