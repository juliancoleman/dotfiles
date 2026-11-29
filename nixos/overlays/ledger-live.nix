# Ledger's wallet app on ARM. Ledger publishes it for Intel Linux only, and nixpkgs wraps that download.
# But what is inside is JavaScript plus one compiled add-on that Ledger already ships for ARM Linux too,
# so on ARM this takes the app out of the same verified download and runs it on nixpkgs' own Electron.
# On Intel nothing changes.
#
# The Electron here is the major version Ledger built 4.24.0 with. The add-on speaks Node's stable
# interface (N-API), so a newer app on this Electron should still load; if a later version does not start,
# compare with `grep -a -o -m1 'Electron/[0-9.]*'` on the download's `ledger-live-desktop` program.
final: prev:
prev.lib.optionalAttrs prev.stdenv.hostPlatform.isAarch64 {
  ledger-live-desktop =
    let
      upstream = prev.ledger-live-desktop;
      contents = prev.appimageTools.extract { inherit (upstream) pname version src; };
    in
    prev.stdenv.mkDerivation {
      inherit (upstream) pname version;
      dontUnpack = true;
      nativeBuildInputs = [ prev.makeWrapper prev.imagemagick ];
      installPhase = ''
        runHook preInstall
        mkdir -p $out/share/ledger-live-desktop
        cp -r ${contents}/resources/app.asar ${contents}/resources/app.asar.unpacked $out/share/ledger-live-desktop/
        # The picture is 1024 pixels, a size the icon theme does not list, so launchers do not find it there.
        mkdir -p $out/share/icons/hicolor/512x512/apps
        magick ${contents}/ledger-live-desktop.png -resize 512x512 $out/share/icons/hicolor/512x512/apps/ledger-live-desktop.png
        install -Dm444 ${contents}/ledger-live-desktop.desktop $out/share/applications/ledger-live-desktop.desktop
        sed -i 's|^Exec=.*|Exec=ledger-live-desktop %U|' $out/share/applications/ledger-live-desktop.desktop
        makeWrapper ${prev.electron_43}/bin/electron $out/bin/ledger-live-desktop \
          --add-flags $out/share/ledger-live-desktop/app.asar
        runHook postInstall
      '';
      meta = upstream.meta // { platforms = [ "aarch64-linux" ]; };
    };
}
