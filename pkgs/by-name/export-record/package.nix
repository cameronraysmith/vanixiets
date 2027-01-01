# export-record: records for the telemetry store which public commit each push
# to a monorepo's main became. export-record.service on magnetite runs it
# (modules/nixos/export-record.nix), and checks.x86_64-linux.export-record tests
# it. psql comes from the caller's PATH, so that it fits the database's version.
{
  lib,
  writers,
  makeWrapper,
  symlinkJoin,
  python3Packages,
  git,
}:
let
  unwrapped = writers.writePython3Bin "export-record" {
    flakeIgnore = [ "E501" ];
    libraries = [ python3Packages.zstandard ];
  } (builtins.readFile ./export_record.py);
in
symlinkJoin {
  name = "export-record";
  paths = [ unwrapped ];
  nativeBuildInputs = [ makeWrapper ];
  postBuild = ''
    wrapProgram $out/bin/export-record --prefix PATH : ${lib.makeBinPath [ git ]}
  '';
  meta = {
    description = "Record which public commit each push to a monorepo's main became";
    license = lib.licenses.asl20;
    mainProgram = "export-record";
    platforms = lib.platforms.unix;
  };
}
