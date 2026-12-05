# The kernel's own hci_uart with the six-line BCM power-transition wake
# omission. The module reaches pyrite only through its source gate
# (kernel-source-gate.nix); pkgs/kernel-modules/README.md says what to compare
# when the gate fails.
{
  lib,
  buildPackages,
  runCommand,
  binutils,
  kernel,
  kernelModuleMakeFlags,
  python3,
  kmod,
}:
let
  pname = "hci-uart-macbook";
  version = "0-unstable-2026-09-14-${release}";
  release = kernel.modDirVersion;
  modulePath = "lib/modules/${release}/updates/bluetooth/hci_uart.ko";
  kernelBuild = "${kernel.dev}/lib/modules/${release}/build";
  recordedSources = ./hci-uart-macbook.sources.json;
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
          # The patched object only: the other six are the kernel's driver as
          # the kernel itself would build it. kernel.dev carries no
          # drivers/bluetooth headers, so none is compared with it.
          prefixes = [ "drivers/bluetooth/" ];
          watched = [ "drivers/bluetooth/Makefile" ];
          # The driver, btbcm.h among it, is compiled from kernel.src, not the
          # kernel's patched tree.
          unpatched = [ "drivers/bluetooth/" ];
          select = [
            "CONFIG_BT_HCIUART"
            "CONFIG_BT_HCIUART_BCM"
            "CONFIG_BT_HCIUART_SERDEV"
            "CONFIG_MODULE_SIG"
            "CONFIG_MODVERSIONS"
            "CONFIG_SERIAL_DEV_BUS"
          ];
        }
        // args
      );
  build = kernel.stdenv.mkDerivation {
    pname = "${pname}-build";
    inherit version;
    src = kernel.src;

    # This C-only target needs neither the fabricated uname nor Rust compilation tools.
    nativeBuildInputs =
      builtins.filter (
        p:
        !(lib.elem (lib.getName p) [
          "uname"
          "rustc"
          "rust-bindgen-unwrapped"
        ])
      ) kernel.moduleBuildDependencies
      ++ [
        python3
        kmod
      ];
    inherit (kernel) hardeningDisable;
    dontConfigure = true;
    # Relocatable kernel ELF is not a patchelf/RPATH-audit input.
    dontPatchELF = true;
    noAuditTmpdir = true;
    stripDebugList = [ "lib/modules" ];
    stripDebugFlags = [ "--strip-debug" ];
    disallowedReferences = [
      kernel.dev
      kernel.src
    ];
    failureHook = "echo \"${pname}: the kernel's sources may have moved; see pkgs/kernel-modules/README.md\" >&2";
    enableParallelBuilding = true;

    unpackPhase = ''
      runHook preUnpack
      mkdir bluetooth unpatched
      tar -xJf "$src" --strip-components=3 -C bluetooth linux-${kernel.version}/drivers/bluetooth
      cp -r bluetooth/. unpatched/
      runHook postUnpack
    '';
    patchPhase = ''
      runHook prePatch
      patch --batch --fuzz=0 -d bluetooth -p1 < ${./hci-uart-macbook.patch}
      python3 - <<'PY'
      from pathlib import Path
      old = Path('unpatched/hci_bcm.c').read_text()
      new = Path('bluetooth/hci_bcm.c').read_text()
      call = '\terr = dev->set_device_wakeup(dev, powered);\n\tif (err)\n\t\tgoto err_revert_shutdown;\n\n'
      cleanup = 'err_revert_shutdown:\n\tdev->set_shutdown(dev, !powered);\n'
      assert old.count(call) == old.count(cleanup) == 1
      assert new == old.replace(call, "").replace(cleanup, "")
      for p in Path('unpatched').rglob('*'):
          if p.is_file() and p.name != 'hci_bcm.c':
              assert p.read_bytes() == (Path('bluetooth') / p.relative_to('unpatched')).read_bytes(), p
      assert new.count('bdev->set_device_wakeup(bdev, false)') == 1
      assert new.count('bdev->set_device_wakeup(bdev, true)') == 1
      print('exact six-line historical omission; other driver sources and suspend/resume unchanged')
      PY
      runHook postPatch
    '';
    makeFlags = kernelModuleMakeFlags;
    buildPhase = ''
      runHook preBuild
      cp -a ${kernelBuild} prepared
      chmod -R u+w prepared
      test "$(cat prepared/include/config/kernel.release)" = '${release}'
      flagsArray=()
      concatTo flagsArray makeFlags makeFlagsArray
      make "''${flagsArray[@]}" KBUILD_OUTPUT="$PWD/prepared" -C "$PWD/prepared" \
        -j"$NIX_BUILD_CORES" M="$PWD/bluetooth" V=1 hci_uart.ko
      test "$(find bluetooth -name '*.ko' | wc -l)" -eq 1
      python3 - <<'PY'
      from pathlib import Path
      expected = {'hci_ldisc.o', 'hci_serdev.o', 'hci_h4.o', 'hci_bcsp.o', 'hci_ll.o', 'hci_bcm.o', 'hci_qca.o'}
      actual = {Path(s).name for s in Path('bluetooth/hci_uart.mod').read_text().split()}
      assert actual == expected, actual
      print('all seven native UART constituent objects retained')
      PY
      python3 ${./kernel-source-gate.py} deps --root "$PWD/bluetooth" \
        --map "$PWD/bluetooth/=drivers/bluetooth/" \
        --map "${kernel.dev}/lib/modules/${release}/source/=" \
        bluetooth/.hci_bcm.o.cmd > deps.json
      runHook postBuild
    '';
    installPhase = ''
      runHook preInstall
      install -Dm644 bluetooth/hci_uart.ko "$out/${modulePath}"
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
      test "$(find "$out/lib" -type f | wc -l)" -eq 2
      test "$(modinfo -F name "$module")" = hci_uart
      case "$(modinfo -F vermagic "$module")" in
        '${release} '*) ;;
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
      if grep -aFq "$NIX_BUILD_TOP/" "$module"; then
        echo 'Build-directory reference remains in module output' >&2
        exit 1
      fi
    '';

    meta = {
      description = "Experimental BCM UART power-transition wake omission for Pyrite's kernel";
      homepage = "https://github.com/leifliddy/macbook12-bluetooth-driver";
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
        ;
      sourceManifest = sourceGate { record = true; };
      devHeaders = [ ];
    };
    inherit (build) meta;
  }
  ''
    test -s ${gate}/sources.json
    mkdir -p "$out"
    cp -r ${build}/lib "$out/"
  ''
