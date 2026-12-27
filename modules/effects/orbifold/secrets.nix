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
  published = [ "ironstar" ];
  joiner = "nixbot-secrets-orbifold";

  # nixbot takes one file for each repository whose effects it runs, so a unit
  # joins these before nixbot starts: a name for each, and the generator whose
  # `secrets` it is.
  joined.ironstar = pushKeyOf "ironstar";

  # The joining program gives each entry the condition isDefaultBranch, which
  # keeps it from the run of a pushed tag. A push to main, an event of a pull
  # request or a build, and a schedule satisfy it, since nixbot runs the last
  # two from main. Only an entry that must reach another run belongs here, as
  # <entry> = { condition; reason; }.
  #
  # The condition does not hold back a pull request's own onPush effects,
  # because nixbot names such a run by the branch the pull request goes into.
  # Only effects_on_pull_requests in orbifold's nixbot.toml does, which is off
  # unless that file sets it, and orbifold's check of its commits refuses a
  # file that does. The two belong together.
  exceptions = { };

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
      lib,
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
            # This key and the signing key above it, in one file. systemd
            # loads it as a credential, which PID 1 reads as root, so the
            # default root owner suffices.
            secrets = {
              secret = true;
              restartUnits = [
                "${joiner}.service"
                "nixbot.service"
              ];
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
      services.nixbot.effects.perRepoSecretFiles."github:sciexp/orbifold" = "/run/${joiner}/secrets.json";

      # nixbot requires it: without the file nixbot would not start either, and
      # a restart here restarts nixbot, which reads its credentials at start.
      systemd.services.${joiner} = {
        description = "Join the secrets files of sciexp/orbifold's effects";
        before = [ "nixbot.service" ];
        requiredBy = [ "nixbot.service" ];
        # Stopping it first would stop nixbot and leave it stopped.
        stopIfChanged = false;
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          RuntimeDirectory = joiner;
          RuntimeDirectoryMode = "0700";
          LoadCredential = lib.mapAttrsToList (
            name: generator: "${name}:${config.vanixiets.secrets.${generator}.files.secrets.path}"
          ) joined;
          ExecStart = "${lib.getExe pkgs.join-effect-secrets} /run/${joiner}/secrets.json ${pkgs.writeText "exceptions.json" (builtins.toJSON exceptions)} ${
            lib.concatMapStringsSep " " (name: "%d/${name}") (lib.attrNames joined)
          }";
          PrivateNetwork = true;
          ProtectSystem = "strict";
          NoNewPrivileges = true;
        };
      };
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
