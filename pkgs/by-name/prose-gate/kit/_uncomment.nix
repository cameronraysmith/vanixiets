# uncomment finds the comments in source code. This is the program its makers
# built; `pin.json` has the release and the hashes of its files.
{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
}:
let
  pin = lib.importJSON ./pin.json;
  inherit (stdenv.hostPlatform) system;
  file = pin.files.${system} or (throw "uncomment: no program for ${system}");
in
stdenv.mkDerivation {
  pname = "uncomment";
  inherit (pin) version;
  src = fetchurl {
    url = "https://github.com/polylint/uncomment/releases/download/v${pin.version}/uncomment-${file.target}.tar.gz";
    inherit (file) hash;
  };
  # The archive holds the program alone, in no directory.
  sourceRoot = ".";
  dontConfigure = true;
  dontBuild = true;
  nativeBuildInputs = lib.optionals stdenv.hostPlatform.isLinux [ autoPatchelfHook ];
  buildInputs = lib.optionals stdenv.hostPlatform.isLinux [ stdenv.cc.cc.lib ];
  installPhase = ''
    runHook preInstall
    install -Dm755 uncomment $out/bin/uncomment
    runHook postInstall
  '';
  doInstallCheck = true;
  installCheckPhase = "$out/bin/uncomment --version | grep -F ${lib.escapeShellArg pin.version}";
  meta = {
    description = "Find and remove comments in source code with tree-sitter";
    homepage = "https://github.com/polylint/uncomment";
    license = lib.licenses.mit;
    mainProgram = "uncomment";
    platforms = builtins.attrNames pin.files;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
}
