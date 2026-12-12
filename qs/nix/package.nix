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

  nativeBuildInputs = [ makeWrapper qt6.qtshadertools ];
  # qtshadertools brings Qt's build hook with it; the programs are wrapped by hand below.
  dontWrapQtApps = true;

  installPhase = ''
    runHook preInstall

    mkdir -p "$out/share/qs/config" "$out/bin"
    cp -R qml/shell "$out/share/qs/shell"
    # The lock screen's shaders, baked into what Qt loads: GLSL for OpenGL and for OpenGL ES 2, the ES
    # version Qt's own vertex shader is in (a fragment shader in another ES version would not link with it).
    for shader in qml/shell/Lock/*.frag; do
      qsb --glsl "100 es,120,150" -o "$out/share/qs/shell/Lock/$(basename "$shader").qsb" "$shader"
    done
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

    # The login screen: the lock's face, asked by greetd.
    makeWrapper ${lib.getExe quickshell} "$out/bin/qs-greeter" \
      --add-flags "-p $out/share/qs/shell/greeter.qml" \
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
