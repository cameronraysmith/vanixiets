# The show, check, validate, ghsecrets, update-all-keys and provision-bridge-key
# recipes run pkgs/by-name/vanixiets-secrets as of origin/main, since it acts on
# secret files and on the forge.
set working-directory := '..'

import 'common.just'

github_repo := "cameronraysmith/vanixiets"

[default]
[private]
list:
    @just --list secrets

# Show existing secrets using sops
show:
    @{{ nix_cmd }} run ".?rev=$(git rev-parse origin/main)#vanixiets-secrets" -- show

# Check secrets are available in sops environment.
check:
    @{{ nix_cmd }} run ".?rev=$(git rev-parse origin/main)#vanixiets-secrets" -- check

# Edit a sops encrypted file
edit file:
    @sops {{ file }}

# Show specific secret value from shared secrets
get key:
    @sops -d --extract '["{{ key }}"]' secrets/shared.yaml

# Run command with all shared secrets as environment variables
run +command:
    @sops exec-env secrets/shared.yaml '{{ command }}'

# Validate all sops encrypted files can be decrypted
validate:
    @{{ nix_cmd }} run ".?rev=$(git rev-parse origin/main)#vanixiets-secrets" -- validate

[doc("Write a page of all recorded keys to logs/keys.md, made anew each time; nothing is decrypted")]
keys:
    {{ nix_cmd }} run .#key-table -- logs/keys.md

# This repository's Actions secrets (CACHIX_AUTH_TOKEN, FAST_FORWARD_PAT,
# FLAKE_UPDATER_APP_ID, FLAKE_UPDATER_PRIVATE_KEY, SOPS_AGE_KEY) were deleted at
# GitHub on purpose. Running this uploads the first again.
#
# Update github secrets for repo from environment variables
[positional-arguments]
ghsecrets repo=github_repo:
    {{ nix_cmd }} run ".?rev=$(git rev-parse origin/main)#vanixiets-secrets" -- ghsecrets "$@"

# Re-apply .sops.yaml's creation rules to every file in the legacy secrets/ tree
# (sops updatekeys). Run after changing an anchor or a rule's recipients; then
# `sops rotate --in-place` any file that lost a recipient. Clan's own sops store
# (sops/, vars/) is maintained with clan commands, not this recipe.
[doc("Re-apply .sops.yaml's creation rules to every file in the legacy secrets/ tree (sops updatekeys); the secrets guide's procedure for changing recipients and rotating keys uses it")]
update-all-keys:
    {{ nix_cmd }} run ".?rev=$(git rev-parse origin/main)#vanixiets-secrets" -- update-all-keys

# Usage: just secrets provision-bridge-key <sops-identity> [bw-item-name]
# Examples:
#   just secrets provision-bridge-key raquel              -> looks up sops-raquel-user-ssh
#   just secrets provision-bridge-key crs58 sops-admin-user-ssh  -> uses explicit item name
[doc("Encrypt a user's Bitwarden-derived age key to the NixOS bridge recipients (secrets/bridge/<identity>-age-key.enc), for home-manager key delivery on NixOS")]
[positional-arguments]
provision-bridge-key identity bw_item=("sops-" + identity + "-user-ssh"):
    {{ nix_cmd }} run ".?rev=$(git rev-parse origin/main)#vanixiets-secrets" -- provision-bridge-key "$@"
