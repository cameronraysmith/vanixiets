# Lean's own release build and not nixpkgs' lean4: Veil has a release for each
# release of Lean, compiled Lean libraries load only in the release that
# compiled them, and nixpkgs has a single Lean. This version and Veil's are the
# one `version` of pin.json, so they move together.
{
  lib,
  stdenv,
  fetchurl,
  patchelf,
  zstd,
  version,
  url,
  hash,
}:
stdenv.mkDerivation {
  pname = "lean-toolchain";
  inherit version;

  src = fetchurl { inherit url hash; };

  nativeBuildInputs = [
    patchelf
    zstd
  ];

  dontConfigure = true;
  dontBuild = true;
  dontStrip = true;
  # The run paths are relative to $ORIGIN and complete as released.
  dontPatchELF = true;

  installPhase = ''
    runHook preInstall
    mkdir "$out"
    cp -R . "$out"
    runHook postInstall
  '';

  postFixup = ''
    for program in "$out"/bin/*; do
      if patchelf --print-interpreter "$program" >/dev/null 2>&1; then
        chmod u+w "$program"
        patchelf --set-interpreter ${stdenv.cc.bintools.dynamicLinker} "$program"
      fi
    done
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    "$out/bin/lean" --version | grep -F "version ${version},"
    "$out/bin/clang" --version
    runHook postInstallCheck
  '';

  meta = {
    description = "Lean 4 release toolchain, with its own C compiler";
    homepage = "https://lean-lang.org";
    license = with lib.licenses; [
      asl20
      llvm-exception
      lgpl21Plus
      lgpl3Plus
      mit
    ];
    sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
    mainProgram = "lean";
  };
}
