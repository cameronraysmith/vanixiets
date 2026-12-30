# flake.lib.machineKeyRule: the rule by which a host takes a commit only when it holds a machine key the
# commit names, as rows both programs that judge it run through:
# checks.x86_64-linux.fleet-converge-gate and fleet-deploy-request. Each
# program names a refusal in its own words, so a row says only whether the
# commit is taken. `files` holds <row>/key.txt, the host's key file, and
# <row>/key.json, the commit's; a row without one has none.
{ lib, ... }:
{
  flake.lib.machineKeyRule =
    pkgs:
    let
      # held   the identities in the key file, or its text, or null for no file
      # named  the identities whose public halves key.json lists, or its text, or
      #        null for no file
      # taken  whether both programs take the commit
      rows = {
        held = {
          held = [ "a" ];
          named = [ "a" ];
          taken = true;
        };
        secondNamed = {
          held = [
            "b"
            "a"
          ];
          named = [ "a" ];
          taken = true;
        };
        namedTwice = {
          held = [ "a" ];
          named = [
            "a"
            "a"
          ];
          taken = true;
        };
        oneOfTwoNamed = {
          held = [ "b" ];
          named = [
            "a"
            "b"
          ];
          taken = true;
        };
        noneInCommon = {
          held = [ "b" ];
          named = [ "a" ];
          taken = false;
        };
        noKeyFile = {
          held = null;
          named = [ "a" ];
          taken = false;
        };
        unparsedKeyFile = {
          held = "AGE-SECRET-KEY-1GARBAGE";
          named = [ "a" ];
          taken = false;
        };
        noIdentity = {
          held = "# no identity";
          named = [ "a" ];
          taken = false;
        };
        emptyKeyJson = {
          held = [ "a" ];
          named = [ ];
          taken = false;
        };
        noKeyJson = {
          held = [ "a" ];
          named = null;
          taken = false;
        };
        keyJsonNotJson = {
          held = [ "a" ];
          named = "not JSON";
          taken = false;
        };
      };
    in
    {
      inherit rows;
      files =
        pkgs.runCommand "machine-key-rule-files"
          {
            nativeBuildInputs = [
              pkgs.age
              pkgs.jq
            ];
          }
          ''
            age-keygen -pq -o a 2>/dev/null
            age-keygen -pq=false -o b 2>/dev/null
            public() { for name in "$@"; do age-keygen -y "$name"; done; }
            ${lib.concatStrings (
              lib.mapAttrsToList (name: row: ''
                mkdir -p "$out/${name}"
                ${lib.optionalString (row.held != null) (
                  if lib.isList row.held then
                    "cat ${toString row.held} >$out/${name}/key.txt"
                  else
                    "echo ${lib.escapeShellArg row.held} >$out/${name}/key.txt"
                )}
                ${lib.optionalString (row.named != null) (
                  if lib.isList row.named then
                    "public ${toString row.named} | jq -Rn '[inputs | {publickey: ., type: \"age\"}]' >$out/${name}/key.json"
                  else
                    "echo ${lib.escapeShellArg row.named} >$out/${name}/key.json"
                )}
              '') rows
            )}
          '';
    };
}
