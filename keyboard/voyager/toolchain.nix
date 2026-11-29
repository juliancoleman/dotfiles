# The tools build.sh and flash.sh run in: the qmk command and dfu-util, from the repository's own nixpkgs
# pin. ZSA's QMK is older than nixpkgs' qmk command expects: it still wants the appdirs module, and its
# Python code uses a name (ast.Num) that Python 3.14 removed, so the command is built on Python 3.13.
{ repo }:
let
  pkgs = (builtins.getFlake "git+file://${repo}?dir=nixos").inputs.nixpkgs.legacyPackages.${builtins.currentSystem};
  python = pkgs.python313Packages;
  qmk = (pkgs.qmk.override { python3Packages = python; }).overridePythonAttrs (old: {
    dependencies = old.dependencies ++ [ python.appdirs ];
  });
in
pkgs.buildEnv {
  name = "voyager-toolchain";
  paths = [ qmk pkgs.dfu-util pkgs.gnumake pkgs.git pkgs.python3 ];
  ignoreCollisions = true;
}
