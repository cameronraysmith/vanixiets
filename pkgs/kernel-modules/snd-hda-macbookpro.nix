# Apple CS8409 speaker initialization (davidjo/snd_hda_macbookpro) built from
# the kernel's own sound/hda. The module reaches pyrite only through its source
# gate (kernel-source-gate.nix); pkgs/kernel-modules/README.md says what to
# compare when the gate fails.
{
  lib,
  stdenv,
  buildPackages,
  fetchFromGitHub,
  runCommand,
  python3,
  binutils,
  kernel,
  kernelModuleMakeFlags,
  kmod,
}:
let
  pname = "snd-hda-macbookpro";
  version = "0-unstable-2026-09-06-${kernel.modDirVersion}";
  moduleName = "snd-hda-codec-cs8409";
  modulePath = "lib/modules/${kernel.modDirVersion}/updates/codecs/cirrus/${moduleName}.ko";
  kernelBuild = "${kernel.dev}/lib/modules/${kernel.modDirVersion}/build";
  appleFlags = "-DAPPLE_PINSENSE_FIXUP -DAPPLE_CODECS -DCONFIG_SND_HDA_RECONFIG=1 -Wno-unused-variable -Wno-unused-function";
  recordedSources = ./snd-hda-macbookpro.sources.json;
  # kernel.dev carries these headers; sound/hda's are also compiled from
  # kernel.src, so the two copies must agree.
  devHeaders = [
    "sound/"
    "include/sound/"
  ];
  sourceGate =
    args:
    import ./kernel-source-gate.nix
      {
        inherit
          lib
          runCommand
          python3
          binutils
          kernel
          ;
      }
      (
        {
          name = pname;
          inherit build;
          module = modulePath;
          recorded = recordedSources;
          prefixes = [
            "sound/"
            "include/sound/"
          ];
          # cirrus_apple.h and patch_cirrus_hda_generic_copy.h carry copies of
          # static routines from these files.
          watched = [
            "sound/hda/codecs/generic.c"
            "sound/hda/common/codec.c"
            "sound/hda/common/jack.c"
          ];
          select = [
            "CONFIG_MODULE_SIG"
            "CONFIG_MODVERSIONS"
            "CONFIG_SND_HDA"
            "CONFIG_SND_HDA_CODEC_CS8409"
            "CONFIG_SND_HDA_RECONFIG"
          ];
          inherit devHeaders;
          # cs8409.c is compiled from kernel.src, not the kernel's patched tree.
          unpatched = [ "sound/hda/" ];
        }
        // args
      );
  build = stdenv.mkDerivation {
    pname = "${pname}-build";
    inherit version;
    src = fetchFromGitHub {
      owner = "davidjo";
      repo = "snd_hda_macbookpro";
      # Held back: newer commits change the driver's locking and what happens
      # when headphones are unplugged, which only listening on pyrite shows.
      # Open: whether the jack patch below still fits.
      # Next: read them, record the sources in the gate, build, and listen.
      # renovate: datasource=git-refs depName=davidjo/snd_hda_macbookpro packageName=https://github.com/davidjo/snd_hda_macbookpro currentValue=master
      rev = "89b22ff90b86468b186706861dd18663562defa7";
      hash = "sha256-5iDybAlRG5HldUA24L9+rSlgEiUPZg50K8IYC+Lie4U=";
    };
    patches = [ ./snd-hda-macbookpro-jacktbl-list.patch ];

    nativeBuildInputs = [
      kmod
      python3
    ]
    ++ kernel.moduleBuildDependencies;
    hardeningDisable = [ "pic" ];
    dontConfigure = true;
    # Kernel modules are relocatable ELF, not executables for patchelf.
    dontPatchELF = true;
    # The RPATH audit also invokes patchelf; postFixup checks the stripped module directly.
    noAuditTmpdir = true;
    stripDebugList = [ "lib/modules" ];
    stripDebugFlags = [ "--strip-debug" ];
    disallowedReferences = [ kernel.dev ];
    failureHook = "echo \"${pname}: the kernel's sources may have moved; see pkgs/kernel-modules/README.md\" >&2";

    postPatch = ''
      grep -Fx 'KBUILD_EXTRA_CFLAGS = "${appleFlags}"' Makefile
      mkdir -p build
      tar -xJf ${kernel.src} --strip-components=2 -C build linux-${kernel.version}/sound/hda
      for path in Makefile common/Makefile codecs/Makefile codecs/cirrus/Makefile \
        codecs/cirrus/cs8409.c codecs/cirrus/cs8409.h codecs/generic.h common/hda_auto_parser.h; do
        test -f "build/hda/$path" || { echo "Unsupported kernel HDA layout: $path" >&2; exit 1; }
      done
      cp makefiles/Makefile build/hda/Makefile
      cp makefiles/Makefile_common build/hda/common/Makefile
      cp makefiles/Makefile_codecs build/hda/codecs/Makefile
      cp makefiles/Makefile_cirrus build/hda/codecs/cirrus/Makefile
      for header in cirrus_apple.h patch_cirrus_boot84.h patch_cirrus_new84.h \
        patch_cirrus_real84.h patch_cirrus_hda_generic_copy.h patch_cirrus_real84_i2c.h; do
        cp "patch_cirrus/$header" build/hda/codecs/cirrus/
      done
      patch --batch --fuzz=0 -d build/hda -p1 < patch_cs8409.c.diff
      patch --batch --fuzz=0 -d build/hda -p1 < patch_cs8409.h.diff
    '';

    makeFlags = kernelModuleMakeFlags ++ [
      "-C"
      kernelBuild
    ];
    buildPhase = ''
      runHook preBuild
      test "$(cat ${kernelBuild}/include/config/kernel.release)" = "${kernel.modDirVersion}"
      grep -qx 'CONFIG_SND_HDA_CODEC_CS8409=m' ${kernelBuild}/.config
      grep -qx 'CONFIG_SND_HDA_RECONFIG=y' ${kernelBuild}/.config
      grep -qx 'CONFIG_SND_HDA=m' ${kernelBuild}/.config
      flagsArray=()
      concatTo flagsArray makeFlags makeFlagsArray
      make "''${flagsArray[@]}" -j"$NIX_BUILD_CORES" M="$PWD/build/hda" \
        CFLAGS_MODULE='${appleFlags}' modules
      python3 ${./kernel-source-gate.py} deps --root "$PWD/build/hda" \
        --map "$PWD/build/hda/=sound/hda/" \
        --map "${kernel.dev}/lib/modules/${kernel.modDirVersion}/source/=" \
        build/hda/codecs/cirrus/.cs8409.o.cmd build/hda/codecs/cirrus/.cs8409-tables.o.cmd > deps.json
      runHook postBuild
    '';
    installPhase = ''
      runHook preInstall
      install -Dm644 build/hda/codecs/cirrus/${moduleName}.ko "$out/${modulePath}"
      install -Dm644 deps.json "$out/share/kernel-source-gate/deps.json"
      runHook postInstall
    '';
    # nixpkgs' kmod aggregator requires a kmodigest certificate beside every
    # external module; signing must follow stripping, so it runs here.
    postFixup = ''
      export LC_ALL=C
      module="$out/${modulePath}"
      ${lib.getExe buildPackages.kmodigest} "$module"
      test -s "$module.cer"
      if grep -aFq "$NIX_BUILD_TOP/" "$module"; then
        echo 'Build-directory reference remains in module output' >&2
        exit 1
      fi
      test "$(modinfo -F name "$module")" = snd_hda_codec_cs8409
      case "$(modinfo -F vermagic "$module")" in
        '${kernel.modDirVersion} '*) ;;
        *) echo 'Module/kernel release mismatch' >&2; exit 1 ;;
      esac
      missing=$(comm -23 \
        <(nm -u --format=posix "$module" | awk '{print $1}' | sort -u) \
        <(awk '{print $2}' ${kernelBuild}/Module.symvers | sort -u))
      test -z "$missing" || { echo "Unresolved kernel symbols: $missing" >&2; exit 1; }
      test -n "$(nm -u "$module")"
      if readelf -S "$module" | grep -q '\.debug_info'; then
        echo 'Diagnostic DWARF remains in module output' >&2
        exit 1
      fi
    '';

    meta = {
      description = "Apple CS8409 initialization module for pyrite's kernel";
      homepage = "https://github.com/davidjo/snd_hda_macbookpro";
      license = lib.licenses.gpl2Only;
      platforms = [ "x86_64-linux" ];
    };
  };
  gate = sourceGate { };
in
runCommand "${pname}-${version}"
  {
    inherit pname version;
    passthru = {
      inherit
        kernel
        build
        gate
        sourceGate
        recordedSources
        devHeaders
        ;
      sourceManifest = sourceGate { record = true; };
    };
    inherit (build) meta;
  }
  ''
    test -s ${gate}/sources.json
    mkdir -p "$out"
    cp -r ${build}/lib "$out/"
  ''
