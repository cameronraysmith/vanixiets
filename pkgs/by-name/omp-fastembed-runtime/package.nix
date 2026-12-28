# omp's on-demand fastembed runtime (packages/mnemopi/src/core/fastembed-runtime.ts
# fastembedRuntimeInstallPlan), installed from a pinned bun.lock and patched
# for x86_64-linux. The home thus links a runtime omp finds installed instead
# of one omp installs, unpinned, from the npm registry at first use.
# package.json is byte for byte what omp's writeRuntimeManifest writes, and
# checks.x86_64-linux.omp-fastembed-runtime holds the key, the manifest and the
# load to the omp the home installs. On other systems this file yields null.
{
  lib,
  stdenv,
  stdenvNoCC,
  bun,
  cacert,
  autoPatchelfHook,
  fetchurl,
  linkFarm,
}:
let
  manifest = lib.importJSON ./package.json;
  fastembedVersion = manifest.dependencies.fastembed;
  tokenizersVersion = manifest.overrides."@anush008/tokenizers";
  # fastembedRuntimeInstallPlan's versionKey for this package.json.
  versionKey = "fastembed-${fastembedVersion}_transitive-ort_tokenizers-${tokenizersVersion}";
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
      ort=node_modules/onnxruntime-node/bin/napi-v3
      # onnxruntime-node ships every platform's binaries and omp loads only
      # the host's; its two copies of the library are one file under two
      # names, and the binding needs only the soname.
      find $ort -mindepth 2 -maxdepth 2 ! -path "*/linux/x64" -exec rm -r {} +
      find $ort -mindepth 1 -maxdepth 1 -empty -delete
      ln -sf libonnxruntime.so.1.21.0 $ort/linux/x64/libonnxruntime.so.1
      mkdir -p $out
      cp -R package.json node_modules $out/
      runHook postInstall
    '';

    dontFixup = true;

    impureEnvVars = lib.fetchers.proxyImpureEnvVars;
    outputHash = "sha256-lRB6KtK7h4Q9o5pmyIIxF90/E1iY1YWNLRE1LcHYY7w=";
    outputHashAlgo = "sha256";
    outputHashMode = "recursive";
  };

  # The model the check embeds with: the embed worker's fast-bge-small-en-v1.5,
  # which fastembed fetches from the main branch of
  # Qdrant/bge-small-en-v1.5-onnx-Q, pinned here to one revision and laid out
  # as fastembed's cache directory holds it.
  modelId = "fast-bge-small-en-v1.5";
  modelRevision = "aa8f8b060edb00e03bfdd08813a2949946c8ba55";
  modelFile = name: hash: {
    name = "Qdrant_bge-small-en-v1.5-onnx-Q/${name}";
    path = fetchurl {
      url = "https://huggingface.co/Qdrant/bge-small-en-v1.5-onnx-Q/resolve/${modelRevision}/${name}";
      inherit hash;
    };
  };
  model = linkFarm "omp-fastembed-runtime-model" [
    (modelFile "model_optimized.onnx" "sha256-UfG9Ct3W6FnkLCyAIaXlRhOFu2dqZJ9LJpqkRUSfJDE=")
    (modelFile "tokenizer.json" "sha256-0kGmDV6PBMwbKz6e96SSGye/Um2fYFCrkPkmeh+eXGY=")
    (modelFile "tokenizer_config.json" "sha256-CynHv8iJ5Ts22d0+aG3UMA9lJREOqpjHal2vzrICn1M=")
    (modelFile "config.json" "sha256-E1grzy7/yFt789P1Uy5oa8HJzoa7AJ0Q8Owzy+kimd0=")
    (modelFile "special_tokens_map.json" "sha256-XVtmLkIeqfrAdRdLsGiO4NlDFpmQC5BmKs1EsqNQUDo=")
  ];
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
      runHook postInstall
    '';

    # The JavaScript stays as bun installed it.
    dontPatchShebangs = true;
    dontStrip = true;

    passthru = {
      inherit
        installed
        versionKey
        model
        modelId
        ;
      # Where omp looks for this runtime under the home directory
      # (packages/utils/src/dirs.ts getFastembedRuntimeDir).
      homeTarget = ".omp/cache/fastembed-runtime/${versionKey}";
    };

    meta = {
      description = "omp's fastembed runtime cache directory, installed and patched for x86_64-linux";
      homepage = "https://github.com/Anush008/fastembed-js";
      license = lib.licenses.asl20;
      platforms = [ "x86_64-linux" ];
    };
  }
