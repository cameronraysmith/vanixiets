# d2, the diagram language the docs diagrams and the fleet topology views are
# written in, following nixpkgs' derivation and pinned in pin.json, so each d2
# release is a realize-pin bump. The copy stays while d2 releases faster than
# nixpkgs packages it, and leaves once nixpkgs' d2 builds in the sandbox and
# keeps up with d2's releases. TestVideoEncoderFailuresPreserveDestination
# runs `exec /bin/sleep 30` in a fake ffmpeg, and the build sandbox has no
# /bin/sleep, so postPatch points it at coreutils' sleep; a release without
# the string fails postPatch, and the substitution goes.
# source: https://github.com/d2lang/d2
{
  lib,
  buildGo127Module,
  fetchFromGitHub,
  installShellFiles,
  installAgentSkills,
  coreutils,
  git,
  testers,
}:
let
  inherit ((import ../../../lib/pins.nix { inherit lib; }).load ./pin.json { name = "d2"; })
    pin
    pinPlan
    ;
  planned = (pinPlan pin.version).artifacts;
  inherit (pin.artifacts.src) sourceBuild;
in
buildGo127Module (finalAttrs: {
  pname = "d2";
  inherit (pin) version;

  src = fetchFromGitHub (planned.src.sourceBuild.fetchFromGitHub // { inherit (sourceBuild) hash; });

  # d2renderers/d2raster's TestRasterPackageHasNoIOCapabilities shells out to
  # `go list -mod=readonly -deps`, which bypasses the vendor directory and needs
  # a populated module cache.
  proxyVendor = true;
  vendorHash = sourceBuild.depsHash.go.hash;

  # TestMCPImageAccess binds localhost through httptest.
  __darwinAllowLocalNetworking = true;

  excludedPackages = [
    "./ci"
    "./e2etests"
    "./e2etests-cli"
  ];

  ldflags = [
    "-s"
    "-w"
    "-X github.com/d2lang/d2/lib/version.Version=v${finalAttrs.version}"
  ];

  postPatch = ''
    substituteInPlace internal/d2cli/video_encoder_test.go \
      --replace-fail /bin/sleep ${coreutils}/bin/sleep
  '';

  nativeBuildInputs = [
    installShellFiles
    installAgentSkills
  ];

  nativeCheckInputs = [ git ];

  postInstall = ''
    installManPage ci/release/template/man/d2.1
  '';

  # See https://github.com/d2lang/d2/blob/master/docs/CONTRIBUTING.md#running-tests.
  preCheck = ''
    export TESTDATA_ACCEPT=1
  '';

  passthru = {
    inherit pin pinPlan;
    tests.version = testers.testVersion {
      package = finalAttrs.finalPackage;
      version = "v${finalAttrs.version}";
    };
  };

  meta = {
    description = "Modern diagram scripting language that turns text to diagrams";
    mainProgram = "d2";
    homepage = "https://d2lang.com";
    changelog = "https://github.com/d2lang/d2/releases/tag/v${finalAttrs.version}";
    license = lib.licenses.mpl20;
  };
})
