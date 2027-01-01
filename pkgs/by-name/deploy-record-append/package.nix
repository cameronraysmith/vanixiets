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
let
  text =
    "hostForm=${lib.escapeShellArg (import ./host-form.nix)}\n"
    + builtins.readFile ./deploy-record-append.sh;
  build =
    name: description: text:
    writeShellApplication {
      inherit name text;
      runtimeInputs = [
        coreutils
        flock
        jq
      ];
      meta = {
        inherit description;
        license = lib.licenses.asl20;
        mainProgram = name;
      };
    };
  begin = lib.splitString "# package.nix cuts this block" text;
  end = lib.splitString "# end of the lock block\n" (lib.last begin);
in
(build "deploy-record-append"
  "Append one line to the host's deploy record under its lock, with a strictly increasing millisecond timestamp"
  text
).overrideAttrs
  {
    # The same program without the lock, for fleet-converge-gate alone, which
    # calls it while it holds the lock; the program itself would wait for its
    # own caller. No host installs it.
    passthru.held =
      build "deploy-record-append-held" "deploy-record-append for a caller that holds the record's lock"
        (
          lib.throwIf (
            lib.length begin != 2 || lib.length end != 2
          ) "deploy-record-append.sh has no lock block to cut" (lib.head begin + lib.last end)
        );
  }
