# Body of the advance-deploy effect program (./advance-deploy.nix), which
# prepends the commit identity, the repository as $remote and $slug, and
# ./github-app-token.sh. argv: propose --rev <commit>. It mints an App token
# narrowed to contents write and runs advance-deploy against the repository
# with it, the token reaching git as a header through git's environment
# configuration, never in a URL git could print.

if [ $# != 3 ] || [ "$1 $2" != "propose --rev" ]; then
  echo "usage: advance-deploy-effect propose --rev <commit>" >&2
  exit 2
fi
owner="${slug%%/*}"
repo="${slug#*/}"

mint_app_token advance-deploy https://api.github.com "$owner" "$repo" '{"contents": "write"}'

basic="$(printf 'x-access-token:%s' "$token" | base64 -w0)"
# Never beside flake.lib.fleetConvergence.sourceEnvironment, which also writes number 0.
export GIT_CONFIG_COUNT=1
export GIT_CONFIG_KEY_0=http.https://github.com/.extraHeader
export GIT_CONFIG_VALUE_0="Authorization: Basic $basic"
unset basic

status=0
advance-deploy "$@" --remote "$remote" || status=$?
exit "$status"
