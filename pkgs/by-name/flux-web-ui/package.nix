# The Flux Operator with its Web UI, a page that shows what Flux reconciles.
# It is two things here. modules/kubernetes/flux-page.nix runs it as the page, with
# --web-server-only, in which it starts none of the operator's controllers.
# modules/clusters/judge-objects.sh runs those in a build, with the manifests of
# its `src`, to see what they make. In a cluster the controllers run
# from the operator's own image (modules/kubernetes/flux.nix): in a pod they
# refuse to install Flux unless the container is the distroless one of that
# image. nixpkgs' fluxcd-operator is only the operator's command-line client.
# null off Linux, where nothing runs it.
#
# Its license, the AGPL-3.0, asks in section 13 that whoever modifies the
# program and lets people use it over a network offers them the modified source.
# Section 0 calls it modifying to copy from or adapt the work other than by an
# exact copy. This builds the released source as it is, and `--mode` only
# chooses a path that the source already has. Our reading is that this is no
# modified version and has nothing to offer. A patch here would make it one:
# the page then needs a visible link to the patched source.
#
# Moved with flux-operator's image, and otherwise not: modules/clusters/README.md,
# the paragraph that begins "To move Flux".
# update: nix run .#realize-pin -- flux-web-ui <version>
{
  lib,
  stdenv,
  buildGoModule,
  buildNpmPackage,
  fetchFromGitHub,
}:
let
  inherit
    ((import ../../../modules/lib/_pins.nix { inherit lib; }).load ./pin.json { name = "flux-web-ui"; })
    pin
    pinPlan
    ;
  planned = (pinPlan pin.version).artifacts;
  inherit (pin.artifacts.src) sourceBuild;

  src = fetchFromGitHub (planned.src.sourceBuild.fetchFromGitHub // { inherit (sourceBuild) hash; });

  page = buildNpmPackage {
    pname = "flux-web-ui-page";
    inherit (pin) version;
    inherit src;
    sourceRoot = "${src.name}/web";
    npmDepsHash = pin.artifacts.npmDeps.sourceBuild.hash;

    # In the mode `production` the visitor's browser sends the version and a
    # random identifier to fluxoperator.dev. The address stays in the script,
    # behind a condition that is never true.
    npmBuildFlags = [
      "--"
      "--mode"
      "standalone"
    ];

    # Upstream's test that no other mode sends anything.
    doCheck = true;
    checkPhase = ''
      runHook preCheck
      npx vitest --run src/utils/version.test.js -t 'skip API call in non-production mode' | tee result
      grep -q '1 passed' result
      grep -qF 'MODE:`standalone`' dist/assets/*.js
      ! grep -qF 'MODE:`production`' dist/assets/*.js
      runHook postCheck
    '';

    installPhase = ''
      runHook preInstall
      cp -r dist $out
      runHook postInstall
    '';
  };
in
if !stdenv.hostPlatform.isLinux then
  null
else
  buildGoModule {
    pname = "flux-web-ui";
    inherit (pin) version;
    inherit src;

    vendorHash = sourceBuild.depsHash.go.hash;

    subPackages = [ "cmd/operator" ];

    # The program ends at once unless it is built with Go's FIPS 140-3 module.
    env = {
      CGO_ENABLED = "0";
      GOFIPS140 = "latest";
    };

    ldflags = [
      "-s"
      "-w"
      "-X main.VERSION=v${pin.version}"
    ];

    preBuild = ''
      cp -r ${page} web/dist
    '';

    # Upstream's tests start a Kubernetes API server.
    doCheck = false;

    postInstall = ''
      mv $out/bin/operator $out/bin/flux-operator
    '';

    # Without a cluster it stops after the check of the FIPS module.
    doInstallCheck = true;
    installCheckPhase = ''
      runHook preInstallCheck
      HOME=$TMPDIR $out/bin/flux-operator --web-server-only 2>&1 | tee started || true
      grep -q 'FIPS 140-3 mode, integrity check passed' started
      grep -q 'web server only mode' started
      runHook postInstallCheck
    '';

    passthru = {
      inherit pin pinPlan;
      inherit (page) npmDeps;
    };

    meta = {
      description = "Web page that shows what Flux reconciles in a Kubernetes cluster";
      homepage = "https://fluxoperator.dev/web-ui/";
      changelog = "https://github.com/controlplaneio-fluxcd/flux-operator/releases/tag/v${pin.version}";
      license = lib.licenses.agpl3Only;
      sourceProvenance = with lib.sourceTypes; [ fromSource ];
      mainProgram = "flux-operator";
      platforms = lib.platforms.linux;
    };
  }
