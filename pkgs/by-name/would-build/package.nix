# would-build: list the derivations of a commit that no cache has and that
# have a build step (README.md). It runs the nix, nix-eval-jobs and ssh of the
# caller's PATH, so a host's own evaluator and keys serve it. Its build runs
# test_would_build.py over derivations planted here with nixpkgs' own builders.
# Their attributes are only written down, so none of them is built.
{
  lib,
  writers,
  git,
  python3,
  stdenv,
  runCommand,
  writeText,
  writeShellApplication,
  symlinkJoin,
  fetchurl,
  fetchzip,
  fetchFromGitHub,
  buildGoModule,
  buildNpmPackage,
  rustPlatform,
  python3Packages,
  cargo,
  cmake,
  go,
  inputs,
}:
let
  source = fetchurl {
    url = "https://example.org/planted-1.0.tar.gz";
    hash = lib.fakeHash;
  };
  base = {
    pname = "planted";
    version = "1.0";
    src = source;
  };
  # The kind is the first word of the name.
  planted = {
    download-fetchurl = source;
    download-fetchzip = fetchzip {
      url = "https://example.org/planted.zip";
      hash = lib.fakeHash;
    };
    download-fetchFromGitHub = fetchFromGitHub {
      owner = "planted";
      repo = "planted";
      rev = "v1";
      hash = lib.fakeHash;
    };
    script-runCommand = runCommand "planted" { } "touch $out";
    script-writeText = writeText "planted" "text";
    script-writeShellApplication = writeShellApplication {
      name = "planted";
      text = "true";
    };
    script-symlinkJoin = symlinkJoin {
      name = "planted";
      paths = [ ];
    };
    script-preferLocalBuild = stdenv.mkDerivation {
      name = "planted";
      preferLocalBuild = true;
      buildPhase = "make-config > config";
    };
    # The shape of crane's and crate2nix's unpacked crate.
    unpacking-crate = stdenv.mkDerivation {
      name = "cargo-package-planted-1.0";
      dontConfigure = true;
      dontBuild = true;
      unpackPhase = "tar -xzf ${source}";
      installPhase = "cp -r . $out";
    };
    # The shape of bun2nix's unpacked package.
    unpacking-bun = stdenv.mkDerivation {
      name = "bun-pkg-planted-1.0";
      preferLocalBuild = true;
      phases = [
        "extractPhase"
        "patchPhase"
      ];
      extractPhase = "extract-bun-package --package ${source}";
    };
    # What a wrong rule hides: a build tool behind the shape of a script or an
    # unpacking, and a tool that runs beside commands that only move files.
    build-tool-in-script = runCommand "planted" { nativeBuildInputs = [ cargo ]; } "cargo build";
    build-go-in-script = runCommand "planted" { nativeBuildInputs = [ go ]; } "go build";
    build-tool-without-build-phase = stdenv.mkDerivation (
      base
      // {
        dontBuild = true;
        nativeBuildInputs = [ cmake ];
        installPhase = "cmake --install .";
      }
    );
    build-prefer-local = stdenv.mkDerivation (
      base
      // {
        preferLocalBuild = true;
        buildPhase = "go build";
      }
    );
    build-pipe = stdenv.mkDerivation (base // { buildPhase = "echo y | cargo build"; });
    build-or = stdenv.mkDerivation (base // { buildPhase = "cd x || make"; });
    build-background = stdenv.mkDerivation (base // { buildPhase = "cp x y & make"; });
    build-substitution = stdenv.mkDerivation (base // { buildPhase = "cp $(ninja -C out) $out"; });
    build-backtick = stdenv.mkDerivation (base // { buildPhase = "cp `ninja -C out` $out"; });
    build-in-install-phase = stdenv.mkDerivation (
      base
      // {
        dontBuild = true;
        installPhase = "ninja install";
      }
    );
    unpacking-prebuilt = stdenv.mkDerivation (base // { dontBuild = true; });
    unpacking-structured = stdenv.mkDerivation (
      base
      // {
        dontBuild = true;
        __structuredAttrs = true;
      }
    );
    unpacking-moves = stdenv.mkDerivation (
      base
      // {
        buildPhase = ''
          runHook preBuild
          mkdir -p $out && cp -R . $out
          runHook postBuild
        '';
      }
    );
    tests-only = stdenv.mkDerivation (
      base
      // {
        dontBuild = true;
        doCheck = true;
        checkPhase = "run-tests";
      }
    );
    build-go = buildGoModule (base // { vendorHash = lib.fakeHash; });
    build-rust = rustPlatform.buildRustPackage (base // { cargoHash = lib.fakeHash; });
    build-node = buildNpmPackage (base // { npmDepsHash = lib.fakeHash; });
    build-python = python3Packages.buildPythonPackage (
      base
      // {
        pyproject = true;
        build-system = [ python3Packages.setuptools ];
      }
    );
    build-cmake = stdenv.mkDerivation (base // { nativeBuildInputs = [ cmake ]; });
    build-make = stdenv.mkDerivation (base // { makeFlags = [ "PREFIX=$(out)" ]; });
    build-own = stdenv.mkDerivation (
      base
      // {
        __structuredAttrs = true;
        buildPhase = "compile-it";
      }
    );
    # Nothing says what the default build phase finds, so it is listed.
    build-unclear = stdenv.mkDerivation base;
  };
  plantedJson = builtins.unsafeDiscardStringContext (
    builtins.toJSON (lib.mapAttrs (_: d: d.drvAttrs) planted)
  );
in
(writers.writePython3Bin "would-build" {
  flakeIgnore = [ "E501" ];
  makeWrapperArgs = [
    "--set"
    "LOG_HOST"
    inputs.self.lib.hosts.magnetite.fqdn
    "--suffix"
    "PATH"
    ":"
    (lib.makeBinPath [ git ])
  ];
} (builtins.readFile ./would_build.py)).overrideAttrs
  (old: {
    inherit plantedJson;
    passAsFile = (old.passAsFile or [ ]) ++ [ "plantedJson" ];
    buildCommand = old.buildCommand + ''
      cp ${./would_build.py} would_build.py
      cp ${./test_would_build.py} test_would_build.py
      ${lib.getExe python3} -m unittest test_would_build
    '';
    meta = {
      description = "List the derivations of a commit that no cache has and that have a build step, longest first";
      license = lib.licenses.asl20;
      mainProgram = "would-build";
    };
  })
