# The secrets file nixbot gives the effects of github:sciexp/orbifold: two SSH
# keys for the public repository sciexp/ironstar, whose main those effects
# write. projection-deploy-key-ironstar signs the commits that go out and is
# registered as a signing key of sciexp-bot. projection-push-key-ironstar is the
# repository's deploy key and only pushes. They are two because GitHub refused
# as a deploy key a key that is registered as a signing key (observed once, not
# documented). Both public halves are committed, for registering at the forge.
# GitHub takes a deploy key for one repository only, hence a pair of generators
# for each, with the repository's name in them.
{ lib, ... }:
let
  # nixbot takes one file for each repository whose effects it runs, so a
  # second name here also needs something that joins the files.
  published = [ "ironstar" ];
  keyOf = repository: "projection-deploy-key-${repository}";
  pushKeyOf = repository: "projection-push-key-${repository}";
  forEach =
    nameOf: f:
    lib.genAttrs' published (repository: lib.nameValuePair (nameOf repository) (f repository));
in
{
  flake.modules.nixos.effects-orbifold-secrets =
    {
      config,
      pkgs,
      ...
    }:
    {
      vanixiets.secrets =
        forEach keyOf (repository: {
          files = {
            secrets.secret = true;
            "ssh.id_ed25519.pub".secret = false;
          };

          runtimeInputs = [
            pkgs.jq
            pkgs.openssh
          ];

          # nixbot runs onPush effects for a pushed tag too, from the tagged
          # commit, which need not be on main. The condition keeps the key from
          # such a run: nixbot-secret-conditions.patch has nixbot judge it for
          # every effect, also for one that declares no secretsMap.
          script = ''
            ssh-keygen -q -t ed25519 -N "" -C "${keyOf repository}" -f "$out/ssh.id_ed25519"
            jq -n --rawfile key "$out/ssh.id_ed25519" '{
              "${keyOf repository}": {
                condition: "isDefaultBranch",
                data: { privateKey: $key }
              }
            }' > "$out/secrets"
            rm "$out/ssh.id_ed25519"
          '';
        })
        // forEach pushKeyOf (repository: {
          dependencies = [ (keyOf repository) ];

          files = {
            # The joined file: this key and the signing key above it. systemd
            # loads it as a credential, which PID 1 reads as root, so the
            # default root owner suffices.
            secrets = {
              secret = true;
              restartUnits = [ "nixbot.service" ];
            };
            "ssh.id_ed25519.pub".secret = false;
          };

          runtimeInputs = [
            pkgs.jq
            pkgs.openssh
          ];

          script = ''
            ssh-keygen -q -t ed25519 -N "" -C "${pushKeyOf repository}" -f "$out/ssh.id_ed25519"
            jq -e --rawfile key "$out/ssh.id_ed25519" '
              if keys == ["${keyOf repository}"] then . else error("unexpected entries") end
              | . + {
                "${pushKeyOf repository}": {
                  condition: "isDefaultBranch",
                  data: { privateKey: $key }
                }
              }' "$in/${keyOf repository}/secrets" > "$out/secrets"
            rm "$out/ssh.id_ed25519"
          '';
        });

      # Forge-prefixed, unlike the allowlist entry in modules/nixos/nixbot.nix.
      services.nixbot.effects.perRepoSecretFiles."github:sciexp/orbifold" =
        config.vanixiets.secrets.${pushKeyOf "ironstar"}.files.secrets.path;
    };

  # The joined file holds the signing key too, so replacing either key makes
  # the file anew.
  flake.secretRotation.secrets = lib.mapAttrs' (name: lib.nameValuePair "vars:${name}") (
    forEach keyOf (repository: {
      origin = "generated";
      place = "github-cameron";
      procedure = "regenerate-and-mirror";
      class = "forge-token";
      mirrors = [ "vars:${pushKeyOf repository}" ];
    })
    // forEach pushKeyOf (repository: {
      origin = "generated";
      place = "github-cameron";
      procedure = "regenerate-and-mirror";
      class = "forge-token";
      mirrors = [ "vars:${keyOf repository}" ];
    })
  );
}
