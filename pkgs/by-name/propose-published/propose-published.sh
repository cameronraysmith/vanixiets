# propose-published <target> <commit> <directory>: advance-deploy propose for a
# commit just published as main of <target> from the checked-out <directory>,
# whose files at HEAD it must carry. It cannot know that those files were
# built: the caller must run it only on a commit nixbot has built green.
# <target> is an https:// address, with PUBLISH_TOKEN, or an SSH one, with
# PUBLISH_KEY_FILE, a private key's path.
# Either is the only credential: the token goes to the target's own origin
# alone, as a header through git's environment, and ssh offers no other key
# and trusts only the host keys in $known_hosts. Nothing stands in for a
# missing argument or credential.
refuse() {
  echo "propose-published: $1; nothing was proposed" >&2
  exit 2
}
if [ $# != 3 ] || [ -z "$1" ] || [ -z "$2" ] || [ -z "$3" ]; then
  echo "usage: propose-published <target> <commit> <directory>; nothing was proposed" >&2
  exit 2
fi
token=${PUBLISH_TOKEN:-} key=${PUBLISH_KEY_FILE:-}
unset PUBLISH_TOKEN PUBLISH_KEY_FILE
if [[ $1 =~ ^(https://[^/]+)/ ]]; then
  [ -n "$token" ] || refuse "PUBLISH_TOKEN is not set, which an https:// target needs"
  [ -z "$key" ] || refuse "PUBLISH_KEY_FILE is set, which an https:// target does not use"
  basic="$(printf 'x-access-token:%s' "$token" | base64 | tr -d '\n')"
  # Never beside another setting of GIT_CONFIG_COUNT, which also writes number 0.
  export GIT_CONFIG_COUNT=1
  export GIT_CONFIG_KEY_0="http.${BASH_REMATCH[1]}/.extraHeader"
  export GIT_CONFIG_VALUE_0="Authorization: Basic $basic"
elif [[ $1 =~ ^(ssh://|[^/:@]+@[^/:]+:) ]]; then
  [ -n "$key" ] || refuse "PUBLISH_KEY_FILE is not set, which an SSH target needs"
  [ -z "$token" ] || refuse "PUBLISH_TOKEN is set, which an SSH target does not use"
  { [ -f "$key" ] && [ -r "$key" ]; } || refuse "PUBLISH_KEY_FILE names no readable file"
  # git runs this through a shell. IdentitiesOnly alone would still offer a
  # listed key through an agent.
  GIT_SSH_COMMAND="$(command -v ssh) -F none -i $(printf %q "$(realpath "$key")") -o IdentitiesOnly=yes -o IdentityAgent=none -o BatchMode=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile=$known_hosts -o GlobalKnownHostsFile=/dev/null"
  export GIT_SSH_COMMAND
else
  refuse "$1 is neither an https:// nor an SSH address"
fi
if ! tree="$(git -C "$3" rev-parse --verify --quiet 'HEAD:./')"; then
  echo "propose-published: $3 is no directory of a git checkout's HEAD; nothing was proposed" >&2
  exit 1
fi
exec advance-deploy propose --remote "$1" --rev "$2" --built-tree "$tree"
