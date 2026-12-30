# Minting of an installation token of the GitHub App vanixiets-flake-updater,
# shared by the effect programs that write as it (./advance-deploy.nix,
# ./pull-request-notes.nix), which prepend this file to their own, and by
# sciexp/orbifold's for the App it writes as. The key
# exists on disk only until the JWT is signed, and the variables holding it
# are unset before the caller's later commands run.

github() {
  curl -sS --fail-with-body \
    -H 'Accept: application/vnd.github+json' \
    -H 'X-GitHub-Api-Version: 2022-11-28' \
    "$@"
}

# mint_app_token <program> <api> <owner> <repo> <permissions-json> signs a
# nine-minute JWT with FLAKE_UPDATER_APP_ID and FLAKE_UPDATER_PRIVATE_KEY,
# looks up the App's installation on <owner>/<repo> and mints a one-hour
# token narrowed to that repository and <permissions-json>, left in $token
# and as an Authorization header in $private/token.header. The EXIT trap
# revokes it and removes $private. Messages name <program>.
mint_app_token() {
  local program=$1 api=$2 owner=$3 repo=$4 permissions=$5 jwt installation installation_id request minted
  : "${FLAKE_UPDATER_APP_ID:?FLAKE_UPDATER_APP_ID is required}"
  : "${FLAKE_UPDATER_PRIVATE_KEY:?FLAKE_UPDATER_PRIVATE_KEY is required}"

  umask 077
  private="$(mktemp -d)"
  token=""
  revoke_api=$api
  revoke_program=$program
  trap revoke_app_token EXIT

  # gh-token signs locally and makes no request.
  printf '%s\n' "$FLAKE_UPDATER_PRIVATE_KEY" >"$private/key.pem"
  jwt="$(gh-token generate --jwt --duration 9 --app-id "$FLAKE_UPDATER_APP_ID" --key "$private/key.pem")"
  rm -f "$private/key.pem"
  unset FLAKE_UPDATER_APP_ID FLAKE_UPDATER_PRIVATE_KEY
  printf 'Authorization: Bearer %s\n' "$jwt" >"$private/jwt.header"
  unset jwt

  if ! installation="$(github -H @"$private/jwt.header" "$api/repos/$owner/$repo/installation")"; then
    echo "$program: the App has no installation on $owner/$repo, or the lookup failed" >&2
    exit 1
  fi
  installation_id="$(printf '%s' "$installation" | jq -er '.id')"
  echo "$program: App installation $installation_id on $owner/$repo"
  request="$(jq -nc --arg repo "$repo" --argjson permissions "$permissions" \
    '{repositories: [$repo], permissions: $permissions}')"
  if ! minted="$(github -X POST -H @"$private/jwt.header" -H 'Content-Type: application/json' \
    -d "$request" "$api/app/installations/$installation_id/access_tokens")"; then
    echo "$program: minting an installation token for $owner/$repo failed" >&2
    exit 1
  fi
  rm -f "$private/jwt.header"
  token="$(printf '%s' "$minted" | jq -er '.token')"
  printf 'Authorization: Bearer %s\n' "$token" >"$private/token.header"
}

# shellcheck disable=SC2329 # invoked by the EXIT trap
revoke_app_token() {
  if [ -n "$token" ]; then
    curl -sS -o /dev/null --fail -X DELETE -H @"$private/token.header" "$revoke_api/installation/token" ||
      echo "$revoke_program: could not revoke the installation token; it expires within the hour" >&2
  fi
  rm -rf "$private"
}
