# Body of the advance-deploy effect program (./advance-deploy.nix), which
# prepends the commit identity, the repository as $remote and $slug, the
# allowed-signers file, the later waves' branches and ./github-app-token.sh. argv: propose --rev <commit>,
# for the run on a push to main, or move, for the scheduled run. It
# mints an App token narrowed to contents write and runs advance-deploy
# against the repository with it, the token reaching git as a header through
# git's environment configuration, never in a URL git could print.

usage() {
  echo "usage: advance-deploy-effect propose --rev <commit>" >&2
  echo "       advance-deploy-effect move" >&2
  exit 2
}
case "${1-}" in
  propose)
    { [ $# = 3 ] && [ "$2" = --rev ]; } || usage
    run=(propose --rev "$3")
    ;;
  move)
    [ $# = 1 ] || usage
    run=(move --allowed-signers "$allowed_signers" "${wave_branches[@]/#/--wave-branch=}")
    ;;
  *) usage ;;
esac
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
advance-deploy "${run[@]}" --remote "$remote" || status=$?
exit "$status"
