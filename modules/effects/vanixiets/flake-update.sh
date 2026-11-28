# Body of the flake-update program (./flake-update.nix), which prepends
# `nixbot_flake_update`, the command running nixbot's vendored flake-update
# script with this repository's configuration, the commit identity, and
# ./github-app-token.sh.
#
# Run in nixbot's checkout of the default branch by the registry's schedule
# entry point, which exports FLAKE_UPDATER_APP_ID and FLAKE_UPDATER_PRIVATE_KEY.
# It mints a one-hour installation token of the vanixiets-flake-updater App,
# narrowed to this repository with contents and pull_requests write, hands it
# to nixbot's script through a private secrets file, and revokes it on exit.
# Neither the key nor the variables holding it reach nixbot's script. Nothing
# is pushed unless a token was minted.

# The forge and repository behind origin, read as nixbot's script reads them.
origin="$(git config --get remote.origin.url)"
scheme="${origin%%://*}"
case "$scheme" in
  http | https) ;;
  *)
    echo "flake-update: origin is not an http(s) URL" >&2
    exit 1
    ;;
esac
rest="${origin#*://}"
authority="${rest%%/*}"
host="${authority##*@}"
slug="${rest#*/}"
slug="${slug%/}"
slug="${slug%.git}"
owner="${slug%%/*}"
repo="${slug#*/}"
unset origin rest authority
if [ "$scheme://$host" = https://github.com ]; then
  api=https://api.github.com
else
  api="$scheme://$host/api/v3"
fi

mint_app_token flake-update "$api" "$owner" "$repo" '{"contents": "write", "pull_requests": "write"}'

# The shape nixbot's script reads its token from.
printf '%s' "$token" | jq -Rc '{token: {data: {token: .}}}' >"$private/secrets.json"
export HERCULES_CI_SECRETS_JSON="$private/secrets.json"

status=0
"${nixbot_flake_update[@]}" || status=$?
exit "$status"
