# NW.js, the engine under the OnlyKey app. nixpkgs carries both its Intel and its ARM build but picks the
# Intel one on every 64-bit machine, ARM included (the "is it 64-bit" test comes before the ARM test), so
# the app cannot start on the MacBook. This picks the ARM build there; on Intel nothing changes, and it
# stops applying by itself once nixpkgs chooses correctly.
final: prev: {
  nwjs = prev.nwjs.overrideAttrs (attrs: _:
    prev.lib.optionalAttrs (prev.stdenv.hostPlatform.isAarch64 && prev.lib.hasInfix "linux-x64" prev.nwjs.src.url) {
      src = attrs.passthru.srcs.normal-arm64;
    });
}
