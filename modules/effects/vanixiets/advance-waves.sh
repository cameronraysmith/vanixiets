# Body of the advance-waves effect program (./advance-waves.nix), which
# prepends the repository as $remote and $slug, the allowed-signers file, the
# waves configuration, the observations file and ./github-app-token.sh. It
# takes no argument. It
# mints an App token narrowed to contents write and runs advance-waves with
# it, the token reaching git as a header through git's environment
# configuration, never in a URL git could print.

if [ $# != 0 ]; then
  echo "usage: advance-waves-effect" >&2
  exit 2
fi
owner="${slug%%/*}"
repo="${slug#*/}"

mint_app_token advance-waves https://api.github.com "$owner" "$repo" '{"contents": "write"}'

basic="$(printf 'x-access-token:%s' "$token" | base64 -w0)"
# Never beside flake.lib.fleetConvergence.sourceEnvironment, which also writes number 0.
export GIT_CONFIG_COUNT=1
export GIT_CONFIG_KEY_0=http.https://github.com/.extraHeader
export GIT_CONFIG_VALUE_0="Authorization: Basic $basic"
unset basic

status=0
advance-waves --remote "$remote" --allowed-signers "$allowed_signers" \
  --config "$waves_config" --observations "$observations" || status=$?
exit "$status"
