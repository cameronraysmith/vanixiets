# checks.x86_64-linux.secret-recipients: the recipients of every encrypted file
# under secrets/, sops/secrets/ and vars/ are exactly the keys that the links
# beside it, or its .sops.yaml rule, name. No file elsewhere in the tree may be
# encrypted (secret-rotation-registry/recipients.py), except the secrets the
# tests under modules/vm-tests/ generate for themselves. sops-correspondence holds
# a linked machine to be among a vars/ file's recipients; this one also fails on
# a recipient too many there and under sops/secrets/. Its source is the whole
# tree, because an encrypted file can turn up anywhere in it; evaluating it
# reads no registry and no host.
{ self, lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks.secret-recipients = {
        class = "medium";
        measured = false;
      };
      checks.secret-recipients =
        let
          programs = lib.fileset.toSource {
            root = ./secret-rotation-registry;
            fileset = lib.fileset.unions [
              ./secret-rotation-registry/reader_keys.py
              ./secret-rotation-registry/recipients.py
            ];
          };
          python = pkgs.python3.withPackages (p: [ p.pyyaml ]);
        in
        pkgs.runCommand "secret-recipients"
          {
            passthru.meta.description = "Every encrypted file's recipients are exactly the keys its links or its .sops.yaml rule name";
          }
          ''
            ${python}/bin/python3 -B ${programs}/recipients.py ${self} | tee "$out"
          '';
    };
}
