# darwin-vm-test: the darwin clone tests' runner, apps.darwin-vm-test. It is a
# Python program over nixpkgs' test driver, so a clone test's script uses the
# NixOS tests' assertion vocabulary; it invokes the pin's tart by store path,
# and the host, operator account and base it acts on are built in.
# checks.aarch64-darwin.darwin-vm-test-driver runs driver_check.py against a
# stub tart. Only aarch64-darwin is packaged; elsewhere this file yields null.
{
  lib,
  stdenv,
  inputs,
  python3,
  nixos-test-driver,
  tart,
  makeWrapper,
  writeText,
  fetchurl,
  # The records root and its row file and passing-record directory, from
  # flake.lib.devloopCollection, their one source.
  recordsRoot ? inputs.self.lib.devloopCollection.darwinVmTestRecordsRoot,
  rowFile ? inputs.self.lib.devloopCollection.darwinRuntimeTestResultFile,
  passedDir ? inputs.self.lib.devloopCollection.darwinVmTestPassedDir,
}:
let
  # Tart 2.42.0 or later: earlier versions leak a descriptor per `tart exec`
  # until the VM process crashes.
  tartRelease = tart.overrideAttrs (_: {
    version = "2.42.0";
    src = fetchurl {
      url = "https://github.com/openai/tart/releases/download/2.42.0/tart.tar.gz";
      hash = "sha256-qV3aIUtfZ2KYQw1mWoF0mS5rMA3SDGUzhbYEga6Bnd8=";
    };
  });
  # The driver is an application, not a module: its own Python dependencies
  # form the interpreter, and its sources join them through PYTHONPATH.
  python = python3.withPackages (
    _: lib.filter (d: (d.pythonModule or false) != false) nixos-test-driver.propagatedBuildInputs
  );
  pythonPath = "${nixos-test-driver}/${python3.sitePackages}";
  config = writeText "darwin-vm-test.json" (
    builtins.toJSON {
      tart = lib.getExe tartRelease;
      host = "stibnite";
      operator = inputs.self.lib.hosts.stibnite.deployUser;
      inherit recordsRoot rowFile passedDir;
      base = inputs.self.lib.darwinVmTestBase // {
        name = "vanixiets-darwin-base";
      };
    }
  );
in
if stdenv.hostPlatform.system != "aarch64-darwin" then
  null
else
  stdenv.mkDerivation {
    name = "darwin-vm-test";
    dontUnpack = true;
    nativeBuildInputs = [ makeWrapper ];
    installPhase = ''
      runHook preInstall
      install -Dm644 ${./darwin_vm_test.py} $out/lib/darwin-vm-test/darwin_vm_test.py
      PYTHONPATH=$out/lib/darwin-vm-test:${pythonPath} ${python.interpreter} -c 'import darwin_vm_test'
      makeWrapper ${python.interpreter} $out/bin/darwin-vm-test \
        --add-flags "-m darwin_vm_test" \
        --prefix PYTHONPATH : $out/lib/darwin-vm-test:${pythonPath} \
        --set DARWIN_VM_TEST_CONFIG ${config}
      runHook postInstall
    '';
    passthru = {
      inherit python pythonPath config;
      driverCases = ./driver_check.py;
    };
    meta = {
      description = "Run a darwin clone test in a disposable Tart clone on stibnite";
      license = lib.licenses.mit;
      mainProgram = "darwin-vm-test";
      platforms = [ "aarch64-darwin" ];
    };
  }
