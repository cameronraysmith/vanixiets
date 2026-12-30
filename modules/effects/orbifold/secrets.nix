# The secrets file nixbot gives the effects of github:sciexp/orbifold: SSH keys
# for the repositories whose main those effects write, the key of the bucket at
# Cloudflare R2 that holds the public static websites, that of the App that
# opens the weekly update's pull requests, and the token that deploys the Worker
# infra-docs.
# projection-deploy-key-ironstar signs all commits that go out, as sciexp-bot.
# projection-push-key-<repository> only pushes, one for each, since GitHub takes
# a deploy key for one repository only and refused one that is registered as a
# signing key (observed once, not documented). The public halves are committed,
# for registering at the forge.
{ config, lib, ... }:
let
  inherit (config.flake.lib) vars;

  # Both generators for ironstar. vanixiets has the first alone, whose key was
  # made before the two were told apart: it pushes, and signs nothing.
  keyed = [
    "ironstar"
    "vanixiets"
  ];
  pushKeyed = [ "ironstar" ];
  # Private copies. Nothing signs their commits, so each has the key that pushes
  # alone, and making it needs no other secret.
  pushOnly = [
    "kinestar"
    "totum"
  ];
  joiner = "nixbot-secrets-orbifold";

  # nixbot takes one file for each repository whose effects it runs, so a unit
  # joins these before nixbot starts: a name for each, and the generator whose
  # `secrets` it is.
  joined = {
    ironstar = pushKeyOf "ironstar";
    vanixiets = keyOf "vanixiets";
    sites = sitesKey;
    updater = updaterKey;
    docs = docsToken;
  }
  // lib.genAttrs pushOnly pushKeyOf;

  # Typed by a person. It can read and write the objects of the bucket
  # sciexp-public-sites, and reaches no other bucket and no setting.
  sitesKey = "public-sites-bucket";

  # The private key of the GitHub App sciexp-flake-updater, which may write files
  # and pull requests of the repositories it is installed on. GitHub sets no rules
  # for main in a private repository on this plan, so it can write main there too.
  updaterKey = "flake-updater-app";

  # Typed by a person: the token of the Cloudflare account that may read, change
  # and deploy the Worker infra-docs, and nothing else. It may not delete it, and
  # it reaches no other Worker, no address, no DNS and no bucket.
  # Cloudflare lists it as orbifold-vanixiets-docs.
  docsToken = "infra-docs-worker";
  # The account the Worker is in. It is not secret, since the address of every
  # bucket names it, but an effect takes both variables from its secrets file.
  docsAccount = "infra-docs-account";
  account = "1ece4a9a8f092f8cbdd679d22b9ecb1f";

  # Entries that the effects ask for under another name than their file has.
  names.${keyOf "vanixiets"} = pushKeyOf "vanixiets";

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
    repositories: nameOf: f:
    lib.genAttrs' repositories (repository: lib.nameValuePair (nameOf repository) (f repository));
  # systemd loads a joined file as a credential, which PID 1 reads as root, so
  # the default root owner suffices.
  secretsFile =
    generator:
    {
      secret = true;
    }
    // lib.optionalAttrs (lib.elem generator (lib.attrValues joined)) {
      restartUnits = [
        "${joiner}.service"
        "nixbot.service"
      ];
    };

  # A key pair, the private half in `secrets` under the generator's own name.
  keyPair = pkgs: generator: {
    files = {
      secrets = secretsFile generator;
      "ssh.id_ed25519.pub".secret = false;
    };

    runtimeInputs = [
      pkgs.jq
      pkgs.openssh
    ];

    # nixbot runs onPush effects for a pushed tag too, from the tagged commit,
    # which need not be on main. The condition keeps the key from such a run:
    # nixbot-secret-conditions.patch has nixbot judge it for every effect, also
    # for one that declares no secretsMap.
    script = ''
      ssh-keygen -q -t ed25519 -N "" -C "${generator}" -f "$out/ssh.id_ed25519"
      jq -n --rawfile key "$out/ssh.id_ed25519" '{
        "${generator}": {
          condition: "isDefaultBranch",
          data: { privateKey: $key }
        }
      }' > "$out/secrets"
      rm "$out/ssh.id_ed25519"
    '';
  };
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
        forEach keyed keyOf (repository: keyPair pkgs (keyOf repository))
        // forEach pushOnly pushKeyOf (repository: keyPair pkgs (pushKeyOf repository))
        // forEach pushKeyed pushKeyOf (repository: {
          dependencies = [ (keyOf repository) ];

          files = {
            # This key and the signing key above it, in one file.
            secrets = secretsFile (pushKeyOf repository);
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
        })
        // {
          ${sitesKey} = {
            prompts =
              lib.mapAttrs
                (_: label: {
                  description = ''
                    ${label} of the R2 API token that may read and write objects in
                    the bucket sciexp-public-sites, and nothing else.
                  '';
                  type = "hidden";
                  persist = false;
                  display = {
                    group = "public websites";
                    inherit label;
                  };
                })
                {
                  access-key-id = "Access Key ID";
                  secret-access-key = "Secret Access Key";
                };

            files.secrets = secretsFile sitesKey;

            runtimeInputs = [ pkgs.jq ];

            script = ''
              jq -en --rawfile id "$prompts/access-key-id" --rawfile key "$prompts/secret-access-key" '
                def typed($length): sub("\\s+$"; "") | if test("^[0-9a-f]{\($length)}$") then . else error("not \($length) characters of 0-9 and a-f") end;
                {
                  "${sitesKey}": {
                    condition: "isDefaultBranch",
                    data: { accessKeyId: ($id | typed(32)), secretAccessKey: ($key | typed(64)) }
                  }
                }' > "$out/secrets"
            '';
          };

          ${updaterKey} = {
            prompts.private-key = {
              description = "Private key (PEM) of the GitHub App sciexp-flake-updater.";
              type = "multiline-hidden";
              persist = false;
            };

            files.secrets = secretsFile updaterKey;

            runtimeInputs = [ pkgs.jq ];

            script = ''
              jq -en --rawfile key "$prompts/private-key" '
                if $key | test("^-----BEGIN (RSA )?PRIVATE KEY-----\n[^-]+-----END (RSA )?PRIVATE KEY-----\\s*$") then . else error("not a private key in PEM") end
                | {
                  "${updaterKey}": {
                    condition: "isDefaultBranch",
                    data: { privateKey: $key }
                  }
                }' > "$out/secrets"
            '';
          };

          ${docsToken} = {
            prompts.token = {
              description = ''
                Account API token of Cloudflare, scope "Specified Workers" with
                infra-docs alone, permission "Individual Workers: Editor".
              '';
              type = "hidden";
              persist = false;
            };

            files.secrets = secretsFile docsToken;

            runtimeInputs = [ pkgs.jq ];

            # Cloudflare writes such a token as cfat_, 40 characters and a checksum:
            # https://developers.cloudflare.com/fundamentals/api/get-started/token-formats/
            script = ''
              jq -en --rawfile token "$prompts/token" '
                ($token | sub("\\s+$"; ""))
                | if test("^cfat_[A-Za-z0-9_-]{41,80}$") then . else error("not an account API token of Cloudflare") end
                | {
                  "${docsToken}": { condition: "isDefaultBranch", data: { value: . } },
                  "${docsAccount}": { condition: "isDefaultBranch", data: { value: "${account}" } }
                }' > "$out/secrets"
            '';
          };
        };

      # nixbot would not start without one of them.
      assertions = map (generator: {
        assertion = vars.exists {
          machine = config.networking.hostName;
          inherit generator;
          file = "secrets";
        };
        message = "the key ${generator} is not in the repository; create it with `clan vars generate ${config.networking.hostName} --generator ${generator}`";
      }) (lib.attrValues joined);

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
          ExecStart = "${lib.getExe pkgs.join-effect-secrets} /run/${joiner}/secrets.json ${builtins.toFile "exceptions.json" (builtins.toJSON exceptions)} ${builtins.toFile "names.json" (builtins.toJSON names)} ${
            lib.concatMapStringsSep " " (name: "%d/${name}") (lib.attrNames joined)
          }";
          PrivateNetwork = true;
          ProtectSystem = "strict";
          NoNewPrivileges = true;
        };
      };
    };

  # ironstar's second file holds the signing key too, so replacing either key
  # makes that file anew.
  flake.secretRotation.secrets = lib.mapAttrs' (name: lib.nameValuePair "vars:${name}") (
    forEach keyed keyOf (repository: {
      origin = "generated";
      place = "github-cameron";
      procedure = "regenerate-and-mirror";
      class = "forge-token";
      mirrors = lib.optional (lib.elem repository pushKeyed) "vars:${pushKeyOf repository}";
    })
    // forEach pushKeyed pushKeyOf (repository: {
      origin = "generated";
      place = "github-cameron";
      procedure = "regenerate-and-mirror";
      class = "forge-token";
      mirrors = [ "vars:${keyOf repository}" ];
    })
    // forEach pushOnly pushKeyOf (_: {
      origin = "generated";
      place = "github-cameron";
      procedure = "regenerate-and-mirror";
      class = "forge-token";
    })
    // {
      ${sitesKey} = {
        origin = "issued";
        place = "cloudflare";
        procedure = "reissue-prompt";
        class = "cloud-admin";
        ends = "never";
        overlap = true;
      };
      ${updaterKey} = {
        origin = "issued";
        place = "github-cameron";
        procedure = "reissue-prompt";
        class = "app-key";
        overlap = true;
      };
      ${docsToken} = {
        origin = "issued";
        place = "cloudflare";
        procedure = "reissue-prompt";
        class = "cloud-admin";
        ends = "2027-12-31";
        overlap = true;
      };
    }
  );
}
