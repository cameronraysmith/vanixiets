# checks.x86_64-linux.orbifold-effect-secrets: the secrets file that nixbot gets
# for sciexp/orbifold's effects has every key those effects ask for, under the
# name they ask for. The generators that magnetite declares make throwaway keys,
# and the program that joins the files on magnetite runs with the arguments of
# its unit there.
{ self, ... }:
{
  perSystem =
    {
      lib,
      pkgs,
      self',
      system,
      ...
    }:
    lib.mkIf (system == "x86_64-linux") {
      testSizes.checks.orbifold-effect-secrets = {
        class = "small";
        measured = false;
      };

      checks.orbifold-effect-secrets =
        let
          inherit (self.nixosConfigurations.magnetite) config;
          file = config.services.nixbot.effects.perRepoSecretFiles."github:sciexp/orbifold";
          unit = config.systemd.services.nixbot-secrets-orbifold.serviceConfig;
          arguments = lib.tail (lib.splitString " " unit.ExecStart);

          generators = lib.filterAttrs (name: _: lib.hasPrefix "projection-" name) config.vanixiets.secrets;
          # A generator's dependencies before it.
          ordered =
            (lib.toposort (a: b: lib.elem a generators.${b}.dependencies) (lib.attrNames generators)).result;
          credentials = map (lib.splitString ":") unit.LoadCredential;
          generatorOf =
            path: lib.head (lib.attrNames (lib.filterAttrs (_: g: g.files.secrets.path == path) generators));

          # Each entry the effects ask for, and the generator that makes its key.
          expected = {
            projection-deploy-key-ironstar = "projection-deploy-key-ironstar";
            projection-push-key-ironstar = "projection-push-key-ironstar";
            projection-push-key-vanixiets = "projection-deploy-key-vanixiets";
          };
        in
        pkgs.runCommand "orbifold-effect-secrets"
          {
            nativeBuildInputs = [
              pkgs.jq
              pkgs.openssh
            ];
          }
          ''
            in=$PWD/made
            ${lib.concatMapStrings (name: ''
              mkdir -p "$in/${name}"
              (
                out=$in/${name}
                ${generators.${name}.script}
              )
            '') ordered}
            mkdir loaded
            ${lib.concatMapStrings (credential: ''
              cp "$in/${generatorOf (lib.last credential)}/secrets" "loaded/${lib.head credential}"
            '') credentials}
            ${lib.getExe self'.packages.join-effect-secrets} ${
              lib.replaceStrings [ file "%d/" ] [ "joined.json" "loaded/" ] (toString arguments)
            }

            names=$(jq -r 'keys | join(" ")' joined.json)
            [ "$names" = "${toString (lib.attrNames expected)}" ] || {
              echo "the joined file has the entries: $names"
              exit 1
            }
            ${lib.concatStrings (
              lib.mapAttrsToList (entry: generator: ''
                [ "$(jq -r '."${entry}".condition' joined.json)" = isDefaultBranch ]
                (umask 077 && jq -j '."${entry}".data.privateKey' joined.json >key)
                [ "$(ssh-keygen -y -f key | cut -d' ' -f1,2)" = "$(cut -d' ' -f1,2 "$in/${generator}/ssh.id_ed25519.pub")" ] || {
                  echo "${entry} is not the key of ${generator}"
                  exit 1
                }
              '') expected
            )}
            touch $out
          '';
    };
}
