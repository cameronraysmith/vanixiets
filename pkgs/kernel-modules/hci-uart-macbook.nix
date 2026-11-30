{
  lib,
  buildPackages,
  kernel,
  kernelModuleMakeFlags,
  python3,
  kmod,
}:
let
  release = kernel.modDirVersion;
  kernelBuild = "${kernel.dev}/lib/modules/${release}/build";
  # ~keep 6.18.65 leaves drivers/bluetooth's hci_uart sources byte-identical; its four header changes compile in from the same kernel tree.
  prepared = {
    "6.18.64" = {
      config = "f3b02781525efd5fb71e11d367f88252c2fd7127ecab98faaeb62ef71db8ea5c";
      symvers = "d5f0a23a18f44adfed663d55b18bc257bd0e44cd5310301ec4faacea6a2b79c7";
      autoconf = "16db6f667e784ca2d6c2a53937b08afe97204c87616e37271dc62b1d918993bd";
    };
    "6.18.65" = {
      config = "8be538dac0aeb7d6343bd91607ec1a74cf2ca653d833526507f5d10ca5600f9d";
      symvers = "8017ffeb607caba9984868c9c0fb5b79cbcf2901577b81de356677345a831896";
      autoconf = "5e90bb571c8ff1f88e7419cf2b9fab09779cde548dd2e318e4f12bad2e83552b";
    };
  };
  checked = prepared.${kernel.version};
in
assert lib.assertMsg (prepared ? ${kernel.version} && release == kernel.version)
  "hci-uart-macbook: only Linux 6.18.64 and 6.18.65 have been checked; revalidate source, prepared configuration, ABI and effective module selection before updating";
kernel.stdenv.mkDerivation {
  pname = "hci-uart-macbook";
  version = "0-unstable-2026-09-14-${release}";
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
  enableParallelBuilding = true;

  unpackPhase = ''
    runHook preUnpack
    mkdir bluetooth unpatched
    tar -xJf "$src" --strip-components=3 -C bluetooth linux-${kernel.version}/drivers/bluetooth
    cp -r bluetooth/. unpatched/
    echo '7745ad8c06dd7145004524e35f31f7860d067cc3521ea30a5588085155c2e683  bluetooth/hci_bcm.c' | sha256sum -c -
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
    sha256sum -c <<'HASHES'
    ${checked.config}  prepared/.config
    ${checked.symvers}  prepared/Module.symvers
    ${checked.autoconf}  prepared/include/generated/autoconf.h
    HASHES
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
    runHook postBuild
  '';
  installPhase = ''
    runHook preInstall
    install -Dm644 bluetooth/hci_uart.ko "$out/lib/modules/${release}/updates/bluetooth/hci_uart.ko"
    runHook postInstall
  '';
  # nixpkgs' kmod aggregator requires a kmodigest certificate beside every
  # external module; signing must follow stripping, so it runs here.
  postFixup = ''
    export LC_ALL=C
    module="$out/lib/modules/${release}/updates/bluetooth/hci_uart.ko"
    ${lib.getExe buildPackages.kmodigest} "$module"
    test -s "$module.cer"
    test "$(find "$out" -type f | wc -l)" -eq 2
    test "$(modinfo -F name "$module")" = hci_uart
    test "$(modinfo -F srcversion "$module")" = 08EDC4DC96F685051041C6D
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

  passthru = { inherit kernel; };
  meta = {
    description = "Experimental BCM UART power-transition wake omission for Pyrite's checked kernel";
    homepage = "https://github.com/leifliddy/macbook12-bluetooth-driver";
    license = lib.licenses.gpl2Only;
    platforms = [ "x86_64-linux" ];
  };
}
