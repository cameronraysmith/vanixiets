# Per-repo effects-secrets generator for github:cameronraysmith/vanixiets.
#
# flake.lib.vanixietsEffectSecrets is the one declaration of the secrets the
# vanixiets effects may read. The clan prompts, the composed secrets file and
# the effects registry's `secrets` enum are all derived from it, so a secret
# cannot be prompted for without being deliverable, or referenced by an effect
# without being prompted for. Prompt names are the persisted var file names,
# so renaming one orphans its stored value.
{ config, lib, ... }:
let
  effectSecrets = config.flake.lib.vanixietsEffectSecrets;
in
{
  flake.lib.vanixietsEffectSecrets = {
    CLOUDFLARE_API_TOKEN = {
      prompt = "cloudflare-api-token";
      type = "hidden";
      description = ''
        Cloudflare account API token for the docs preview and production deploy.
        It needs the role Admin for the Worker infra-docs, and "Workers Routes:
        Write" on the zone cameronraysmith.net, which serves the docs custom
        domain infra.cameronraysmith.net. It needs no permission on R2 or KV.
      '';
      helperText = ''
        Pasted once at first generate; Enter to keep existing on subsequent
        `clan vars generate --regenerate` invocations.
      '';
    };

    CLOUDFLARE_ACCOUNT_ID = {
      prompt = "cloudflare-account-id";
      type = "line";
      description = ''
        Cloudflare account ID paired with CLOUDFLARE_API_TOKEN above.
        Required by wrangler for Pages/Workers deploys. Not secret in
        the cryptographic sense, but captured via the same generator
        to keep the 3-env-var contract homogeneous and avoid a
        parallel non-secret distribution channel.
      '';
      helperText = ''
        Single-line account id (32 hex chars). Enter to keep existing
        on subsequent `clan vars generate --regenerate` invocations.
      '';
    };

    GITHUB_TOKEN = {
      prompt = "github-token";
      type = "hidden";
      description = ''
        GitHub fine-grained Personal Access Token for effect scripts that
        interact with the forge API (release creation, label edits, etc.).
        Scope to the minimum repositories required by the effect bundle.
      '';
      helperText = ''
        Fine-grained PAT, not a classic PAT. Expires per your GitHub
        account default (rotate before expiry).
      '';
    };
    R2_EVIDENCE_ACCESS_KEY_ID = {
      prompt = "r2-evidence-access-key-id";
      type = "line";
      description = ''
        Access Key ID of the R2 account token limited to Object Read & Write on
        the sciexp bucket, used to publish browser evidence.
      '';
      helperText = ''
        The "Access Key ID" shown when the R2 token is created. Enter to keep
        existing on subsequent `clan vars generate --regenerate` invocations.
      '';
    };
    R2_EVIDENCE_SECRET_ACCESS_KEY = {
      prompt = "r2-evidence-secret-access-key";
      type = "hidden";
      description = ''
        Secret Access Key of the same R2 token. The effect signs per-run
        temporary credentials with it, limited to the evidence prefix.
      '';
      helperText = ''
        The "Secret Access Key" shown once when the R2 token is created. Enter
        to keep existing on subsequent `clan vars generate --regenerate`
        invocations.
      '';
    };
    FLAKE_UPDATER_APP_ID = {
      prompt = "flake-updater-app-id";
      type = "line";
      description = ''
        App id of the GitHub App vanixiets-flake-updater, with which the
        scheduled flake-update effect and the pull-request-notes effect sign
        the JWT that mints their per-run installation token.
      '';
      helperText = ''
        The numeric App id, FLAKE_UPDATER_APP_ID in secrets/shared.yaml. Enter
        to keep existing on subsequent `clan vars generate --regenerate`
        invocations.
      '';
    };
    FLAKE_UPDATER_PRIVATE_KEY = {
      prompt = "flake-updater-private-key";
      type = "multiline-hidden";
      description = ''
        PEM private key of the GitHub App vanixiets-flake-updater. The
        scheduled flake-update effect and the pull-request-notes effect sign
        a nine-minute JWT with it and mint a one-hour installation token
        restricted to this repository, with contents and pull_requests write
        for flake-update, contents write and pull_requests read for
        pull-request-notes.
      '';
      helperText = ''
        The PEM, FLAKE_UPDATER_PRIVATE_KEY in secrets/shared.yaml, from its
        BEGIN line to its END line. Enter to keep existing on subsequent
        `clan vars generate --regenerate` invocations.
      '';
    };
  };

  flake.modules.nixos.effects-vanixiets-secrets =
    {
      config,
      pkgs,
      ...
    }:
    let
      jqVar = secret: lib.replaceStrings [ "-" ] [ "_" ] secret.prompt;
    in
    {
      vanixiets.secrets.vanixiets-effects-secrets = {
        files = {
          secrets = {
            secret = true;

            # nixbot's unit runs as "nixbot" and never opens the file itself:
            # systemd loads it as a credential, which PID 1 reads as root before
            # re-exposing a copy to the service user, so the default root owner
            # suffices.

            # clan-vars plumbs restartUnits through to sops-nix's restartUnits,
            # which keys the unit's restartTriggers on the encrypted blob hash
            # so the next deploy refreshes the credential snapshot the service
            # took at unit start.
            restartUnits = [ "nixbot.service" ];
          };
        }
        # component secrets kept in repo for rotation management, but only the
        # composed secrets file deploys to the nixbot host.
        // lib.mapAttrs' (_: secret: lib.nameValuePair secret.prompt { deploy = false; }) effectSecrets;

        prompts = lib.mapAttrs' (
          name: secret:
          lib.nameValuePair secret.prompt {
            inherit (secret) description type;
            persist = true;
            display = {
              group = "vanixiets effects";
              label = name;
              inherit (secret) helperText;
            };
          }
        ) effectSecrets;

        runtimeInputs = [ pkgs.jq ];

        # The composed file is hercules-ci's secrets.json shape, one
        # `{ NAME: { data: { value } } }` entry per declared secret.
        script = ''
          jq -n \
            ${
              lib.concatStrings (
                lib.mapAttrsToList (
                  _: secret: ''--arg ${jqVar secret} "$(cat "$prompts/${secret.prompt}")" \'' + "\n  "
                ) effectSecrets
              )
            }${
              lib.escapeShellArg (
                "{ "
                + lib.concatStringsSep ", " (
                  lib.mapAttrsToList (name: secret: "${name}: { data: { value: \$${jqVar secret} } }") effectSecrets
                )
                + " }"
              )
            } > "$out/secrets"
        '';
      };

      # The key is forge-prefixed, unlike the allowlist entry in
      # modules/nixos/nixbot.nix. nixbot substitutes ":" and "/" to derive the
      # systemd credential name it looks the file up under. A mismatch here
      # therefore delivers no secrets at all, and every effect stops at its own
      # missing-secret guard, just as if the file were not wired.
      services.nixbot.effects.perRepoSecretFiles."github:cameronraysmith/vanixiets" =
        config.vanixiets.secrets.vanixiets-effects-secrets.files.secrets.path;
    };

  flake.secretRotation.secrets = {
    "vars:vanixiets-effects-secrets/cloudflare-api-token" = {
      origin = "issued";
      place = "cloudflare";
      procedure = "reissue-prompt";
      class = "cloud-admin";
      ends = "unknown";
      overlap = true;
      mirrors = [ "vars:vanixiets-effects-secrets/secrets" ];
    };
    "vars:vanixiets-effects-secrets/cloudflare-account-id" = {
      origin = "issued";
      place = "cloudflare";
      class = "identifier";
    };
    "vars:vanixiets-effects-secrets/github-token" = {
      origin = "issued";
      place = "unrecorded";
      procedure = "reissue-prompt";
      class = "forge-token";
      ends = "unknown";
      mirrors = [ "vars:vanixiets-effects-secrets/secrets" ];
    };
    "vars:vanixiets-effects-secrets/r2-evidence-access-key-id" = {
      origin = "issued";
      place = "cloudflare";
      class = "identifier";
    };
    "vars:vanixiets-effects-secrets/r2-evidence-secret-access-key" = {
      origin = "issued";
      place = "cloudflare";
      procedure = "reissue-prompt";
      class = "cloud-admin";
      ends = "unknown";
      overlap = true;
      mirrors = [ "vars:vanixiets-effects-secrets/secrets" ];
    };
    "vars:vanixiets-effects-secrets/flake-updater-app-id" = {
      origin = "issued";
      place = "github-cameron";
      class = "identifier";
    };
    "vars:vanixiets-effects-secrets/flake-updater-private-key" = {
      origin = "issued";
      place = "github-cameron";
      procedure = "reissue-prompt";
      class = "app-key";
      overlap = true;
      mirrors = [
        "vars:vanixiets-effects-secrets/secrets"
        "legacy:secrets/shared.yaml#FLAKE_UPDATER_PRIVATE_KEY"
      ];
    };
    "vars:vanixiets-effects-secrets/secrets" = {
      origin = "generated";
      place = "clan";
      procedure = "regenerate";
      class = "cloud-admin";
      mirrors = [
        "vars:vanixiets-effects-secrets/cloudflare-api-token"
        "vars:vanixiets-effects-secrets/github-token"
        "vars:vanixiets-effects-secrets/r2-evidence-secret-access-key"
        "vars:vanixiets-effects-secrets/flake-updater-private-key"
      ];
    };
  };
}
