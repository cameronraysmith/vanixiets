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

          book = "public-sites-bucket";
          updater = "flake-updater-app";
          docs = "infra-docs-worker";
          docsAccount = "infra-docs-account";
          generators = lib.filterAttrs (
            name: _:
            lib.hasPrefix "projection-" name
            || lib.elem name [
              book
              updater
              docs
            ]
          ) config.vanixiets.secrets;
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
            projection-push-key-kinestar = "projection-push-key-kinestar";
            projection-push-key-totum = "projection-push-key-totum";
            projection-push-key-vanixiets = "projection-deploy-key-vanixiets";
          };
        in
        pkgs.runCommand "orbifold-effect-secrets"
          {
            nativeBuildInputs = [
              pkgs.jq
              pkgs.openssh
              pkgs.openssl
            ];
          }
          ''
            in=$PWD/made
            prompts=$PWD/typed
            mkdir typed
            id=$(printf 'id' | sha256sum | cut -c1-32)
            secret=$(printf 'secret' | sha256sum | cut -c1-64)
            # A pasted value can bring the end of its line along.
            echo "$id" >typed/access-key-id
            printf '%s' "$secret" >typed/secret-access-key
            openssl genrsa -traditional -out typed/private-key 2048
            token=cfat_$(printf 'token' | sha256sum | cut -c1-48)
            echo "$token" >typed/token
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
            [ "$names" = "${
              toString (
                lib.naturalSort (
                  lib.attrNames expected
                  ++ [
                    book
                    updater
                    docs
                    docsAccount
                  ]
                )
              )
            }" ] || {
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
            jq -e --arg id "$id" --arg secret "$secret" '."${book}" == {
              condition: "isDefaultBranch",
              data: { accessKeyId: $id, secretAccessKey: $secret }
            }' joined.json >/dev/null || {
              echo "${book} is not what was typed"
              exit 1
            }
            jq -j '."${updater}".data.privateKey' joined.json | cmp - typed/private-key
            [ "$(jq -r '."${updater}".condition' joined.json)" = isDefaultBranch ]
            echo "not a key" >typed/private-key
            if (out=$(mktemp -d); ${generators.${updater}.script}) 2>/dev/null; then
              echo "${updater} takes what is no private key"
              exit 1
            fi
            jq -e --arg token "$token" '
              ."${docs}" == { condition: "isDefaultBranch", data: { value: $token } }
              and ."${docsAccount}".condition == "isDefaultBranch"
              and (."${docsAccount}".data.value | test("^[0-9a-f]{32}$"))
            ' joined.json >/dev/null || {
              echo "${docs} is not what was typed, or the account is missing"
              exit 1
            }
            # A user's token, which reaches whatever its user does, is refused, and
            # the refusal does not show it.
            echo "cfut_''${token#cfat_}" >typed/token
            if (out=$(mktemp -d); ${generators.${docs}.script}) 2>refusal; then
              echo "${docs} takes what is no token of an account"
              exit 1
            fi
            if grep -qF "''${token#cfat_}" refusal; then
              echo "${docs} shows what it refuses"
              exit 1
            fi
            # The two values swapped, which is the mistake a page with both invites.
            mv typed/access-key-id typed/other
            mv typed/secret-access-key typed/access-key-id
            mv typed/other typed/secret-access-key
            if (out=$(mktemp -d); ${generators.${book}.script}) 2>/dev/null; then
              echo "${book} takes the two values in each other's place"
              exit 1
            fi
            touch $out
          '';
    };
}
