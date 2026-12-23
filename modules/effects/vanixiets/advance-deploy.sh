# Body of the advance-deploy effect program (./advance-deploy.nix), which
# prepends the commit identity, the allowed-signers file and
# ./github-app-token.sh. argv: <owner>/<repo> propose --rev <commit>, for the
# run on a push to main, or <owner>/<repo> move, for the scheduled run. It
# mints an App token narrowed to contents write and runs advance-deploy
# against the repository with it, the token reaching git as a header through
# git's environment configuration, never in a URL git could print.

usage() {
  echo "usage: advance-deploy-effect <owner>/<repo> propose --rev <commit>" >&2
  echo "       advance-deploy-effect <owner>/<repo> move" >&2
  exit 2
}
slug=${1-}
case "${2-}" in
  propose)
    { [ $# = 4 ] && [ "$3" = --rev ]; } || usage
    run=(propose --rev "$4")
    ;;
  move)
    [ $# = 2 ] || usage
    run=(move --allowed-signers "$allowed_signers")
    ;;
  *) usage ;;
esac
owner="${slug%%/*}"
repo="${slug#*/}"

mint_app_token advance-deploy https://api.github.com "$owner" "$repo" '{"contents": "write"}'

basic="$(printf 'x-access-token:%s' "$token" | base64 -w0)"
export GIT_CONFIG_COUNT=1
export GIT_CONFIG_KEY_0=http.https://github.com/.extraHeader
export GIT_CONFIG_VALUE_0="Authorization: Basic $basic"
unset basic

status=0
advance-deploy "${run[@]}" --remote "https://github.com/$slug.git" || status=$?
exit "$status"
