# deploy-record-append: the one writer of a host's deploy record
# (/var/log/deploy-record.jsonl). modules/system/deploy-record.nix installs it
# on every NixOS and darwin host at /run/current-system/sw/bin and runs it
# from the activation snippet.
{
  lib,
  writeShellApplication,
  coreutils,
  flock,
  jq,
}:
writeShellApplication {
  name = "deploy-record-append";
  runtimeInputs = [
    coreutils
    flock
    jq
  ];
  text = builtins.readFile ./deploy-record-append.sh;
  meta = {
    description = "Append one line to the host's deploy record under its lock, with a strictly increasing millisecond timestamp";
    license = lib.licenses.mit;
    mainProgram = "deploy-record-append";
  };
}
