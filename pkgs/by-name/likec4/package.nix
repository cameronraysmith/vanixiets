# LikeC4 built from its tagged source with pnpm and upstream's lockfile, for
# the planning diagrams (pkgs/by-name/planning-diagrams) and the default
# devshell. Why each patch exists is recorded in the openspec change
# add-likec4-planning-diagrams. Upstream's pnpm catalog must pin the
# playwright-web-flake driver's Playwright version, which postPatch checks:
# when they differ, rebase and tag the fork for the Playwright likec4 needs,
# or patch the catalog and lockfile to the driver's version.
# source: https://github.com/likec4/likec4
{
  inputs,
  lib,
  stdenv,
  fetchFromGitHub,
  fetchPnpmDeps,
  pnpmConfigHook,
  autoPatchelfHook,
  pnpm,
  nodejs_24,
  jq,
  makeBinaryWrapper,
  makeFontsConf,
  dejavu_fonts,
}:
let
  inherit ((import ../../../lib/pins.nix { inherit lib; }).load ./pin.json { name = "likec4"; })
    pin
    pinPlan
    ;
  planned = (pinPlan pin.version).artifacts;
  inherit (pin.artifacts.src) sourceBuild;

  playwrightDriver =
    inputs.playwright-web-flake.packages.${stdenv.hostPlatform.system}.playwright-driver;

  # chrome-headless-shell is unwrapped upstream and, with no fontconfig on
  # Linux, renders zero-height text rather than failing.
  wrapperArgs = [
    "--set"
    "PLAYWRIGHT_BROWSERS_PATH"
    "${playwrightDriver.browsers}"
    "--set"
    "PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD"
    "1"
  ]
  ++ lib.optionals stdenv.hostPlatform.isLinux [
    "--set-default"
    "FONTCONFIG_FILE"
    "${makeFontsConf { fontDirectories = [ dejavu_fonts ]; }}"
  ];
in
stdenv.mkDerivation (finalAttrs: {
  pname = "likec4";
  inherit (pin) version;

  src = fetchFromGitHub (planned.src.sourceBuild.fetchFromGitHub // { inherit (sourceBuild) hash; });

  patches = [
    ./vite-cache-dir.patch
  ];

  postPatch = ''
    catalogPlaywright=$(sed -n 's/^  playwright: //p' pnpm-workspace.yaml)
    if [[ $catalogPlaywright != "${playwrightDriver.version}" ]]; then
      echo "likec4 pins Playwright '$catalogPlaywright' in its pnpm catalog, but the playwright-web-flake input provides ${playwrightDriver.version}; rebase and tag the fork for the Playwright likec4 needs, or patch the catalog and lockfile to the driver's version" >&2
      exit 1
    fi
  '';

  pnpmWorkspaces = [ "likec4..." ];

  # No patch changes what is installed, so the dependency fetch takes none.
  pnpmDeps = fetchPnpmDeps {
    inherit (finalAttrs)
      pname
      version
      src
      pnpmWorkspaces
      ;
    inherit pnpm;
    fetcherVersion = 5;
    hash = sourceBuild.depsHash.pnpm.hash;
  };

  nativeBuildInputs = [
    nodejs_24
    pnpm
    pnpmConfigHook
    jq
    makeBinaryWrapper
  ]
  ++ lib.optionals stdenv.hostPlatform.isLinux [ autoPatchelfHook ];

  env = {
    TURBO_TELEMETRY_DISABLED = "1";
    DO_NOT_TRACK = "1";
  };

  # The output is JavaScript plus the prebuilt native modules pnpm installs,
  # and no script under node_modules is executed through its shebang (the
  # wrapper runs node on bin/likec4.mjs). Stripping and shebang patching over
  # node_modules made most of a 394 s fixup in a 753 s build.
  dontStrip = true;
  dontPatchShebangs = true;

  # The build emits declarations with tsrs, a prebuilt executable that on
  # Linux needs the Nix dynamic linker and libgcc_s. Only it is patched; it
  # is a development dependency the output does not carry, and the output's
  # native modules are loaded by node and need no patching.
  dontAutoPatchelf = true;

  buildPhase = ''
    runHook preBuild
    ${lib.optionalString stdenv.hostPlatform.isLinux ''
      addAutoPatchelfSearchPath ${lib.getLib stdenv.cc.cc}/lib
      autoPatchelf node_modules/.pnpm/@tsrs+linux-*
    ''}
    pnpm exec turbo run build --filter=likec4 --no-daemon --env-mode=loose
    runHook postBuild
  '';

  # The install is the published files of likec4 and of the two workspace
  # packages it depends on at run time, beside their production dependencies
  # installed from the lockfile, in the workspace's own layout so that pnpm's
  # relative links resolve. npm's packlist selects the published files: the
  # nixpkgs pnpm (12.9) packs only the top level of a package whose
  # .npmignore re-includes directories after `*`, where upstream's pnpm
  # (12.14) and npm agree on the full list, and `pnpm deploy` drops the same
  # files. package.json keeps its workspace and catalog ranges, which nothing
  # reads at run time.
  installPhase = ''
    runHook preInstall

    workspaceDeps=$(jq -r '.dependencies | to_entries[] | select(.value | startswith("workspace:")) | .key' \
      packages/likec4/package.json | sort | tr '\n' ' ')
    if [[ $workspaceDeps != "@likec4/icons @likec4/log " ]]; then
      echo "likec4 now depends at run time on the workspace packages $workspaceDeps; install them here" >&2
      exit 1
    fi

    dest=$out/lib/likec4
    for dir in likec4 icons log; do
      mkdir -p "$dest/packages/$dir"
      (
        cd "packages/$dir"
        npm pack --dry-run --json --ignore-scripts --offline | jq -r '.[0].files[].path' |
          xargs -d '\n' cp --parents -t "$dest/packages/$dir"
      )
    done

    find . -name node_modules -type d -prune -exec rm -rf {} +
    pnpm install --offline --prod --frozen-lockfile --ignore-scripts \
      --filter=likec4 --filter=@likec4/icons --filter=@likec4/log
    cp -a node_modules "$dest/"
    for dir in likec4 icons log; do
      if [[ -d packages/$dir/node_modules ]]; then
        cp -a "packages/$dir/node_modules" "$dest/packages/$dir/"
      fi
    done

    makeWrapper ${lib.getExe nodejs_24} "$out/bin/likec4" \
      --add-flags "$dest/packages/likec4/bin/likec4.mjs" \
      ${lib.escapeShellArgs wrapperArgs}

    runHook postInstall
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    [[ "$("$out/bin/likec4" --version)" == "${finalAttrs.version}" ]]
    runHook postInstallCheck
  '';

  passthru = {
    inherit pin pinPlan;
  };

  meta = {
    description = "Architecture as code with live diagrams, built from source with the playwright-web-flake browsers";
    homepage = "https://likec4.dev";
    changelog = "https://github.com/likec4/likec4/releases/tag/v${finalAttrs.version}";
    license = lib.licenses.mit;
    mainProgram = "likec4";
    platforms = lib.platforms.unix;
  };
})
