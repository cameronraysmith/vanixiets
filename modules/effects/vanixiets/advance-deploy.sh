# Body of the advance-deploy effect program (./advance-deploy.nix), which
# prepends the commit identity, the allowed-signers file and
# ./github-app-token.sh. argv: <owner>/<repo> --rev <commit>. It mints an App
# token narrowed to contents write and runs advance-deploy against the
# repository with it, the token reaching git as a header through git's
# environment configuration, never in a URL git could print.

if [ $# != 3 ] || [ "$2" != --rev ]; then
  echo "usage: advance-deploy-effect <owner>/<repo> --rev <commit>" >&2
  exit 2
fi
slug=$1
rev=$3
owner="${slug%%/*}"
repo="${slug#*/}"

mint_app_token advance-deploy https://api.github.com "$owner" "$repo" '{"contents": "write"}'

basic="$(printf 'x-access-token:%s' "$token" | base64 -w0)"
export GIT_CONFIG_COUNT=1
export GIT_CONFIG_KEY_0=http.https://github.com/.extraHeader
export GIT_CONFIG_VALUE_0="Authorization: Basic $basic"
unset basic

status=0
advance-deploy --remote "https://github.com/$slug.git" --allowed-signers "$allowed_signers" --rev "$rev" || status=$?
exit "$status"
