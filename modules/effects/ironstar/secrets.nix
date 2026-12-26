# Per-repo effects-secrets generator for github:sciexp/ironstar.
{
  config,
  inputs,
  ...
}:
{
  flake.modules.nixos.effects-ironstar-secrets =
    {
      pkgs,
      ...
    }:
    {
      vanixiets.secrets.ironstar-effects-secrets = {
        # Kept in the repository and delivered to no host: nixbot runs no
        # effect for this repository.
        files.secrets = {
          secret = true;
          deploy = false;
        };

        prompts.cloudflare-api-token = {
          description = ''
            Cloudflare API token (scope: Workers/Pages:Edit + relevant zone/R2 scopes).
            Single token shared across preview and production effects.
          '';
          type = "hidden";
          persist = true;
          display = {
            group = "ironstar effects";
            label = "CLOUDFLARE_API_TOKEN";
            helperText = ''
              Pasted once at first generate; Enter to keep existing on subsequent
              `clan vars generate --regenerate` invocations.
            '';
          };
        };

        prompts.cloudflare-account-id = {
          description = ''
            Cloudflare account ID paired with CLOUDFLARE_API_TOKEN above.
            Required by wrangler for Pages/Workers deploys. Not secret in
            the cryptographic sense, but captured via the same generator
            to keep the env-var contract homogeneous and avoid a
            parallel non-secret distribution channel.
          '';
          type = "line";
          persist = true;
          display = {
            group = "ironstar effects";
            label = "CLOUDFLARE_ACCOUNT_ID";
            helperText = ''
              Single-line account id (32 hex chars). Enter to keep existing
              on subsequent `clan vars generate --regenerate` invocations.
            '';
          };
        };

        prompts.github-token = {
          description = ''
            GitHub fine-grained Personal Access Token for effect scripts that
            interact with the forge API (release creation, label edits, etc.).
            Scope to the minimum repositories required by the effect bundle.
          '';
          type = "hidden";
          persist = true;
          display = {
            group = "ironstar effects";
            label = "GITHUB_TOKEN";
            helperText = ''
              Fine-grained PAT, not a classic PAT. Expires per your GitHub
              account default (rotate before expiry).
            '';
          };
        };

        # Kept in the repository for rotation, as the composed file is.
        files.cloudflare-api-token.deploy = false;
        files.cloudflare-account-id.deploy = false;
        files.github-token.deploy = false;

        runtimeInputs = [ pkgs.jq ];

        script = ''
          jq -n \
            --arg cloudflare_api_token  "$(cat "$prompts/cloudflare-api-token")" \
            --arg cloudflare_account_id "$(cat "$prompts/cloudflare-account-id")" \
            --arg github_token           "$(cat "$prompts/github-token")" \
            '{
              CLOUDFLARE_API_TOKEN:  { data: { value: $cloudflare_api_token } },
              CLOUDFLARE_ACCOUNT_ID: { data: { value: $cloudflare_account_id } },
              GITHUB_TOKEN:          { data: { value: $github_token } }
            }' > "$out/secrets"
        '';
      };
    };

  flake.secretRotation.secrets = {
    "vars:ironstar-effects-secrets/cloudflare-api-token" = {
      origin = "issued";
      place = "cloudflare";
      procedure = "reissue-prompt";
      class = "cloud-admin";
      ends = "unknown";
      overlap = true;
      mirrors = [ "vars:ironstar-effects-secrets/secrets" ];
    };
    "vars:ironstar-effects-secrets/cloudflare-account-id" = {
      origin = "issued";
      place = "cloudflare";
      class = "identifier";
    };
    "vars:ironstar-effects-secrets/github-token" = {
      origin = "issued";
      place = "unrecorded";
      procedure = "reissue-prompt";
      class = "forge-token";
      ends = "unknown";
      mirrors = [ "vars:ironstar-effects-secrets/secrets" ];
    };
    "vars:ironstar-effects-secrets/secrets" = {
      origin = "generated";
      place = "clan";
      procedure = "regenerate";
      class = "cloud-admin";
      mirrors = [
        "vars:ironstar-effects-secrets/cloudflare-api-token"
        "vars:ironstar-effects-secrets/github-token"
      ];
    };
  };
}
