{ lib, ... }:
let
  # The recipient age-plugin-yubikey recorded in the committed stub of the
  # YubiKey with this serial (modules/home/security/root-key/).
  stubRecipient =
    serial:
    let
      found = lib.concatMap (
        line:
        let
          m = builtins.match "#[[:space:]]+Recipient: (age1tagpq1[0-9a-z]+)" line;
        in
        lib.optional (m != null) (lib.head m)
      ) (lib.splitString "\n" (builtins.readFile ../../home/security/root-key/${serial}.txt));
    in
    if lib.length found == 1 then
      lib.head found
    else
      throw "root-key/${serial}.txt: expected one Recipient line";
  rootKey = serial: place: {
    recipient = stubRecipient serial;
    type = "mlkem768-p256-tag";
    custody = [ "hardware" ];
    holder = "cameron";
    clanUsers = [ "root" ];
    roles = [ "root" ];
    description = "PIV slot 1 of YubiKey ${serial}, kept at ${place}, with PIN policy once and touch policy always; the key releases its post-quantum seed only with its PIN. The clan user root holds both root keys.";
  };
in
{
  # The retired `&dev` anchor of .sops.yaml, from sops-dev-ssh in Bitwarden.
  flake.secretRotation.destroyedReaders = [
    "age1js028xag70wpwpp47elpq50mjjv7zn7sxuwuhk8yltkjzqzdvq5qq8w8cy"
  ];

  # One entry per recipient: an anchor and the clan users sharing its
  # recipient (cameron and crs58 for admin-user) are one key. The NixOS host
  # anchors are the machine keys of modules/lib/secret-rotation/machines.nix.
  flake.secretRotation.readerKeys = {
    ci = {
      recipient = "age1ldx73kk4kvl3mycjdhngxrrv69wn7cvhreqwzl0gphuftnj5pulqaprgel";
      type = "x25519-from-ssh";
      custody = [ "password-manager" ];
      holder = "GitHub Actions";
      roles = [ "ci" ];
      description = "Derived from the Bitwarden SSH key sops-ci-ssh; the identity is also the GitHub Actions secret SOPS_AGE_KEY, a custody the list does not name.";
    };
    admin = {
      recipient = "age1vy7wsnf8eg5229evq3ywup285jzk9cntsx5hhddjtwsjh0kf4c6s9fmalv";
      type = "x25519";
      custody = [ "offline" ];
      holder = "cameron";
      roles = [ "recovery" ];
      description = "Kept offline and not in Bitwarden.";
    };
    admin-user = {
      recipient = "age1vn8fpkmkzkjttcuc3prq3jrp7t5fsrdqey74ydu5p88keqmcupvs8jtmv8";
      type = "x25519-from-ssh";
      custody = [
        "file"
        "password-manager"
      ];
      holder = "cameron";
      clanUsers = [
        "cameron"
        "crs58"
      ];
      roles = [
        "root"
        "home"
      ];
      description = "Derived from the Bitwarden SSH key sops-admin-user-ssh; the identity is ~/.config/sops/age/keys.txt on the Macs and secrets/bridge/crs58-age-key.enc, installed on the NixOS hosts that bridge it. The clan users cameron and crs58 name the same recipient.";
    };
    root-stibnite-32720546 = rootKey "32720546" "stibnite";
    root-pyrite-32720759 = rootKey "32720759" "pyrite";
    raquel-user = {
      recipient = "age12w0rmmskrds6m334w7qrcmpms5lpe3llah6wf8ry5jtatvuxku2sarl8ut";
      type = "x25519-from-ssh";
      custody = [ "unrecorded" ];
      holder = "raquel";
      clanUsers = [ "raquel" ];
      roles = [ "home" ];
      description = "Derived by ssh-to-age from the SSH key the .sops.yaml anchor names sops-raquel-user-ssh. The clan user raquel names the same recipient.";
    };
    janettesmith-user = {
      recipient = "age1mqfqckczkulpne7265j5cxn0pspdlxd3d0kav368u2c2fwknnc4qe27dec";
      type = "x25519-from-ssh";
      custody = [ "unrecorded" ];
      holder = "janettesmith";
      clanUsers = [ "janettesmith" ];
      roles = [ "home" ];
      description = "Derived by ssh-to-age from an SSH key. The clan user janettesmith names the same recipient.";
    };
    christophersmith-user = {
      recipient = "age1xz7gmqx7m0pn8u2nq8x05efq6dj52ym6c9gat5xj4am6x9sauq6sfzd2fn";
      type = "x25519-from-ssh";
      custody = [ "unrecorded" ];
      holder = "christophersmith";
      clanUsers = [ "christophersmith" ];
      roles = [ "home" ];
      description = "Derived by ssh-to-age from an SSH key. The clan user christophersmith names the same recipient.";
    };
    tara-user = {
      recipient = "age1krkf4ht5r2uufp0qkj6eu7pj9j04n7lz0tjlazmqzc3lhnjqt99sam42yp";
      type = "x25519-from-ssh";
      custody = [
        "file"
        "password-manager"
      ];
      holder = "tara";
      roles = [ "home" ];
      description = "Derived from the Bitwarden SSH key sops-tara-user-ssh; the identity is secrets/bridge/tara-age-key.enc, installed on the NixOS hosts that bridge it.";
    };
    claude-sandbox-user = {
      recipient = "age1sfddwr9waenu8du9mpxj7l4cfz7w3pkng4tc6xk4k4z09wj9tu8smr9xcf";
      type = "x25519-from-ssh";
      custody = [ "password-manager" ];
      holder = "claude-sandbox";
      roles = [ "home" ];
      description = "Derived from the Bitwarden SSH key sops-claude-sandbox; the identity is also the SOPS_AGE_KEY variable of the Claude Code cloud environment, a custody the list does not name.";
    };
    runner-user = {
      recipient = "age1e4stxh6x4xzvyjhc5rg3vj2e4u5696mu0szccaxeg5hnuw65duvstap9n8";
      type = "x25519-from-ssh";
      custody = [ "unrecorded" ];
      holder = "runner";
      roles = [ "home" ];
      description = "Derived by ssh-to-age from the SSH key the .sops.yaml anchor names sops-runner-user-ssh.";
    };
    blackphos = {
      recipient = "age1ez8lkukzdjn8vqj8ly4k5y9eql5gz00mwyz3h2qhkh5m5tdzmc3swxkmdq";
      type = "x25519-from-ssh";
      custody = [
        "file"
        "password-manager"
      ];
      holder = "blackphos";
      roles = [ "machine" ];
      description = "Derived from blackphos's SSH host key, also the Bitwarden item sops-blackphos-ssh. The anchor reads no encrypted file today.";
    };
  };

  flake.secretRotation.secrets =
    let
      shared = "legacy:secrets/shared.yaml";
      argocd = "legacy:secrets/clusters/local/argocd-repo-credentials.enc.yaml#spec/secretTemplates/0";
      stepCaKeys = "legacy:secrets/clusters/local/step-ca-keys.enc.yaml";
      stepCaSecret = "legacy:secrets/clusters/local/step-ca-sopssecret.enc.yaml#spec/secretTemplates";
      issued = place: class: {
        origin = "issued";
        inherit place class;
        procedure = "reissue-legacy";
      };
      identifier = place: {
        origin = "issued";
        inherit place;
        class = "identifier";
      };
      fixture = {
        origin = "generated";
        class = "fixture";
      };
      caKey = key: {
        origin = "generated";
        place = "k3d";
        procedure = "ca-overlap";
        class = "ca-key";
        mirrors = [ "${stepCaSecret}/1/stringData/${key}" ];
      };
      caKeyCopy = key: {
        origin = "generated";
        place = "k3d";
        procedure = "ca-overlap";
        class = "ca-key";
        mirrors = [ "${stepCaKeys}#${key}" ];
      };
      reader = place: name: {
        select = "The private half of the reader key ${name}";
        origin = "imported";
        inherit place;
        procedure = "rekey-reader";
        class = "recipient-key";
        unlocks = [ name ];
      };
      darwinHostKey = host: {
        select = "The SSH host key of ${host}, generated by macOS and pinned in the fleet's known hosts";
        origin = "generated";
        place = "host-local";
        procedure = "unrecorded";
        class = "host-identity";
      };
    in
    {
      "${shared}#CACHIX_AUTH_TOKEN" = issued "cachix" "third-party-key" // {
        mirrors = [ "outside:actions-CACHIX_AUTH_TOKEN" ];
      };
      "${shared}#CACHIX_CACHE_NAME" = identifier "cachix";
      "${shared}#GITHUB_TOKEN" = issued "github-cameron" "forge-token";
      "${shared}#BITWARDEN_EMAIL" = identifier "keystore";
      "${shared}#CLOUDFLARE_API_TOKEN" = issued "cloudflare" "cloud-admin" // {
        overlap = true;
      };
      "${shared}#CLOUDFLARE_ACCOUNT_ID" = identifier "cloudflare";
      "${shared}#FAST_FORWARD_PAT" = issued "github-cameron" "forge-token" // {
        mirrors = [ "outside:actions-FAST_FORWARD_PAT" ];
      };
      "${shared}#FLAKE_UPDATER_APP_ID" = identifier "github-cameron";
      "${shared}#FLAKE_UPDATER_PRIVATE_KEY" = issued "github-cameron" "app-key" // {
        overlap = true;
        mirrors = [ "vars:vanixiets-effects-secrets/flake-updater-private-key" ];
      };

      "legacy:secrets/bridge/crs58-age-key.enc#data" = {
        origin = "imported";
        place = "keystore";
        procedure = "rekey-reader";
        class = "recipient-key";
        unlocks = [ "admin-user" ];
        mirrors = [ "outside:reader-admin-user" ];
      };
      "legacy:secrets/bridge/tara-age-key.enc#data" = {
        origin = "imported";
        place = "keystore";
        procedure = "rekey-reader";
        class = "recipient-key";
        unlocks = [ "tara-user" ];
        mirrors = [ "outside:reader-tara-user" ];
      };

      "${argocd}/name" = identifier "k3d";
      # The one label's key contains `/`, so the mapping is entered whole.
      "${argocd}/labels" = identifier "k3d";
      "${argocd}/type" = identifier "k3d";
      "${argocd}/stringData/type" = identifier "k3d";
      "${argocd}/stringData/url" = identifier "k3d";
      "${argocd}/stringData/username" = identifier "k3d";
      "${argocd}/stringData/password" = issued "github-cameron" "forge-token";

      "${stepCaKeys}#root_ca_key" = caKey "root_ca_key";
      "${stepCaKeys}#intermediate_ca_key" = caKey "intermediate_ca_key";
      "${stepCaSecret}/0/name" = identifier "k3d";
      "${stepCaSecret}/0/type" = identifier "k3d";
      "${stepCaSecret}/1/name" = identifier "k3d";
      "${stepCaSecret}/1/type" = identifier "k3d";
      "${stepCaSecret}/1/stringData/root_ca_key" = caKeyCopy "root_ca_key";
      "${stepCaSecret}/1/stringData/intermediate_ca_key" = caKeyCopy "intermediate_ca_key";

      "legacy:secrets/test.yaml#test_key" = fixture;
      "legacy:secrets/test.yaml#another_key" = fixture;

      "outside:actions-CACHIX_AUTH_TOKEN" = {
        select = "GitHub Actions secret CACHIX_AUTH_TOKEN of this repository";
        origin = "issued";
        place = "github-cameron";
        procedure = "reissue-actions";
        class = "third-party-key";
        mirrors = [ "${shared}#CACHIX_AUTH_TOKEN" ];
      };
      "outside:actions-FAST_FORWARD_PAT" = {
        select = "GitHub Actions secret FAST_FORWARD_PAT of this repository";
        origin = "issued";
        place = "github-cameron";
        procedure = "reissue-actions";
        class = "forge-token";
        mirrors = [ "${shared}#FAST_FORWARD_PAT" ];
      };
      "outside:actions-SOPS_AGE_KEY" = {
        select = "GitHub Actions secret SOPS_AGE_KEY of this repository: the ci reader's identity";
        origin = "imported";
        place = "github-cameron";
        procedure = "reissue-actions";
        class = "recipient-key";
        unlocks = [ "ci" ];
        mirrors = [ "outside:reader-ci" ];
      };
      "outside:cloud-environment-SOPS_AGE_KEY" = {
        select = "SOPS_AGE_KEY variable of the Claude Code cloud environment: the claude-sandbox-user identity";
        origin = "imported";
        place = "claude-cloud";
        procedure = "unrecorded";
        class = "recipient-key";
        unlocks = [ "claude-sandbox-user" ];
        mirrors = [ "outside:reader-claude-sandbox-user" ];
      };

      "outside:reader-ci" = reader "keystore" "ci" // {
        mirrors = [ "outside:actions-SOPS_AGE_KEY" ];
      };
      "outside:reader-admin" = reader "offline" "admin";
      "outside:reader-admin-user" = reader "keystore" "admin-user" // {
        mirrors = [ "legacy:secrets/bridge/crs58-age-key.enc#data" ];
      };
      "outside:reader-root-stibnite-32720546" = reader "yubikey" "root-stibnite-32720546";
      "outside:reader-root-pyrite-32720759" = reader "yubikey" "root-pyrite-32720759";
      "outside:reader-tara-user" = reader "keystore" "tara-user" // {
        mirrors = [ "legacy:secrets/bridge/tara-age-key.enc#data" ];
      };
      "outside:reader-claude-sandbox-user" = reader "keystore" "claude-sandbox-user" // {
        mirrors = [ "outside:cloud-environment-SOPS_AGE_KEY" ];
      };
      "outside:reader-raquel-user" = reader "unrecorded" "raquel-user";
      "outside:reader-janettesmith-user" = reader "unrecorded" "janettesmith-user";
      "outside:reader-christophersmith-user" = reader "unrecorded" "christophersmith-user";
      "outside:reader-runner-user" = reader "unrecorded" "runner-user";
      "outside:reader-fleet-deployer" = {
        select = "The fleet deployer's age identity, generated on cinnabar";
        origin = "generated";
        place = "host-local";
        procedure = "rekey-reader";
        class = "recipient-key";
        unlocks = [ "fleet-deployer" ];
      };

      "outside:emergency-root-key" = {
        select = "The SSH key admin-key-1 (crs58's login key), authorized for root on every machine";
        origin = "imported";
        place = "keystore";
        procedure = "unrecorded";
        class = "signing-key";
      };
      "outside:terraform-deploy-key" = {
        select = "terraform/.terraform-deploy-key, the SSH key OpenTofu installs on new Hetzner machines";
        origin = "generated";
        place = "terraform";
        procedure = "unrecorded";
        class = "signing-key";
      };
      "outside:gcp-terraform-deploy-key" = {
        select = "terraform/.gcp-terraform-deploy-key, the SSH key OpenTofu installs on new GCP machines";
        origin = "generated";
        place = "terraform";
        procedure = "unrecorded";
        class = "signing-key";
      };
      "outside:zerotier-metrics-token" = {
        select = "ZeroTier's metricstoken.secret, generated on each host that runs ZeroTier";
        origin = "generated";
        place = "host-local";
        procedure = "unrecorded";
        class = "service-shared";
      };

      "outside:ssh-host-key-stibnite" = darwinHostKey "stibnite";
      "outside:ssh-host-key-rosegold" = darwinHostKey "rosegold";
      "outside:ssh-host-key-argentum" = darwinHostKey "argentum";
      # blackphos's reader key is derived from this host key: one value.
      "outside:ssh-host-key-blackphos" = darwinHostKey "blackphos" // {
        unlocks = [ "blackphos" ];
      };
    };
}
