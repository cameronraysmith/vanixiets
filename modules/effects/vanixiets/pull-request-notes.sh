# Body of the pull-request-notes effect program (./pull-request-notes.nix),
# which prepends the commit identity and ./github-app-token.sh. argv:
# <owner>/<repo> --rev <commit>. It mints an App token narrowed to contents
# write and pull_requests read, clones the default branch's commits without
# trees or blobs into a private directory, and runs pull-request-notes there
# over the commits of <commit> no noted commit reaches.

if [ $# != 3 ] || [ "$2" != --rev ]; then
  echo "usage: pull-request-notes-effect <owner>/<repo> --rev <commit>" >&2
  exit 2
fi
slug=$1
rev=$3
owner="${slug%%/*}"
repo="${slug#*/}"

mint_app_token pull-request-notes https://api.github.com "$owner" "$repo" \
  '{"contents": "write", "pull_requests": "read"}'

# The token reaches git as a header, never in a URL git could print and never in
# an argument: for the clone from its environment alone, and for the later
# fetches and pushes from the clone's own configuration.
basic="$(printf 'x-access-token:%s' "$token" | base64 -w0)"
GIT_CONFIG_COUNT=1 \
  GIT_CONFIG_KEY_0=http.https://github.com/.extraHeader \
  GIT_CONFIG_VALUE_0="Authorization: Basic $basic" \
  git clone --quiet --bare --filter=tree:0 --single-branch --branch main \
  "https://github.com/$slug.git" "$private/repository"
printf '[http "https://github.com/"]\n\textraHeader = Authorization: Basic %s\n' "$basic" \
  >>"$private/repository/config"
unset basic
export GIT_DIR="$private/repository"
if ! git cat-file -e "$rev^{commit}" 2>/dev/null; then
  git fetch --quiet --filter=tree:0 origin "$rev"
fi

status=0
GITHUB_TOKEN="$token" pull-request-notes --repository "$slug" --rev "$rev" || status=$?
exit "$status"
