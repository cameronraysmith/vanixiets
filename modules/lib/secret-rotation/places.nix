{ config, ... }:
{
  flake.secretRotation.places = {
    clan = {
      description = "clan: regenerate the generator, then deploy the hosts that hold it";
    };
    gitea = {
      description = "Gitea on magnetite: change the account's password in Gitea, e.g. with `gitea admin user change-password` run as the gitea user";
    };
    cloudflare = {
      description = "Cloudflare dashboard: My Profile > API Tokens; R2 > Manage API tokens";
      url = "https://dash.cloudflare.com/profile/api-tokens";
      account = "cameronraysmith";
    };
    github-cameron = {
      description = "GitHub: Settings > Developer settings (personal access tokens, GitHub Apps, OAuth Apps); repository Settings > Secrets and variables > Actions";
      url = "https://github.com/settings/tokens";
      account = "cameronraysmith";
    };
    github-janettesmith = {
      description = "GitHub: Settings > Developer settings > Personal access tokens";
      url = "https://github.com/settings/tokens";
      account = "janettesmith";
    };
    github-raquel = {
      description = "GitHub: Settings > Developer settings > Personal access tokens";
      url = "https://github.com/settings/tokens";
      account = "raquel";
    };
    github-christophersmith = {
      description = "GitHub: Settings > Developer settings > Personal access tokens";
      url = "https://github.com/settings/tokens";
      account = "christophersmith";
    };
    linear = {
      description = "Linear: Settings > Security & access > Personal API keys, in each workspace";
    };
    linear-janettesmith = {
      description = "Linear: Settings > Security & access > Personal API keys";
      account = "janettesmith";
    };
    langfuse = {
      description = "Langfuse Cloud EU: Project > Settings > API Keys";
      url = "https://cloud.langfuse.com";
    };
    hetzner = {
      description = "Hetzner Cloud Console: Project > Security > API tokens";
      url = "https://console.hetzner.cloud";
    };
    gcp = {
      description = "Google Cloud console: IAM & Admin > Service accounts > Keys";
      url = "https://console.cloud.google.com/iam-admin/serviceaccounts";
    };
    google-oauth = {
      description = "Google Cloud console: APIs & Services > Credentials, the rclone OAuth client";
      url = "https://console.cloud.google.com/apis/credentials";
    };
    google-account = {
      description = "Google Account: Security > Your connections to third-party apps & services, where a grant is revoked";
      url = "https://myaccount.google.com/connections";
    };
    aws = {
      description = "AWS console: IAM > Users > Security credentials";
      url = "https://console.aws.amazon.com/iam/";
    };
    healthchecks = {
      description = "healthchecks.io: Project > Check > ping URL";
    };
    cachix = {
      description = "Cachix: cache > Settings > Auth tokens";
      url = "https://app.cachix.org";
    };
    modal = {
      description = "Modal: Settings > Service users, where a token is created and ended";
      url = "https://modal.com/settings/tokens/service-users";
    };
    openrouter = {
      description = "OpenRouter: API keys";
      url = "https://openrouter.ai/keys";
    };
    stencil = {
      description = "Stencil account";
      url = "https://cloud.stencil.so/";
    };
    zai = {
      description = "Z.AI console: API Keys";
    };
    anthropic = {
      description = "Anthropic account: a new token from `claude setup-token`";
    };
    cerebras = {
      description = "Cerebras Cloud: API keys";
      url = "https://cloud.cerebras.ai";
    };
    firecrawl = {
      description = "Firecrawl dashboard: API keys";
      url = "https://www.firecrawl.dev/app";
    };
    huggingface = {
      description = "Hugging Face: Settings > Access Tokens";
      url = "https://huggingface.co/settings/tokens";
    };
    context7 = {
      description = "Context7 dashboard: API keys";
      url = "https://context7.com/dashboard";
    };
    honcho = {
      description = "Honcho (Plastic Labs) dashboard: API keys";
      url = "https://app.honcho.dev";
    };
    hindsight = {
      description = "Hindsight server: API token";
    };
    tern-app = {
      description = "The Tern app on a phone, which makes its own key: pair it again, then attachKeys.phones and a deploy of every session host, then end the running sessions there";
    };
    moshi = {
      description = "Moshi app: pairing";
    };
    mcp-agent-mail = {
      description = "mcp-agent-mail server: bearer token";
    };
    nostr = {
      description = "Nostr identity (buzz): a new key is a new identity";
    };
    atuin = {
      description = "Atuin sync: a new encryption key, then the history uploaded again";
    };
    wifi = {
      description = "Wi-Fi access point administration";
    };
    keystore = {
      description = "Bitwarden (the sops-*-ssh items), then .sops.yaml or sops/users, then sops updatekeys";
    };
    offline = {
      description = "The offline recovery key, kept off every connected machine";
    };
    yubikey = {
      description = "A root YubiKey's PIV slot: generate a new identity with age-plugin-yubikey, commit its stub, then .sops.yaml and sops/users/root, then sops updatekeys";
    };
    workstation = {
      description = "A person's key file on a workstation: generate a new one with age-keygen, then readerKeys, .sops.yaml or sops/users, then sops updatekeys";
    };
    totum = {
      description = "clan and the page Keys of totum: the order of the steps is in the secrets guide, \"A machine's totum key\", and a person enters a new key's fingerprint on that page before the key is merged";
      url = "${config.flake.lib.totumAddress}/keys";
    };
    terraform = {
      description = "OpenTofu state (tofu apply -replace), then nixos-anywhere";
    };
    host-local = {
      description = "Generated on the host: delete it and deploy again";
    };
    claude-cloud = {
      description = "Claude Code cloud environments: the environment's variables";
      url = "https://claude.ai/code";
    };
    k3d = {
      description = "The local k3d cluster: the step CLI and ArgoCD";
    };
    namespace = {
      description = "Namespace: the workspace's API tokens";
      url = "https://cloud.namespace.so";
    };
  };
}
