{
  lib,
  stdenvNoCC,
  makeWrapper,
  quickshell,
  bash,
  coreutils,
  curl,
  fd,
  file,
  findutils,
  glib,
  gnugrep,
  iproute2,
  matugen,
  networkmanager,
  niri,
  pipewire,
  poppler-utils,
  qt6,
  systemd,
  wl-clipboard,
  xdg-utils,
  meter-helper,
}:

stdenvNoCC.mkDerivation {
  pname = "qs";
  version = "0.1.0";
  src = lib.cleanSource ../.;

  nativeBuildInputs = [ makeWrapper ];

  installPhase = ''
    runHook preInstall

    mkdir -p "$out/share/qs/config" "$out/bin"
    cp -R qml/shell "$out/share/qs/shell"
    install -m 0444 config/default.json "$out/share/qs/config/default.json"

    makeWrapper ${lib.getExe quickshell} "$out/bin/qs-shell" \
      --add-flags "-p $out/share/qs/shell" \
      --prefix QT_PLUGIN_PATH : ${qt6.qtimageformats}/${qt6.qtbase.qtPluginPrefix} \
      --suffix PATH : ${lib.makeBinPath [ bash coreutils curl fd file glib gnugrep iproute2 matugen networkmanager niri pipewire poppler-utils systemd wl-clipboard xdg-utils meter-helper ]}

    # The lock screen and idle timer: the same tree, started at lock.qml, as its own process.
    makeWrapper ${lib.getExe quickshell} "$out/bin/qs-lock" \
      --add-flags "-p $out/share/qs/shell/lock.qml" \
      --prefix QT_PLUGIN_PATH : ${qt6.qtimageformats}/${qt6.qtbase.qtPluginPrefix} \
      --suffix PATH : ${lib.makeBinPath [ bash coreutils findutils glib gnugrep niri systemd ]}

    runHook postInstall
  '';

  meta = {
    description = "Quickshell-based desktop shell";
    platforms = [
      "aarch64-linux"
      "x86_64-linux"
    ];
    mainProgram = "qs-shell";
  };
}
