# omp's on-demand fastembed runtime (packages/mnemopi/src/core/fastembed-runtime.ts
# fastembedRuntimeInstallPlan), built ahead of time for x86_64-linux, where
# omp's own install fails: onnxruntime-node's postinstall fetches a CUDA
# archive that is gone. The CPU binaries ship in the npm tarball, so the
# install runs no scripts, and autoPatchelfHook points the native addons at
# the store. package.json is byte for byte what omp's writeRuntimeManifest
# writes; checks.x86_64-linux.omp-fastembed-runtime holds both to the omp
# source. On other systems this file yields null, as greptimedb-bin's does.
{
  lib,
  stdenv,
  stdenvNoCC,
  bun,
  cacert,
  autoPatchelfHook,
}:
let
  manifest = lib.importJSON ./package.json;
  fastembedVersion = manifest.dependencies.fastembed;
  tokenizersVersion = manifest.overrides."@anush008/tokenizers";
  # In the download's name, so a changed lock or override cannot reuse an
  # output fetched for the previous one.
  lockHash = builtins.substring 0 12 (builtins.hashFile "sha256" ./bun.lock);

  installed = stdenvNoCC.mkDerivation {
    pname = "omp-fastembed-runtime-install-${lockHash}";
    version = fastembedVersion;

    src = lib.fileset.toSource {
      root = ./.;
      fileset = lib.fileset.unions [
        ./package.json
        ./bun.lock
      ];
    };

    nativeBuildInputs = [ bun ];

    env.SSL_CERT_FILE = "${cacert}/etc/ssl/certs/ca-bundle.crt";

    dontConfigure = true;

    buildPhase = ''
      runHook preBuild
      export HOME=$TMPDIR
      export BUN_INSTALL_CACHE_DIR=$TMPDIR/bun-cache
      # omp runs `bun install --cwd <runtimeDir> --production`
      # (packages/utils/src/runtime-install.ts runRuntimeInstall).
      # onnxruntime-node's postinstall, the one script it trusts, only
      # downloads the CUDA build.
      bun install --frozen-lockfile --production --ignore-scripts --no-progress
      runHook postBuild
    '';

    installPhase = ''
      runHook preInstall
      mkdir -p $out
      cp -R package.json bun.lock node_modules $out/
      runHook postInstall
    '';

    dontFixup = true;

    impureEnvVars = lib.fetchers.proxyImpureEnvVars;
    outputHash = "sha256-ct8j6PdrauZJ5DvGCbufSkx9oCx3tlEaz3YGK1eWS1w=";
    outputHashAlgo = "sha256";
    outputHashMode = "recursive";
  };
in
if stdenv.hostPlatform.system != "x86_64-linux" then
  null
else
  stdenv.mkDerivation {
    pname = "omp-fastembed-runtime";
    version = fastembedVersion;

    src = installed;

    nativeBuildInputs = [ autoPatchelfHook ];
    buildInputs = [ stdenv.cc.cc.lib ];

    dontConfigure = true;
    dontBuild = true;

    installPhase = ''
      runHook preInstall
      cp -R . $out
      chmod -R u+w $out
      # onnxruntime-node ships every platform's binaries; omp loads only the
      # host's, so the others leave the closure.
      find $out/node_modules/onnxruntime-node/bin/napi-v3 -mindepth 2 -maxdepth 2 \
        ! -path "*/linux/x64" -exec rm -r {} +
      find $out/node_modules/onnxruntime-node/bin/napi-v3 -mindepth 1 -maxdepth 1 -empty -delete
      runHook postInstall
    '';

    # The JavaScript stays as bun installed it.
    dontPatchShebangs = true;
    dontStrip = true;

    passthru = {
      inherit installed;
      # fastembedRuntimeInstallPlan's versionKey for this package.json.
      versionKey = "fastembed-${fastembedVersion}_transitive-ort_tokenizers-${tokenizersVersion}";
    };

    meta = {
      description = "omp's fastembed runtime cache directory, installed and patched for x86_64-linux";
      homepage = "https://github.com/Anush008/fastembed-js";
      license = lib.licenses.asl20;
      platforms = [ "x86_64-linux" ];
    };
  }
