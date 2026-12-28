{
  lib,
  stdenv,
  fetchurl,
  undmg,
}:
if !stdenv.hostPlatform.isDarwin then
  null
else
  let
    srcs = lib.importJSON ./srcs.json;
  in
  stdenv.mkDerivation {
    pname = "radicle-desktop";
    inherit (srcs) version;

    # Radicle's own release. Its file name is the same in every version, so the
    # version goes into the store name: a new version with the old hash then
    # fails instead of reusing the old file.
    src = fetchurl {
      name = "radicle-desktop-${srcs.version}-aarch64.dmg";
      url = "https://files.radicle.dev/releases/radicle-desktop/${srcs.version}/radicle-desktop-aarch64.dmg";
      inherit (srcs) hash;
    };

    nativeBuildInputs = [ undmg ];

    sourceRoot = ".";

    installPhase = ''
      runHook preInstall
      mkdir -p "$out/Applications"
      cp -r Radicle.app "$out/Applications/"
      runHook postInstall
    '';

    meta = {
      description = "Desktop app for Radicle, a peer-to-peer code collaboration stack";
      homepage = "https://radicle.xyz/";
      license = lib.licenses.gpl3Plus;
      platforms = [ "aarch64-darwin" ];
      hydraPlatforms = [ "aarch64-darwin" ];
      mainProgram = "radicle";
    };
  }
