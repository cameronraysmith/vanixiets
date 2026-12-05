# The source gate of an out-of-tree module: compares the kernel sources it
# compiles, includes or watches, the options they test, and the symbols it
# imports with `recorded`. Recorded headers under `devHeaders` must also be in
# kernel.dev's source tree, identical, and no patch the kernel derivation
# applies may touch `unpatched`, which the module compiles from kernel.src.
# `record = true` writes the manifest without comparing; `expectFailure`
# passes only if the comparison fails naming it. `devSource`, `symvers` and
# `kernelPatches` exist for the gate's mutants.
{
  lib,
  runCommand,
  python3,
  binutils,
  kernel,
}:
{
  name,
  build,
  module,
  recorded,
  prefixes,
  watched ? [ ],
  select ? [ ],
  devHeaders ? [ ],
  unpatched ? [ ],
  kernelPatches ? kernel.patches,
  devSource ? "${kernel.dev}/lib/modules/${kernel.modDirVersion}/source",
  symvers ? "${kernel.dev}/lib/modules/${kernel.modDirVersion}/build/Module.symvers",
  record ? false,
  expectFailure ? null,
}:
assert lib.all (path: lib.any (prefix: lib.hasPrefix prefix path) prefixes) watched;
let
  kernelBuild = "${kernel.dev}/lib/modules/${kernel.modDirVersion}/build";
  flags = lib.escapeShellArgs (
    [
      "--name"
      name
      "--kernel"
      kernel.version
    ]
    ++ lib.concatMap (p: [
      "--prefix"
      p
    ]) prefixes
    ++ lib.concatMap (p: [
      "--watched"
      p
    ]) watched
    ++ lib.concatMap (o: [
      "--select"
      o
    ]) select
    ++ lib.concatMap (p: [
      "--dev-header"
      p
    ]) devHeaders
    ++ lib.concatMap (p: [
      "--unpatched"
      p
    ]) unpatched
    ++ lib.concatMap (p: [
      "--kernel-patch"
      "${p}"
    ]) kernelPatches
  );
  compare = ''
    python3 ${./kernel-source-gate.py} manifest ${flags} \
      --tree tree --dev-source ${devSource} \
      --config ${kernelBuild}/.config --symvers ${symvers} \
      --deps ${build}/share/kernel-source-gate/deps.json --imports imports \
      --out "$out/sources.json"${lib.optionalString (!record) " --recorded ${recorded}"}'';
in
runCommand "${name}-source-${if record then "manifest" else "gate"}"
  {
    nativeBuildInputs = [
      python3
      binutils
    ];
  }
  ''
    mkdir -p tree "$out"
    tar -xJf ${kernel.src} --strip-components=1 -C tree \
      ${lib.concatMapStringsSep " " (p: "linux-${kernel.version}/${lib.removeSuffix "/" p}") prefixes}
    nm -u --format=posix ${build}/${module} | awk '{print $1}' > imports
    ${
      if expectFailure == null then
        compare
      else
        ''
          if ${compare} 2> gate.log; then
            echo 'the gate passed a mutated record' >&2
            exit 1
          fi
          cat gate.log
          grep -F -- ${lib.escapeShellArg expectFailure} gate.log
        ''
    }
  ''
