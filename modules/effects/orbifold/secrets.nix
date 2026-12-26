# The secrets file nixbot gives the effects of github:sciexp/orbifold. Its one
# entry is an SSH deploy key for sciexp/vanixiets, whose main and
# deploy-proposed those effects write; the public half is committed beside it
# for registering at the forge. GitHub takes a deploy key for one repository
# only, hence the repository in the entry's name.
_: {
  flake.modules.nixos.effects-orbifold-secrets =
    {
      config,
      pkgs,
      ...
    }:
    {
      vanixiets.secrets.projection-deploy-key-vanixiets = {
        files = {
          # systemd loads the file as a credential, which PID 1 reads as root,
          # so the default root owner suffices.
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

        # nixbot runs onPush effects for a pushed tag too, from the tagged
        # commit, which need not be on main. The condition keeps the key from
        # such a run: nixbot-secret-conditions.patch has nixbot judge it for
        # every effect, also for one that declares no secretsMap.
        script = ''
          ssh-keygen -q -t ed25519 -N "" -C "projection-deploy-key-vanixiets" -f "$out/ssh.id_ed25519"
          jq -n --rawfile key "$out/ssh.id_ed25519" '{
            "projection-deploy-key-vanixiets": {
              condition: "isDefaultBranch",
              data: { privateKey: $key }
            }
          }' > "$out/secrets"
          rm "$out/ssh.id_ed25519"
        '';
      };

      # Forge-prefixed, unlike the allowlist entry in modules/nixos/nixbot.nix.
      services.nixbot.effects.perRepoSecretFiles."github:sciexp/orbifold" =
        config.vanixiets.secrets.projection-deploy-key-vanixiets.files.secrets.path;
    };

  flake.secretRotation.secrets."vars:projection-deploy-key-vanixiets" = {
    origin = "generated";
    place = "github-cameron";
    procedure = "regenerate-and-mirror";
    class = "forge-token";
  };
}
