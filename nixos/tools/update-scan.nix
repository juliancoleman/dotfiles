# What updating the flake's inputs would change, as a Markdown report. Evaluates only: nothing is built,
# downloaded into the system, or switched. Run through update-scan.sh, which makes the updated copy.
#
#   old: the repository as it is          new: a copy of it whose flake.lock was updated
{ old, new }:
let
  flakeAt = dir: builtins.getFlake "git+file://${dir}?dir=nixos";
  lockAt = dir: (builtins.fromJSON (builtins.readFile "${dir}/nixos/flake.lock")).nodes;
  before = flakeAt old;
  after = flakeAt new;
  lib = before.inputs.nixpkgs.lib;

  # Seconds since 1970 as YYYY-MM-DD (Nix has no date formatting; this is the usual civil-calendar sum).
  day = seconds:
    let
      z = seconds / 86400 + 719468;
      era = z / 146097;
      doe = z - era * 146097;
      yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
      doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
      mp = (5 * doy + 2) / 153;
      d = doy - (153 * mp + 2) / 5 + 1;
      m = if mp < 10 then mp + 3 else mp - 9;
      y = yoe + era * 400 + (if m <= 2 then 1 else 0);
      two = n: lib.fixedWidthString 2 "0" (toString n);
    in
    "${toString y}-${two m}-${two d}";

  # The inputs the flake names itself, not what those pull in.
  inputs =
    let
      was = lockAt old;
      now = lockAt new;
      named = lib.filterAttrs (_: node: builtins.isString node) was.root.inputs;
      row = name: node:
        let
          a = was.${node}.locked or { };
          b = now.${node}.locked or { };
        in
        lib.optionalString (a ? lastModified && b ? lastModified)
          "| ${name} | ${day a.lastModified} | ${day b.lastModified} | ${
            if (a.rev or a.narHash or "") == (b.rev or b.narHash or "") then "current" else "${toString ((b.lastModified - a.lastModified) / 86400)} days behind"
          } |";
    in
    lib.filter (line: line != "") (lib.mapAttrsToList row named);

  versionsOf = flake: host:
    let
      config = flake.nixosConfigurations.${host}.config;
      nameOf = p: p.pname or (builtins.parseDrvName p.name).name;
      versionOf = p: p.version or (builtins.parseDrvName p.name).version;
      installed = lib.filter (p: builtins.isAttrs p && p ? name)
        (config.environment.systemPackages ++ lib.concatMap (user: user.home.packages) (lib.attrValues config.home-manager.users));
      service = name:
        let package = config.services.${name}.package or null; in
        lib.optionalAttrs ((config.services.${name}.enable or false) && builtins.isAttrs package) { "${name} (service)" = versionOf package; };
    in
    lib.listToAttrs (map (p: lib.nameValuePair (nameOf p) (versionOf p)) installed)
    // (
      # Not installed by name, but everything stands on them.
      let pkgs = flake.nixosConfigurations.${host}.pkgs; in
      {
        "Linux kernel" = config.boot.kernelPackages.kernel.version;
        systemd = config.systemd.package.version;
        nix = config.nix.package.version;
        glibc = pkgs.glibc.version;
        openssl = pkgs.openssl.version;
        mesa = pkgs.mesa.version;
        linux-firmware = pkgs.linux-firmware.version;
      }
    )
    // lib.optionalAttrs (lib.elem "nvidia" config.services.xserver.videoDrivers) { "NVIDIA driver" = config.hardware.nvidia.package.version; }
    // lib.concatMapAttrs (name: _: service name) (lib.genAttrs [ "immich" "radicale" "caddy" "syncthing" "postgresql" ] (_: null));

  # Named first in the report: what the machine stands on, and what faces the network.
  core = [ "Linux kernel" "NVIDIA driver" "linux-firmware" "systemd" "glibc" "openssl" "mesa" "nix" "niri" "openssh" "brave"
    "immich (service)" "radicale (service)" "caddy (service)" "syncthing (service)" "postgresql (service)" ];

  hostReport = host:
    let
      was = versionsOf before host;
      now = versionsOf after host;
      changed = lib.filter (name: (was.${name} or null) != (now.${name} or null)) (lib.attrNames (was // now));
      line = name: "- ${name}: ${was.${name} or "not installed"} → ${now.${name} or "removed"}";
      first = lib.filter (name: lib.elem name changed) core;
      rest = lib.filter (name: !lib.elem name core) changed;
    in
    lib.concatStringsSep "\n" (
      [ "## ${host}" "" "${toString (lib.length changed)} of ${toString (lib.length (lib.attrNames was))} packages would change." "" ]
      ++ lib.optionals (first != [ ]) ([ "The system and what faces the network:" "" ] ++ map line first ++ [ "" ])
      ++ lib.optionals (rest != [ ]) ([ "Everything else:" "" ] ++ map line rest ++ [ "" ])
    );
in
lib.concatStringsSep "\n" (
  [ "## Inputs" "" "| Input | Pinned | Latest | |" "| --- | --- | --- | --- |" ]
  ++ inputs
  ++ [ "" ]
  ++ map hostReport (lib.attrNames before.nixosConfigurations)
)
