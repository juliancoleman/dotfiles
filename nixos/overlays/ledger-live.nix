# Ledger's wallet app on ARM. Ledger's source is open but it publishes the app for Intel Linux only, and
# nixpkgs wraps that download. What is inside is JavaScript plus one compiled add-on (zcash-utils), which
# Ledger also publishes for ARM Linux, on npm. So on ARM this takes the app out of the same verified
# download, puts Ledger's ARM add-on beside the Intel one, and runs it on nixpkgs' own Electron.
# On Intel nothing changes.
#
# Two things here follow Ledger's version and are checked at build time, so a new version that outgrows
# them stops the build with a message instead of installing an app that does not start:
#   electron  the major version Ledger built with
#   addon     the add-on's version and its checksum from the npm registry
#             (curl -s https://registry.npmjs.org/@ledgerhq%2fzcash-utils-linux-arm64-gnu/<version>, dist.integrity)
final: prev:
prev.lib.optionalAttrs prev.stdenv.hostPlatform.isAarch64 {
  ledger-live-desktop =
    let
      upstream = prev.ledger-live-desktop;
      electron = prev.electron_45;
      addon = rec {
        version = "2.10.0";
        src = prev.fetchurl {
          url = "https://registry.npmjs.org/@ledgerhq/zcash-utils-linux-arm64-gnu/-/zcash-utils-linux-arm64-gnu-${version}.tgz";
          hash = "sha512-bI7xfyXE6dqCapCp2UlPzskRqkFns1Yail/b5OFwVJ1FKezMv0EVhnGdtnWP4qGV/t7qicPnMV1R0gJaQlbURg==";
        };
      };
      contents = prev.appimageTools.extract { inherit (upstream) pname version src; };
      where = "nixos/overlays/ledger-live.nix";
    in
    prev.stdenv.mkDerivation {
      inherit (upstream) pname version;
      dontUnpack = true;
      nativeBuildInputs = [ prev.makeWrapper prev.imagemagick prev.asar ];
      installPhase = ''
        runHook preInstall

        built=$(grep -a -o -m1 'Electron/[0-9]*' ${contents}/ledger-live-desktop | head -n 1 | cut -d/ -f2)
        if [ "$built" != "${prev.lib.versions.major electron.version}" ]; then
          echo "Ledger ${upstream.version} was built with Electron $built; ${where} runs it on ${prev.lib.versions.major electron.version}. Change 'electron' there."
          exit 1
        fi

        asar extract ${contents}/resources/app.asar app
        wanted=$(sed -n 's/.*"@ledgerhq\/zcash-utils-linux-arm64-gnu": *"\([^"]*\)".*/\1/p' app/node_modules/@ledgerhq/zcash-utils/package.json | head -n 1)
        if [ "$wanted" != "${addon.version}" ]; then
          echo "Ledger ${upstream.version} wants zcash-utils $wanted; ${where} supplies ${addon.version}. Change 'addon' there."
          exit 1
        fi
        mkdir -p app/node_modules/@ledgerhq/zcash-utils-linux-arm64-gnu
        tar -xzf ${addon.src} --strip-components=1 -C app/node_modules/@ledgerhq/zcash-utils-linux-arm64-gnu

        mkdir -p $out/share/ledger-live-desktop
        # Compiled add-ons cannot be loaded from inside the archive, so they stay beside it, as Ledger has them.
        asar pack app $out/share/ledger-live-desktop/app.asar --unpack-dir "node_modules/@ledgerhq/zcash-utils*"

        # The picture is 1024 pixels, a size the icon theme does not list, so launchers do not find it there.
        mkdir -p $out/share/icons/hicolor/512x512/apps
        magick ${contents}/ledger-live-desktop.png -resize 512x512 $out/share/icons/hicolor/512x512/apps/ledger-live-desktop.png
        install -Dm444 ${contents}/ledger-live-desktop.desktop $out/share/applications/ledger-live-desktop.desktop
        sed -i 's|^Exec=.*|Exec=ledger-live-desktop %U|' $out/share/applications/ledger-live-desktop.desktop
        makeWrapper ${electron}/bin/electron $out/bin/ledger-live-desktop \
          --add-flags $out/share/ledger-live-desktop/app.asar

        runHook postInstall
      '';
      meta = upstream.meta // { platforms = [ "aarch64-linux" ]; };
    };
}
