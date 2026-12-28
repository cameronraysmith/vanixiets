# Veil, a Lean framework that checks and proves models of designs, compiled
# with the Lean release it names. `veil <file>` is `lean` with Veil's libraries;
# `checkModel` turns a model file into a check (README.md). Packaged for
# x86_64-linux only; on other systems this file yields null.
#
# update: nix run .#realize-pin -- veil <version>
# source: https://github.com/verse-lab/veil
{
  lib,
  stdenv,
  callPackage,
  curl,
  fetchFromGitHub,
  fetchurl,
  leanPackages,
  linkFarm,
  llvmPackages,
  makeBinaryWrapper,
  runCommand,
  unzip,
}:
let
  inherit
    ((import ../../../modules/lib/_pins.nix { inherit lib; }).load ./pin.json { name = "veil"; })
    pin
    pinPlan
    ;
  inherit (stdenv.hostPlatform) system;
  planned = (pinPlan pin.version).artifacts;
  binary = name: {
    inherit (planned.${name}.platformBinaries.${system}) url;
    hash = pin.artifacts.${name}.platformBinaries.hashes.${system};
  };

  lean = callPackage ./lean.nix ({ inherit (pin) version; } // binary "lean");

  inherit (leanPackages.overrideScope (_: _: { lean4 = lean; })) buildLakePackage;

  # Under its path in the upstream release, so that a Veil that asks for another
  # cvc5 than the pinned one finds no file.
  cvc5 = binary "cvc5";
  cvc5Releases = linkFarm "cvc5-releases" {
    "${baseNameOf (dirOf cvc5.url)}/${baseNameOf cvc5.url}" = fetchurl cvc5;
  };

  # Libraries with compiled code, each after the ones it uses.
  plugins = [
    "${lean}/lib/lean/libLake_shared.so"
  ]
  ++ map (name: "${placeholder "out"}/lib/lib${name}.so") [
    "cvc5_cvc5"
    "Qq_Qq"
    "auto_Auto"
    "smt_Smt"
  ];
in
if !(pin.artifacts.lean.platformBinaries.platforms ? ${system}) then
  null
else
  buildLakePackage (finalAttrs: {
    pname = "veil";
    inherit (pin) version;

    src = fetchFromGitHub (
      planned.src.sourceBuild.fetchFromGitHub // { inherit (pin.artifacts.src.sourceBuild) hash; }
    );

    # The libraries that Veil's own lake-manifest.json pins, at those commits.
    lakeHash = pin.artifacts.lakeDeps.sourceBuild.hash;
    # A clone starts `git maintenance` in the background, which can write into
    # .git while nixpkgs' fetcher deletes it. What stays then holds the whole
    # history of that library's repository, so the hash changes with each commit
    # there.
    overrideLakeDepsAttrs = _: old: {
      env = (old.env or { }) // {
        GIT_CONFIG_COUNT = "1";
        GIT_CONFIG_KEY_0 = "maintenance.auto";
        GIT_CONFIG_VALUE_0 = "false";
      };
      postBuild = ''
        if find "$TMPDIR/packages" -name .git | grep .; then
          echo "veil: the clones above left a .git behind" >&2
          exit 1
        fi
      '';
    };

    nativeBuildInputs = [
      curl
      makeBinaryWrapper
      unzip
    ];

    # LEAN_CC would replace the compiler and C library that the release of Lean
    # brings and links its own libraries with. That compiler has no C++ headers,
    # so cvc5's binding needs another one. lean-auto fetches the prover
    # zipperposition, which Veil never calls.
    postConfigure = ''
      unset LEAN_CC
      substituteInPlace .lake/packages/cvc5/lakefile.lean \
        --replace-fail 'https://github.com/abdoo8080/cvc5/releases/download' 'file://${cvc5Releases}' \
        --replace-fail 'else "clang"' 'else "${lib.getExe llvmPackages.libcxxClang}"'
      substituteInPlace .lake/packages/auto/lakefile.lean \
        --replace-fail 'extraDepTargets := #[``zipperpositionAutoDownload]' ""
    '';

    installPhase = ''
      runHook preInstall
      mkdir -p "$out/lib/lean"
      for library in .lake/build .lake/packages/*/.lake/build; do
        (
          cd "$library/lib/lean"
          find . -type f \( -name '*.olean*' -o -name '*.ir' -o -name '*.ir.sig' -o -name '*.ilean' \) \
            ! -name '*.hash' -print0 | while IFS= read -r -d "" file; do
            [ ! -e "$out/lib/lean/$file" ] || { echo "two libraries have $file" >&2; exit 1; }
            install -Dm444 "$file" "$out/lib/lean/$file"
          done
        )
      done
      install -Dm755 -t "$out/lib" .lake/packages/*/.lake/build/lib/*.so
      makeWrapper ${lib.getExe lean} "$out/bin/veil" \
        --prefix LEAN_PATH : "$out/lib/lean" \
        ${lib.concatMapStringsSep " " (plugin: "--add-flags --plugin=${plugin}") plugins}

      install -Dm444 LICENSE "$out/share/licenses/veil/LICENSE"
      for library in .lake/packages/*; do
        install -Dm444 "$library/LICENSE" "$out/share/licenses/veil/''${library##*/}/LICENSE"
      done
      install -Dm444 -t "$out/share/licenses/veil/cvc5/static" \
        .lake/packages/cvc5/cvc5-*-static/{COPYING,licenses/*}
      runHook postInstall
    '';

    postFixup = ''
      for plugin in "$out"/lib/*.so; do
        patchelf --set-rpath ${lean}/lib:${lean}/lib/lean "$plugin"
      done
    '';

    # A proof found by cvc5 needs every compiled library; checking a model needs
    # none of them.
    doInstallCheck = true;
    installCheckPhase = ''
      runHook preInstallCheck
      printf '%s\n' 'import Veil' 'import Smt' \
        'example (x y : Int) (h : x < y) : ¬ y ≤ x := by smt [h]' >"$TMPDIR/Proof.lean"
      "$out/bin/veil" "$TMPDIR/Proof.lean"
      runHook postInstallCheck
    '';

    passthru = {
      inherit pin pinPlan lean;
      lakeDeps = finalAttrs.finalPackage.computedLakeDeps;

      # `model` alone is a whole file. With `runs`, it holds the steps, `runs`
      # one list of runs on them, and the build joins the two. A list in which
      # no run finds a violation names in `violationsIn` the check of the same
      # steps that has such runs. That check is no input of the derivation.
      checkModel =
        {
          name,
          model,
          runs ? null,
          violationsIn ? null,
        }:
        let
          partner =
            if violationsIn == null then
              ""
            else if runs == null then
              throw "veil.checkModel ${name}: `violationsIn` is for a list of `runs`"
            else if violationsIn.steps or null != "${model}" then
              throw "veil.checkModel ${name}: `violationsIn` is no check of a list on the same steps"
            else if violationsIn.partner != "" then
              throw "veil.checkModel ${name}: `violationsIn` leaves its own violations to ${violationsIn.partner}"
            else
              violationsIn.name;
        in
        runCommand "veil-model-${name}"
          {
            nativeBuildInputs = [ finalAttrs.finalPackage ];
            passthru = {
              inherit partner;
              steps = if runs == null then null else "${model}";
            };
          }
          ''
            set -o pipefail
            bash ${./check-model.sh} ${model} ${
              lib.optionalString (runs != null) "${runs}"
            } ${partner} | tee "$out"
          '';

      tests = {
        example = finalAttrs.finalPackage.checkModel {
          name = "pending";
          model = ./test-models/Pending.lean;
        };
        mutants =
          runCommand "veil-test-mutants"
            {
              nativeBuildInputs = [ finalAttrs.finalPackage ];
            }
            ''
              set -o pipefail
              bash ${./test-mutants.sh} ${./check-model.sh} ${./test-models/Pending.lean} | tee "$out"
            '';
      }
      // import ./test-lists.nix {
        inherit lib runCommand;
        inherit (finalAttrs.finalPackage) checkModel;
      };
    };

    meta = {
      description = "Lean framework that model-checks and proves transition systems";
      homepage = "https://github.com/verse-lab/veil";
      changelog = "https://github.com/verse-lab/veil/releases/tag/v${finalAttrs.version}";
      # Veil and its Lean libraries; then what cvc5's static archive holds:
      # cvc5, CaDiCaL and MiniSat, GMP and LibPoly.
      license = with lib.licenses; [
        asl20
        bsd3
        mit
        lgpl3Plus
      ];
      sourceProvenance = with lib.sourceTypes; [
        fromSource
        binaryNativeCode
      ];
      mainProgram = "veil";
      platforms = lib.attrNames pin.artifacts.lean.platformBinaries.platforms;
      maintainers = with lib.maintainers; [ cameronraysmith ];
    };
  })
