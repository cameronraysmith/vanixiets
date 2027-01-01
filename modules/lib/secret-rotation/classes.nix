let
  nistKeyManagement = "NIST SP 800-57 Part 1 Rev. 5, Recommendation for Key Management: Part 1 - General (May 2020), §5.3, Table 1: https://doi.org/10.6028/NIST.SP.800-57pt1r5";
  nistDigitalIdentity = "NIST SP 800-63B-4, Digital Identity Guidelines: Authentication and Authenticator Management (July 2025), §3.1.1.2: https://doi.org/10.6028/NIST.SP.800-63B-4";
  nistIr7966 = "NIST IR 7966, Security of Interactive and Automated Access Management Using Secure Shell (SSH) (October 2015), Appendix A SC-12: https://doi.org/10.6028/NIST.IR.7966";
  owaspSecrets = "OWASP Secrets Management Cheat Sheet, §2.7 Secret Lifecycle: https://cheatsheetseries.owasp.org/cheatsheets/Secrets_Management_Cheat_Sheet.html#27-secret-lifecycle";
  pciDss = "PCI DSS v4.0.1 (June 2024), 8.6.3: https://www.pcisecuritystandards.org";
  cloudflareRestrictTokens = "Cloudflare, Restrict tokens: https://developers.cloudflare.com/fundamentals/api/how-to/restrict-tokens/";
  hetznerApiToken = "Hetzner, Generating an API token: https://docs.hetzner.com/cloud/api/getting-started/generating-api-token";
  googleKeyRotation = "Google Cloud, Service account key rotation, How often to rotate keys: https://docs.cloud.google.com/iam/docs/key-rotation";
  awsIamControls = "AWS Security Hub, IAM controls, IAM.3: https://docs.aws.amazon.com/securityhub/latest/userguide/iam-controls.html";
  nixCacheKey = "Nix, nix-store --generate-binary-cache-key: https://nix.dev/manual/nix/latest/command-ref/nix-store/generate-binary-cache-key.html";
  cabSc081 = "CA/Browser Forum Ballot SC081v3, Introduce Schedule of Reducing Validity and Data Reuse Periods: https://cabforum.org/2025/04/11/ballot-sc081v3-introduce-schedule-of-reducing-validity-and-data-reuse-periods/";
  cabBaselineRequirements = "CA/Browser Forum TLS Baseline Requirements v2.3.1, §6.3.2: https://cabforum.org/working-groups/server/baseline-requirements/documents/CA-Browser-Forum-TLS-BR-2.3.1.pdf";
  githubValidatingWebhooks = "GitHub, Validating webhook deliveries: https://docs.github.com/en/webhooks/using-webhooks/validating-webhook-deliveries";
  githubWebhookPractices = "GitHub, Best practices for using webhooks: https://docs.github.com/en/webhooks/using-webhooks/best-practices-for-using-webhooks";
  githubAppKeys = "GitHub, Managing private keys for GitHub Apps: https://docs.github.com/en/apps/creating-github-apps/authenticating-with-a-github-app/managing-private-keys-for-github-apps";
  githubTokenPolicy = "GitHub, Setting a personal access token policy for your organization: https://docs.github.com/en/organizations/managing-programmatic-access-to-your-organization/setting-a-personal-access-token-policy-for-your-organization";
  githubManagingTokens = "GitHub, Managing your personal access tokens: https://docs.github.com/en/authentication/keeping-your-account-and-data-secure/managing-your-personal-access-tokens";
  rfc9700 = "IETF RFC 9700, Best Current Practice for OAuth 2.0 Security, §2.5, §2.6: https://www.rfc-editor.org/rfc/rfc9700";

  everyClass = [
    "exposure"
    "reader-removed"
    "offboarding"
  ];
in
{
  flake.secretRotation.classes = {
    cloud-admin = {
      description = "Cloudflare account and R2 tokens, Hetzner, GCP service-account key, AWS access key";
      intervalDays = 90;
      triggers = everyClass ++ [ "issuer-expiry" ];
      sources = [
        googleKeyRotation
        awsIamControls
        cloudflareRestrictTokens
        hetznerApiToken
      ];
      risk = "outside";
    };
    forge-token = {
      description = "GitHub personal access tokens, git credentials, Google OAuth refresh token";
      intervalDays = 90;
      triggers = everyClass ++ [ "issuer-expiry" ];
      sources = [
        githubTokenPolicy
        githubManagingTokens
        nistKeyManagement
      ];
      risk = "outside";
    };
    app-key = {
      description = "GitHub App private keys, OAuth client secrets";
      intervalDays = 365;
      triggers = everyClass;
      sources = [
        githubAppKeys
        nistKeyManagement
        rfc9700
      ];
      risk = "outside";
    };
    third-party-key = {
      description = "Third-party API keys: Langfuse, Linear, OpenRouter, Z.AI, Cachix, healthchecks.io and the like";
      intervalDays = 365;
      triggers = everyClass;
      sources = [
        owaspSecrets
        nistKeyManagement
      ];
      risk = "outside";
    };
    device-bound-grant = {
      description = "OAuth grants the issuer ends a fixed time after sign-in, replaced by signing in again: Google AI Ultra in omp";
      intervalDays = 7;
      expiryLeadDays = 1;
      triggers = everyClass ++ [ "issuer-expiry" ];
      sources = [
        "oh-my-pi, packages/ai/src/registry/oauth/google-ai-ultra.ts (the grant ends 7 days after sign-in, when Google refuses the refresh with invalid_grant): https://github.com/can1357/oh-my-pi/blob/v19.4.11/packages/ai/src/registry/oauth/google-ai-ultra.ts"
        rfc9700
      ];
      risk = "outside";
    };
    service-shared = {
      description = "Fleet-generated bearer tokens, OIDC client secrets, cookie keys, generated admin and break-glass passwords";
      intervalDays = 365;
      triggers = everyClass;
      sources = [
        nistKeyManagement
        pciDss
      ];
      risk = "inside";
    };
    agent-key = {
      description = "API keys of our own web apps, each of which ends at most 90 days after a person enters it there; due two weeks before that";
      intervalDays = 76;
      triggers = everyClass ++ [ "issuer-expiry" ];
      sources = [ nistKeyManagement ];
      risk = "inside";
    };
    webhook = {
      description = "Webhook HMAC secrets";
      intervalDays = 365;
      triggers = everyClass;
      sources = [
        githubValidatingWebhooks
        githubWebhookPractices
        nistKeyManagement
      ];
      risk = "outside";
    };
    signing-key = {
      description = "Commit signing, cache signing, deploy-request and session keys";
      intervalDays = 730;
      triggers = everyClass;
      sources = [
        nistKeyManagement
        nixCacheKey
      ];
      risk = "trust";
    };
    host-identity = {
      description = "SSH host, tor, tinc, iroh, radicle and Tern host keys";
      intervalDays = 730;
      triggers = everyClass ++ [ "host-reinstall" ];
      sources = [
        nistKeyManagement
        nistIr7966
      ];
      risk = "trust";
    };
    recipient-key = {
      description = "age reader keys: the operator, people, machines, CI";
      intervalDays = 730;
      triggers = everyClass;
      sources = [ nistKeyManagement ];
      risk = "trust";
    };
    ca-key = {
      description = "CA private keys, due at the interval or 180 days before the CA certificate expires, whichever comes first";
      intervalDays = 1095;
      expiryLeadDays = 180;
      triggers = everyClass ++ [ "issuer-expiry" ];
      sources = [ nistKeyManagement ];
      risk = "trust";
    };
    leaf-cert = {
      description = "Leaf certificate keys, due 30 days before the certificate expires";
      intervalDays = null;
      expiryLeadDays = 30;
      triggers = everyClass ++ [
        "issuer-expiry"
        "ca-expiry"
      ];
      sources = [
        cabSc081
        cabBaselineRequirements
      ];
      risk = "inside";
    };
    password = {
      description = "Memorized login passwords, Wi-Fi";
      intervalDays = null;
      triggers = everyClass;
      sources = [
        nistDigitalIdentity
        owaspSecrets
      ];
      risk = "data";
    };
    data-key = {
      description = "restic, ZFS, OpenTofu state passphrase, Atuin, keychain";
      intervalDays = null;
      triggers = everyClass;
      sources = [ nistKeyManagement ];
      risk = "data";
    };
    identifier = {
      description = "Not a secret: identifiers and public values inside encrypted files";
      intervalDays = null;
      triggers = [ ];
      risk = "none";
      neverReplaced = true;
    };
    fixture = {
      description = "Not a secret: a canary or test value that protects nothing and exists so tooling has something to encrypt and decrypt";
      intervalDays = null;
      triggers = [ ];
      risk = "none";
      neverReplaced = true;
    };
  };
}
