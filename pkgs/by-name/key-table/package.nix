# key-table: writes the page of which key opens what and which key signs or
# signs in to a file; key_table.py's header has its usage. It reads the tree
# with the modules that checks.x86_64-linux.secret-recipients and
# secret-rotation-registry run. Its tests run in its build.
{
  writeShellApplication,
  lib,
  python3,
  nix,
}:
let
  python = python3.withPackages (p: [ p.pyyaml ]);
  treeReaders = ../../../modules/checks/secret-rotation-registry;
in
writeShellApplication {
  name = "key-table";
  runtimeInputs = [
    nix
    python
  ];
  runtimeEnv.PYTHONPATH = "${treeReaders}";
  text = ''exec python3 -B ${./key_table.py} "$@"'';
  derivationArgs.postCheck = ''
    PYTHONPATH=${treeReaders} KEY_TABLE=${./key_table.py} ${python}/bin/python3 -B ${./test_key_table.py}
  '';
  meta = {
    description = "Write the page of which key opens what and which key signs or signs in";
    license = lib.licenses.asl20;
    mainProgram = "key-table";
  };
}
