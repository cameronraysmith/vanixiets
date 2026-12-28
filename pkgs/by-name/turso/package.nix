# Turso's SQL shell, `tursodb`, in place of nixpkgs' package of the same name.
# Renovate proposes the head of upstream's main and realize-pin rewrites
# pin.json. That ends with release 0.9.0: the pin's `cargoVersion` accepts only
# 0.9.0's pre-releases, so realize-pin fails on the first commit of main with a
# later version. If v0.9.0 is released by then, give the pin a `githubRelease`
# source and take `version` from it, or delete this package when nixpkgs has the
# release.
{
  lib,
  rustPlatform,
  fetchFromGitHub,
  versionCheckHook,
  pkg-config,
  zstd,
}:
let
  inherit
    ((import ../../../modules/lib/_pins.nix { inherit lib; }).load ./pin.json { name = "turso"; })
    pin
    pinPlan
    ;
  inherit (pin.artifacts.src) sourceBuild;
  # What `tursodb --version` prints: the version in upstream's Cargo.toml.
  cargoVersion = pin.artifacts.cargoVersion.fileValue.value;
in
rustPlatform.buildRustPackage (finalAttrs: {
  pname = "turso";
  version = "${cargoVersion}-unstable-${builtins.substring 0 7 pin.version}";

  __structuredAttrs = true;

  src = fetchFromGitHub (
    (pinPlan pin.version).artifacts.src.sourceBuild.fetchFromGitHub // { inherit (sourceBuild) hash; }
  );

  cargoHash = sourceBuild.depsHash.cargo.hash;

  cargoBuildFlags = [
    "--bin"
    "tursodb"
  ];

  cargoTestFlags = finalAttrs.cargoBuildFlags;
  # Tests cannot reuse the release build, whose panics abort, so a release
  # profile compiles and optimizes everything twice. Upstream tests in debug too.
  checkType = "debug";

  nativeBuildInputs = [ pkg-config ];

  buildInputs = [ zstd ];

  # The sync server's tests listen on 127.0.0.1.
  __darwinAllowLocalNetworking = true;

  nativeInstallCheckInputs = [ versionCheckHook ];
  doInstallCheck = true;
  preVersionCheck = ''
    version=${cargoVersion}
  '';

  passthru = { inherit pin pinPlan; };

  meta = {
    description = "Interactive SQL shell for Turso";
    homepage = "https://github.com/tursodatabase/turso";
    changelog = "https://github.com/tursodatabase/turso/blob/${pin.version}/CHANGELOG.md";
    license = lib.licenses.mit;
    mainProgram = "tursodb";
  };
})
