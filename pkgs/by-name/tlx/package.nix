# tlx, a TLA+ model checker. No C compiler is wrapped in. A search longer than
# about 1.5 s looks for `cc` (or $CC) on the caller's PATH to build generated C
# into ~/.cache/tlx. Without a C compiler on that PATH, tlx stays on its
# built-in JIT, which is how tests.models runs it. Built with nixpkgs' rustc,
# not the version upstream's rust-toolchain.toml pins for its lint gate.
# source: https://github.com/tlaplus-x/tlx
{
  lib,
  rustPlatform,
  fetchFromGitHub,
  runCommand,
}:
let
  inherit ((import ../../../modules/lib/_pins.nix { inherit lib; }).load ./pin.json { name = "tlx"; })
    pin
    pinPlan
    ;
  planned = (pinPlan pin.version).artifacts;
  inherit (pin.artifacts.src) sourceBuild;
in
rustPlatform.buildRustPackage (finalAttrs: {
  pname = "tlx";
  inherit (pin) version;

  src = fetchFromGitHub (planned.src.sourceBuild.fetchFromGitHub // { inherit (sourceBuild) hash; });

  cargoHash = sourceBuild.depsHash.cargo.hash;

  cargoBuildFlags = [
    "-p"
    "tlx"
    "--bin"
    "tlx"
  ];

  # Upstream's suite wants a downloaded corpus, TLC's results and Lean;
  # tests.models checks the verdicts instead.
  doCheck = false;

  passthru = {
    inherit pin pinPlan;

    tests.models =
      runCommand "tlx-test-models"
        {
          nativeBuildInputs = [ finalAttrs.finalPackage ];
          meta.timeout = 60;
        }
        ''
          set -o pipefail
          export HOME="$PWD/home"
          mkdir -p "$HOME"
          bash ${./test-models.sh} ${./test-models} ${finalAttrs.version} | tee "$out"
        '';
  };

  meta = {
    description = "Model checker for TLA+ specifications that compiles models to native code";
    homepage = "https://github.com/tlaplus-x/tlx";
    changelog = "https://github.com/tlaplus-x/tlx/releases/tag/v${finalAttrs.version}";
    license = lib.licenses.mit;
    sourceProvenance = with lib.sourceTypes; [ fromSource ];
    mainProgram = "tlx";
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
      "aarch64-darwin"
    ];
    maintainers = with lib.maintainers; [ cameronraysmith ];
  };
})
