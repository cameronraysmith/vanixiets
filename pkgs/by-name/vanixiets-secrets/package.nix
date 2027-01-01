{
  lib,
  writeShellApplication,
  bitwarden-cli,
  coreutils,
  fd,
  findutils,
  gh,
  jq,
  sops,
  ssh-to-age,
}:
let
  # withScript builds the same program around another script, so that
  # checks.x86_64-linux.vanixiets-secrets can run mutants of it with the
  # stubs it passes in.
  withScript =
    text:
    writeShellApplication {
      name = "vanixiets-secrets";
      runtimeInputs = [
        bitwarden-cli
        coreutils
        fd
        findutils
        gh
        jq
        sops
        ssh-to-age
      ];
      inheritPath = false;
      inherit text;
      passthru = { inherit withScript; };
      meta = {
        description = "Show, check, validate and re-key the legacy sops secrets, set the repository's GitHub secrets, and provision bridge keys from Bitwarden";
        license = lib.licenses.asl20;
        mainProgram = "vanixiets-secrets";
      };
    };
in
withScript (builtins.readFile ./vanixiets-secrets.sh)
