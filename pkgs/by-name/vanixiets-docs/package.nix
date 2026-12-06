{
  inputs,
  lib,
  bun,
  nodejs-slim,
  stdenv,
  cacert,
  runCommand,
  svgo,
  d2,
  jq,
  autoPatchelfHook,
  makeFontsConf,
  dejavu_fonts,
  mesa,
  typstWithPackages,
  typescript,
  vanixiets-docs-deps,
  evidenceEpoch ? lib.trim (builtins.readFile ./evidence-epoch),
  ...
}:
let
  playwrightDriver = inputs.playwright-web-flake.packages.${stdenv.system}.playwright-driver;

  # Browsers come from playwright-web-flake on both platforms. The Linux tree
  # used to be synthesised from nixpkgs chromium on the theory that Chrome for
  # Testing binaries crash in a nix build sandbox; a differential experiment on
  # x86_64-linux disproved that (see logs/playwright-nix-architecture-survey.md
  # and the commit that removed the wrapper). The single real sandbox failure
  # was WebKit's missing EGL display, addressed by linuxBrowserEnv below.
  playwrightBrowsers = playwrightDriver.browsers;

  # Linux-only browser environment. Everything here is required for the
  # hermetic sandbox and is deliberately absent on darwin, which has neither
  # WPE/EGL nor an unwrapped headless shell in this path.
  #
  # __EGL_VENDOR_LIBRARY_FILENAMES + LD_LIBRARY_PATH: WPE WebKit aborts with
  #   "Could not create EGL display: no supported platform available" because
  #   the sandbox has no /dev/dri and playwright-web-flake ships no software
  #   EGL vendor. Pointing libglvnd at mesa's llvmpipe vendor JSON is the
  #   minimal sufficient fix. WEBKIT_DISABLE_COMPOSITING_MODE=1 does NOT work
  #   (tested negative control); do not substitute it for this.
  # FONTCONFIG_FILE: chrome-headless-shell is unwrapped upstream, and with no
  #   fontconfig it renders zero-height text rather than failing loudly.
  # PLAYWRIGHT_HOST_PLATFORM_OVERRIDE: the fork drops webkit revisionOverrides,
  #   so webkit's browser directory is resolved under the ubuntu-24.04 name.
  linuxBrowserEnv = lib.optionalAttrs stdenv.hostPlatform.isLinux {
    FONTCONFIG_FILE = "${makeFontsConf { fontDirectories = [ dejavu_fonts ]; }}";
    PLAYWRIGHT_HOST_PLATFORM_OVERRIDE = "ubuntu-24.04";
    __EGL_VENDOR_LIBRARY_FILENAMES = "${mesa}/share/glvnd/egl_vendor.d/50_mesa.json";
    LD_LIBRARY_PATH = lib.makeLibraryPath [ mesa ];
  };

  # Linux nix-build sandbox rejects the prebuilt @cloudflare/workerd-linux-64
  # glibc ELF (PT_INTERP=/lib64/ld-linux-x86-64.so.2 is absent). Rewrite
  # PT_INTERP + RUNPATH against stdenv glibc + libstdc++. Both `astro build`
  # (via @cloudflare/vite-plugin loading miniflare) and `astro preview`
  # (miniflare's webServer) spawn this binary.
  patchBundledWorkerd = lib.optionalString stdenv.hostPlatform.isLinux ''
    shopt -s nullglob
    for binary in node_modules/.bun/@cloudflare+workerd-linux-64@*/node_modules/@cloudflare/workerd-linux-64/bin/workerd; do
      # bun's isolated linker ships files r-xr-xr-x; patchelf needs u+w.
      chmod u+w "$binary"
      autoPatchelf "$binary"
    done
  '';

  # Consume the vanixiets-docs-deps output instead of calling bun2nix here.
  # bun2nix's per-package derivations set allowSubstitutes = false and
  # preferLocalBuild, so every consumer of bun2nix.hook forces its coordinator
  # to build the whole bun cache locally whenever those build-time-only paths
  # are absent. Routing every docs derivation through the one substitutable
  # deps output keeps that cache in a single build graph.
  # The tree is copied rather than symlinked because astro writes into
  # node_modules/.astro and vite into node_modules/.vite during the build.
  materialiseNodeModules = ''
    # stdenv points HOME at the non-existent /homeless-shelter; astro's
    # telemetry notice and vite's cache both write under $HOME.
    export HOME=$(mktemp -d)
    cp -R ${vanixiets-docs-deps}/node_modules node_modules
    cp -R ${vanixiets-docs-deps}/packages/docs/node_modules packages/docs/node_modules
    chmod -R u+w node_modules packages/docs/node_modules
  '';
in
stdenv.mkDerivation (finalAttrs: {
  pname = "vanixiets-docs";
  version = "0.0.0-development";

  src = lib.fileset.toSource {
    root = ../../..;
    fileset = lib.fileset.unions [
      ../../../package.json
      ../../../bun.lock
      ../../../packages/docs
    ];
  };

  nativeBuildInputs = [
    nodejs-slim
    typstWithPackages
    d2
    svgo
    jq
  ]
  ++ lib.optionals stdenv.hostPlatform.isLinux [ autoPatchelfHook ];

  buildInputs = lib.optionals stdenv.hostPlatform.isLinux [ stdenv.cc.cc.lib ];

  # Patch the bundled workerd binary manually in buildPhase; $out has no ELFs.
  dontAutoPatchelf = true;

  preBuild = materialiseNodeModules;

  # Skip miniflare's external fetch to workers.cloudflare.com/cf.json during
  # astro build; the placeholder fallback is sufficient for the prerender pass
  # and avoids a TLS warning in hermetic (no-CA-bundle) sandbox builds.
  env.CLOUDFLARE_CF_FETCH_ENABLED = "false";
  # Unset, astro build posts a session event to telemetry.astro.build.
  env.ASTRO_TELEMETRY_DISABLED = "1";

  buildPhase = ''
    runHook preBuild
    ${patchBundledWorkerd}
    # Mirror just docs diagrams-build's diagram compilation so the nix-built
    # artifact matches the deployed site with diagrams present (they are
    # gitignored; only the .typ and topology/*.d2 sources are in git).
    cd packages/docs
    mkdir -p public/diagrams
    (
      cd diagrams
      for typ in *.typ; do
        [ -f "$typ" ] || continue
        name="''${typ%.typ}"
        typst compile --format svg "$typ" "../public/diagrams/$name.svg"
      done
      # The fleet map's views (diagram-fleet-topology D8): same svgo pass
      # below, whose default preset keeps D2's labels as <text>.
      for view in fleet network; do
        HOME="$TMPDIR" d2 --layout elk "topology/$view.d2" "../public/diagrams/topology-$view.svg"
      done
    )
    for svg in public/diagrams/*.svg; do
      [ -f "$svg" ] || continue
      svgo --quiet "$svg" -o "$svg"
    done
    # Use node (not bun) to invoke astro: bun's incomplete `ws` shim causes the
    # @cloudflare/vite-plugin module-init path to hang in the nix build env
    # (cold cache triggers warning-emitting branch that warm host-cache skips).
    node ./node_modules/.bin/astro build
    cd ../..

    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    mkdir -p $out
    cp -R packages/docs/dist $out/dist
    cp -R packages/docs/.wrangler $out/.wrangler
    cp packages/docs/wrangler.jsonc $out/wrangler.jsonc
    # Reproducibility: rewrite sandbox-specific absolute paths in the emitted
    # wrangler.json to stable relative values. These fields are never dereferenced
    # downstream — wrangler.unstable_readConfig rederives them from the file path
    # it is handed — but stripping the build-time /nix/var/nix/builds/... strings
    # makes the derivation output bit-identical across rebuilds.
    # @astrojs/cloudflare 14.x drives a static (assets-only) build, so
    # @cloudflare/vite-plugin emits wrangler.json into the client output dir
    # (dist/client) rather than the server dir it used pre-14.
    jq '.configPath = "./wrangler.jsonc" | .userConfigPath = "./wrangler.jsonc"' \
      $out/dist/client/wrangler.json > $out/dist/client/wrangler.json.tmp
    mv $out/dist/client/wrangler.json.tmp $out/dist/client/wrangler.json
    runHook postInstall
  '';

  passthru.tests.unit = stdenv.mkDerivation {
    pname = "vanixiets-docs-unit";
    version = finalAttrs.version;
    inherit (finalAttrs) src;

    nativeBuildInputs = [
      nodejs-slim
    ];

    preBuild = materialiseNodeModules;

    buildPhase = ''
      runHook preBuild
      cd packages/docs
      node --test tests/report-*.test.ts
      node ./node_modules/.bin/vitest run
      cd ../..
      runHook postBuild
    '';

    installPhase = ''
      touch $out
    '';

    meta.description = "Vitest unit tests for vanixiets-docs";
  };

  # Node strips the evidence tooling's types at load time and never checks
  # them; this does, against the pinned Playwright and Node declarations.
  passthru.tests.typecheck = finalAttrs.finalPackage.tests.unit.overrideAttrs {
    pname = "vanixiets-docs-typecheck";
    nativeBuildInputs = [ typescript ];
    buildPhase = ''
      runHook preBuild
      tsc -p packages/docs/tests
      runHook postBuild
    '';
    meta.description = "Type-check vanixiets-docs browser evidence tooling and tests";
  };

  passthru.tests.e2e-runner-controls = finalAttrs.finalPackage.tests.unit.overrideAttrs {
    pname = "vanixiets-docs-e2e-runner-controls";
    __darwinAllowLocalNetworking = true;
    env = {
      PLAYWRIGHT_BROWSERS_PATH = "${playwrightBrowsers}";
      PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD = "1";
      PLAYWRIGHT_SKIP_VALIDATE_HOST_REQUIREMENTS = "true";
    }
    // linuxBrowserEnv;
    buildPhase = ''
      runHook preBuild
      cd packages/docs
      node --test tests/browser-report.test.ts
      cd ../..
      runHook postBuild
    '';
  };

  passthru.tests.linkcheck = finalAttrs.finalPackage.overrideAttrs (old: {
    pname = "${old.pname}-linkcheck";
    env = (old.env or { }) // {
      CHECK_LINKS = "true";
    };
    meta = old.meta // {
      description = "Internal link validation for vanixiets-docs via starlight-links-validator";
    };
  });

  passthru.tests.e2e-report = stdenv.mkDerivation {
    pname = "vanixiets-docs-e2e-report";
    version = finalAttrs.version;
    inherit (finalAttrs) src;

    nativeBuildInputs = [
      bun
      nodejs-slim
      jq
    ]
    ++ lib.optionals stdenv.hostPlatform.isLinux [ autoPatchelfHook ];

    buildInputs = lib.optionals stdenv.hostPlatform.isLinux [ stdenv.cc.cc.lib ];

    dontAutoPatchelf = true;

    preBuild = materialiseNodeModules;
    __darwinAllowLocalNetworking = true;

    env = {
      CI = "true";
      # Read by astro.config.ts: pass `inspectorPort: false` to the cloudflare
      # adapter so astro preview's workerd opens no inspector. Unset, the vite
      # plugin probes upward from 9229 and concurrent unsandboxed darwin report
      # builds race for the same port (EADDRINUSE 127.0.0.1:9231 observed).
      # Nothing here attaches a debugger. Negative-control reports inherit it
      # via `old.env //`.
      DOCS_DISABLE_WORKER_INSPECTOR = "1";
      # astro preview's workerd configures miniflare's "internet" service with
      # trustBrowserCas, which workerd 1.20261023 and later resolves from the
      # system trust store and refuses to start without ("No CA certificates
      # were loaded from the system"). The linux build sandbox has no store, so
      # point workerd's loader at the nixpkgs bundle; with no network in the
      # sandbox these roots only satisfy startup.
      SSL_CERT_FILE = "${cacert}/etc/ssl/certs/ca-bundle.crt";
      # Unset, astro preview's miniflare fetches workers.cloudflare.com/cf.json
      # at startup; no test reads Request.cf, so its placeholder suffices.
      CLOUDFLARE_CF_FETCH_ENABLED = "false";
      # Unset, astro preview posts a session event to telemetry.astro.build.
      ASTRO_TELEMETRY_DISABLED = "1";
      DOCS_EVIDENCE_EPOCH =
        assert lib.assertMsg (
          builtins.isString evidenceEpoch && builtins.match "(0|[1-9][0-9]*)" evidenceEpoch != null
        ) "Docs evidenceEpoch must be a nonnegative decimal string";
        evidenceEpoch;
      PLAYWRIGHT_CONFIG = "playwright.config.ts";
      # Engine coverage is platform-split. The split lives in the project
      # list only: no spec is deleted, skipped, or weakened on either platform.
      #
      # x86_64-linux: chromium + firefox + webkit.
      #
      # aarch64-darwin: chromium + webkit. WebKit is net-new coverage here —
      # this check was chromium-only before. Firefox is excluded because it
      # cannot *launch* inside a darwin `nix build`:
      #
      #   browserType.launch: Failed to launch the browser process
      #   [err] *** You are running in headless mode.
      #   [err] Could not find profile folder.
      #
      # That is a launch defect of the darwin build environment, not a
      # product defect and not a flaky spec. Three hypotheses were ruled out
      # by direct experiment:
      #   - darwin sandbox: this host has `sandbox = false`, so the build is
      #     not sandboxed at all, and the failure still reproduces;
      #   - concurrency: reproduced at workers = 1;
      #   - HOME: reproduced with a stable, writable HOME under /private/tmp.
      # In the pre-reader-journey investigation, the same firefox binary passed
      # outside the build: `nix develop -c just docs test` was 27/27 green on
      # darwin with all 9 then-existing firefox specs included. That historical
      # result does not establish Firefox coverage of subsequently added tests.
      # Remaining unexplored candidates — CoreFoundation environment, the
      # getpwuid-derived home of the build user, app-bundle launch
      # requirements — have no bounded cost, so they were not pursued. Add
      # "firefox" back to the darwin list the moment one of them pans out.
      PLAYWRIGHT_PROJECTS =
        if stdenv.hostPlatform.isDarwin then "chromium,webkit" else "chromium,firefox,webkit";
      PLAYWRIGHT_BROWSERS_PATH = "${playwrightBrowsers}";
      PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD = "1";
      PLAYWRIGHT_SKIP_VALIDATE_HOST_REQUIREMENTS = "true";
    }
    // linuxBrowserEnv;

    buildPhase = ''
      runHook preBuild
      ${patchBundledWorkerd}
      # Provide pre-built CF Worker bundle for the CI webServer (astro preview →
      # miniflare/workerd). finalPackage has a nested layout ({dist/client/,
      # .wrangler/, wrangler.jsonc}); astro preview reads
      # .wrangler/deploy/config.json to locate dist/client/wrangler.json via
      # @cloudflare/vite-plugin's getWorkerConfigs() (assets-only static build).
      mkdir -p packages/docs
      cp -r ${finalAttrs.finalPackage}/dist packages/docs/dist
      cp -r ${finalAttrs.finalPackage}/.wrangler packages/docs/.wrangler
      chmod -R u+w packages/docs/dist packages/docs/.wrangler

      cd packages/docs
      # npm playwright-core looks up each browser in a directory named by its
      # own bundled browsers.json revision; PLAYWRIGHT_BROWSERS_PATH holds the
      # playwright-web-flake revisions. Those revisions must agree, the package
      # versions need not: patch releases usually ship identical browsers.
      # `install --dry-run` reports the directories playwright will open,
      # host-platform and revisionOverrides applied, so a mismatch stops here
      # with its cause instead of as every spec failing to launch (#3097).
      # Only the browsers tree comes from the flake; nothing here runs the
      # fork's own playwright-driver CLI, whose version may differ.
      locations=$(${nodejs-slim}/bin/node ./node_modules/@playwright/test/cli.js \
        install --dry-run ''${PLAYWRIGHT_PROJECTS//,/ } | sed -n 's/^ *Install location: *//p')
      if [ -z "$locations" ]; then
        echo "playwright install --dry-run named no browser directories for: $PLAYWRIGHT_PROJECTS" >&2
        exit 1
      fi
      missing=
      while IFS= read -r dir; do
        if [ "''${dir%/*}" != "$PLAYWRIGHT_BROWSERS_PATH" ] || [ ! -e "$dir" ]; then
          missing="$missing ''${dir##*/}"
        fi
      done <<< "$locations"
      if [ -n "$missing" ]; then
        echo "npm @playwright/test ($(${nodejs-slim}/bin/node ./node_modules/@playwright/test/cli.js --version)) expects browser directories absent from playwright-web-flake:$missing" >&2
        echo "playwright-web-flake provides: $(ls "$PLAYWRIGHT_BROWSERS_PATH" | tr '\n' ' ')" >&2
        echo "Move the flake input to the playwright release whose browsers.json matches, or pin npm playwright back (just bun repin-playwright)." >&2
        exit 1
      fi
      # Bound the worker pool at four, below the cores nix grants when fewer.
      # NIX_BUILD_CORES does not measure what this build may use: the CI
      # builders run `cores = 0` with `max-jobs` near the CPU count, so every
      # concurrent build is told it owns every core. Several PRs' report and
      # negative-control builds then each start one worker per core against
      # their own single-process astro preview, and navigations stall past
      # any deadline (nixbot build 951: 16 workers per build on 16-vCPU
      # magnetite, three PRs at once).
      #
      # Little is given up. Historical pre-reader-journey measurements on
      # magnetite over 27 tests: 3 workers 23.2-23.8s, 6 -> 20.3s,
      # 9 -> 21.2s, 12 -> 18.4s, 16 -> 17.7-19.0s. The floor is the shared
      # astro-preview/miniflare boot plus firefox and webkit cold start.
      # Memory follows the same bound: ~0.4 GiB per worker (6.97 GiB peak
      # across 18 workers on stibnite).
      cores="''${NIX_BUILD_CORES:-1}"
      export PLAYWRIGHT_WORKERS=$(( cores < 4 ? cores : 4 ))
      # Darwin builds run unsandboxed on the host network, so concurrently
      # built reports (this one and both negative-control overrideAttrs, which
      # inherit this buildPhase) must not share astro preview's default 4321:
      # one build's server would answer or kill the other's tests. Ask the
      # kernel for a free loopback port and hand it to playwright.config.ts,
      # which uses it for webServer (`--port`), webServer.url and baseURL.
      # The port is released before astro preview binds it; another process
      # taking it within those milliseconds is unlikely, and a taken port
      # still fails closed as an infrastructure failure: under CI playwright
      # refuses a url that already answers, and astro preview (vite, no
      # strictPort) moves elsewhere so the url never comes up. Linux
      # sandboxes have private loopback, where this is merely harmless.
      DOCS_PREVIEW_PORT="$(${nodejs-slim}/bin/node -e '
        const server = require("node:net").createServer();
        server.listen(0, "127.0.0.1", () => {
          process.stdout.write(String(server.address().port));
          server.close();
        });
      ')"
      export DOCS_PREVIEW_PORT
      echo "docs preview port: $DOCS_PREVIEW_PORT"
      # Run Playwright via node — bun's child_process.fork() IPC
      # is incompatible with Playwright's worker model.
      # PLAYWRIGHT_PROJECTS selects the engines; playwright manages the webServer
      # lifecycle via playwright.config webServer (bun run preview:ci --port
      # $DOCS_PREVIEW_PORT → astro preview).
      status=0
      ${nodejs-slim}/bin/node ./node_modules/@playwright/test/cli.js test \
        --config "$PLAYWRIGHT_CONFIG" > runner.log 2>&1 || status=$?
      cat runner.log
      # The server must start without the Request.cf fetch: a failed fetch
      # logs this warning, and a successful one writes miniflare's cache.
      if grep -qF 'Unable to fetch the `Request.cf` object' runner.log; then
        echo "docs preview server attempted the Request.cf fetch; is CLOUDFLARE_CF_FETCH_ENABLED=false set?" >&2
        exit 1
      fi
      if [ -e node_modules/.mf/cf.json ]; then
        echo "docs preview server fetched Request.cf (node_modules/.mf/cf.json); is CLOUDFLARE_CF_FETCH_ENABLED=false set?" >&2
        exit 1
      fi
      # JSON reporter paths are absolute sandbox paths. Make attachment links
      # portable alongside the HTML reporter's self-contained data directory.
      jq --arg root "$PWD/" \
        'walk(if type == "object" and has("attachments") then
          .attachments |= map(if has("path") then .path |= ltrimstr($root) else . end)
        else . end)' playwright-report/results.json > results.tmp
      mv results.tmp playwright-report/results.json
      jq -n --argjson exitCode "$status" \
        --arg site "${finalAttrs.finalPackage}" \
        --arg source "${finalAttrs.src}" \
        --arg dependencies "${vanixiets-docs-deps}" \
        --arg browsers "${playwrightBrowsers}" \
        --arg node "${nodejs-slim}" \
        --arg system "${stdenv.system}" \
        --arg config "$PLAYWRIGHT_CONFIG" \
        --arg projects "$PLAYWRIGHT_PROJECTS" \
        --arg evidenceEpoch "$DOCS_EVIDENCE_EPOCH" \
        '{schemaVersion: 1, exitCode: $exitCode, provenance: {
          site: $site, source: $source, dependencies: $dependencies,
          browsers: $browsers, node: $node, system: $system,
          config: $config, projects: $projects, trace: "retain-on-failure",
          evidenceEpoch: $evidenceEpoch
        }}' > run.json
      # A completed assertion failure is evidence, not producer failure.
      # Missing/malformed/incomplete evidence or infrastructure failure is fatal.
      node tests/report/validate-report.ts validate .
      cd ../..

      runHook postBuild
    '';

    installPhase = ''
      mkdir -p "$out"
      cp -R packages/docs/playwright-report packages/docs/test-results "$out/"
      cp packages/docs/run.json packages/docs/runner.log "$out/"
    '';

    meta.description = "Cacheable Playwright evidence for vanixiets-docs (not a passing verdict)";
  };

  # Keep the existing required check name. This dependency consumes evidence;
  # it never launches Playwright or the docs server a second time.
  passthru.tests.e2e = runCommand "vanixiets-docs-e2e" { allowedReferences = [ ]; } ''
    ${nodejs-slim}/bin/node ${../../../packages/docs/tests/report}/validate-report.ts \
      verdict ${finalAttrs.finalPackage.tests.e2e-report}
    mkdir -p "$out"
  '';

  passthru.tests.e2e-negative-control =
    let
      report = finalAttrs.finalPackage.tests.e2e-report.overrideAttrs (old: {
        pname = "vanixiets-docs-e2e-negative-report";
        env = old.env // {
          PLAYWRIGHT_CONFIG = "playwright.negative.config.ts";
          PLAYWRIGHT_PROJECTS = "chromium";
        };
      });
    in
    runCommand "vanixiets-docs-e2e-negative-control" { } ''
      ${nodejs-slim}/bin/node ${../../../packages/docs/tests/report}/check-negative-report.ts ${report}
      mkdir -p "$out"
      ln -s ${report} "$out/report"
    '';

  passthru.tests.e2e-action-negative-control =
    let
      report = finalAttrs.finalPackage.tests.e2e-report.overrideAttrs (old: {
        pname = "vanixiets-docs-e2e-action-negative-report";
        env = old.env // {
          PLAYWRIGHT_CONFIG = "playwright.action-negative.config.ts";
          PLAYWRIGHT_PROJECTS = "chromium";
        };
      });
    in
    runCommand "vanixiets-docs-e2e-action-negative-control" { } ''
      ${nodejs-slim}/bin/node ${../../../packages/docs/tests/report}/check-negative-report.ts ${report} removed-link
      mkdir -p "$out"
      ln -s ${report} "$out/report"
    '';

  # The fleet map's oracle (e2e/fleet-topology.ts) against a served placement
  # view missing its first host: the unchanged oracle must fail on every
  # attempt (openspec change diagram-fleet-topology, D14).
  passthru.tests.e2e-topology-negative-control =
    let
      report = finalAttrs.finalPackage.tests.e2e-report.overrideAttrs (old: {
        pname = "vanixiets-docs-e2e-topology-negative-report";
        env = old.env // {
          PLAYWRIGHT_CONFIG = "playwright.topology-negative.config.ts";
          PLAYWRIGHT_PROJECTS = "chromium";
        };
      });
    in
    runCommand "vanixiets-docs-e2e-topology-negative-control" { } ''
      ${nodejs-slim}/bin/node ${../../../packages/docs/tests/report}/check-negative-report.ts ${report} topology
      mkdir -p "$out"
      ln -s ${report} "$out/report"
    '';

  # The damaged-guide journey on WebKit, on every system. On darwin the build
  # users have no LaunchServices database, so WebKit's own page.screenshot()
  # encodes to `data:,` and Playwright writes a 0-byte PNG; e2e/fixtures.ts
  # replaces such a file with the latest screencast frame. This control proves
  # a completed WebKit product failure keeps a trace and a real PNG.
  passthru.tests.e2e-webkit-negative-control =
    let
      report = finalAttrs.finalPackage.tests.e2e-report.overrideAttrs (old: {
        pname = "vanixiets-docs-e2e-webkit-negative-report";
        env = old.env // {
          PLAYWRIGHT_CONFIG = "playwright.webkit-negative.config.ts";
          PLAYWRIGHT_PROJECTS = "webkit";
        };
      });
    in
    runCommand "vanixiets-docs-e2e-webkit-negative-control" { } ''
      ${nodejs-slim}/bin/node ${../../../packages/docs/tests/report}/check-negative-report.ts ${report} webkit
      mkdir -p "$out"
      ln -s ${report} "$out/report"
    '';

  meta = {
    description = "Vanixiets documentation site built with Astro Starlight";
    license = lib.licenses.mit;
  };
})
