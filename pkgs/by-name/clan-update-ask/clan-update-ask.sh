# --from-main fetches origin's main and runs that commit's clan-update-ask, so
# `just host update-ask`, which can only start the program of the local
# origin/main, deploys with the current one. A program from before the option
# refuses it.
usage="usage: clan-update-ask [--from-main] <host>"
from_main=
if [[ ${1-} == --from-main ]]; then
  from_main=1
  shift
fi
host=${1:?$usage}
shift
if (($# != 0)); then
  echo "clan-update-ask: takes the host alone, since with-root-key runs no other clan machines update option; $usage" >&2
  exit 2
fi

# The update decrypts and uploads the host's stored machine key, which only
# the two YubiKey root keys and the recovery key open, so it runs under
# with-root-key.
if ! command -v with-root-key >/dev/null || ! with-root-key --alone true; then
  echo "clan-update-ask: no root identity is available here (with-root-key is missing or refuses its identity file), and this program uploads $host's stored machine key, which only the two YubiKey root keys and the recovery key open; run it from an account that holds a root key; $host not activated" >&2
  exit 1
fi

repo=$(git rev-parse --show-toplevel)
# Everything runs from a clean clone at $rev, the commit the hold records:
# clan takes vars/ and sops/ from the flake it is given, so the secrets it
# uploads are that commit's, never the checkout's.
clone=$(mktemp -d)
trap 'rm -rf "$clone"' EXIT
git clone -q --shared --no-checkout "$repo" "$clone"
# $rev is main as origin has it now. The repository's own origin/main can be
# days old, and its commit would upload an earlier machine key over the
# installed one. The fetch runs in the clone, so it writes no ref, FETCH_HEAD
# or object into a repository that jj sessions share.
if ! url=$(git -C "$repo" remote get-url origin) || ! git -C "$clone" fetch -q --no-tags "$url" refs/heads/main; then
  echo "clan-update-ask: could not fetch main from origin, and the local origin/main may be older than it, so it is not deployed instead; $host not activated" >&2
  exit 1
fi
rev=$(git -C "$clone" rev-parse FETCH_HEAD)
# The package sets the floor `vanixiets-activate --rev` has; it is never read
# from the clone, so an old commit cannot bring an older floor.
floor=$CLAN_UPDATE_ASK_FLOOR
if ! git -C "$clone" merge-base --is-ancestor "$floor" "$rev"; then
  echo "clan-update-ask: origin's main is $rev, which does not descend from the floor $floor (modules/lib/secret-rotation/_activation-floor.nix), so the machine key it stores for $host may be one that was replaced since; $host not activated" >&2
  exit 1
fi
git -C "$clone" checkout -q --detach "$rev"
if [[ -n $from_main ]]; then
  echo "clan-update-ask: running clan-update-ask of ${rev:0:12}, origin's main as just fetched"
  nix --accept-flake-config run "$clone#clan-update-ask" -- "$host"
  exit
fi
export CLAN_NO_COMMIT=1

deploy=$(nix eval --json "$clone#lib.hosts.$host" --apply 'h: { inherit (h) deployUser fqdn class; }')
user=$(jq -r .deployUser <<<"$deploy")
fqdn=$(jq -r .fqdn <<<"$deploy")
class=$(jq -r .class <<<"$deploy")
# The deployer's bounds on reading a target and on waiting for its comin.
bounds=$(nix eval --json "$clone#lib.fleetDeployer.requestConfig" --apply 'c: { inherit (c) cominWait probeTimeout; }')
probe=$(jq -r .probeTimeout <<<"$bounds")
echo "clan-update-ask: $host from ${rev:0:12}, origin's main as just fetched"

# The hold names the person, as the registry's personOf maps this account
# (crs58 -> cameron). Only a person with a steering key, the one way a hand
# hold is released early, may set one.
account=$(id -un)
person=
if [[ $account =~ ^[a-z_][a-z0-9_-]*$ ]] && person=$(nix eval --raw "$clone#lib.personOf" --apply "f: f \"$account\"") \
  && [[ $(nix eval "$clone#lib.fleetDeployer.requesters" --apply "r: r ? \"$person\" && r.\"$person\".steeringKeys != [ ]") != true ]]; then
  person=
fi
if [[ -z $person ]]; then
  echo "clan-update-ask: $account is no person with a steering key, so nobody could release its hold before it expires; $host not activated" >&2
  exit 1
fi

if ! clan vars check "$host" --flake "$clone"; then
  echo "clan-update-ask: $host's vars are incomplete at ${rev:0:12}, origin's main as fetched; generate and publish them first" >&2
  exit 1
fi

node=$(uname -n)
here=
target=$user@$fqdn
if [[ $host == "${node%%.*}" ]]; then
  here=1
  target=$user@localhost
fi
sudo=
[[ $user == root ]] || sudo="sudo "

# nix-darwin's activation loads the primary user's launchd agents through
# `launchctl asuser <uid> sudo --user=<user> -- launchctl load`, which fails
# when that user has no desktop session and leaves the activation half done.
# The same chain running `launchctl managername` names the session the load
# would reach: Aqua is a desktop session, Background is none.
if [[ $class == darwin ]]; then
  launchd=$(nix eval --json "$clone#darwinConfigurations.\"$host\".config" \
    --apply 'c: { primary = c.system.primaryUser; agents = c.launchd.user.agents != { }; }')
  if [[ $(jq -r .agents <<<"$launchd") == true ]]; then
    primary=$(jq -r .primary <<<"$launchd")
    if [[ ! $primary =~ ^[a-z_][a-z0-9_-]*$ ]]; then
      echo "clan-update-ask: $host's primary user '$primary' is no account name; $host not activated" >&2
      exit 1
    fi
    # The name expands here on purpose, checked above as an account name.
    # shellcheck disable=SC2029
    if ! manager=$(ssh "$target" "${sudo}launchctl asuser \"\$(id -u -- $primary)\" sudo --user=$primary -- launchctl managername"); then
      echo "clan-update-ask: could not read on $target whether $primary is logged in at $host's desktop; $host not activated" >&2
      exit 1
    fi
    if [[ $manager != Aqua ]]; then
      echo "clan-update-ask: $primary is not logged in at $host's desktop, and nix-darwin loads user agents in $primary's desktop session, so the activation would abort partway; log in as $primary at $host's desktop (fast user switching is enough) and run again; $host not activated" >&2
      exit 1
    fi
  fi
fi

if [[ -n $here ]]; then
  new=$(clan machines build "$host" --flake "$clone" --no-link | tail -n 1)
  [[ $new == /nix/store/* ]] || {
    echo "clan-update-ask: no system path from clan machines build: $new" >&2
    exit 1
  }
  dix diff "$(readlink -f /run/current-system)" "$new"
  update=(--target-host "$target" --build-host localhost)
else
  drv=$(nix eval --raw "$clone#${class}Configurations.\"$host\".config.system.build.toplevel.drvPath")
  new=$(nix build --no-link --print-out-paths --eval-store auto --store "ssh-ng://$target" "$drv^*")
  dixdrv=$(nix eval --raw "$clone#${class}Configurations.\"$host\".pkgs.dix.drvPath")
  dix=$(nix build --no-link --print-out-paths --eval-store auto --store "ssh-ng://$target" "$dixdrv^out")
  # Both store paths expand here on purpose; the target runs dix by its store path.
  # shellcheck disable=SC2029
  ssh "$target" "$dix/bin/dix" diff /run/current-system "$new"
  # The registry's targetHost names the ZeroTier address, which macOS Local
  # Network privacy refuses to clan's Nix-built ssh; activation reaches the
  # host by the same fqdn the diff uses, and builds there as before.
  update=(--target-host "$target")
fi

printf 'Activate %s? [y/N] ' "$host"
read -r answer || answer=
if [[ $answer != [yY] ]]; then
  echo "clan-update-ask: $host not activated"
  exit 0
fi

# The hold keeps a converging host's gate from taking it back to the deploy
# branch: the line fleet-deploy-request writes, with the session `hand`,
# which the deployer reserves for a person's own deploys and releases only
# through the steering key. It is appended as root through the record's
# helper. A host whose system predates the helper runs no gate, so it is
# activated without a hold.
append=/run/current-system/sw/bin/deploy-record-append
# record <line>: append one line to the target's deploy record as root.
record() {
  # The line expands here on purpose, quoted for the target's shell.
  # shellcheck disable=SC2029
  ssh "$target" "$sudo$append '${1//\'/\'\\\'\'}'"
}
hold=
if ssh "$target" test -x "$append"; then
  hold=$(od -An -N6 -tx1 /dev/urandom | tr -d ' \n')
  expires=$(date -u -d '+24 hours' +%Y-%m-%dT%H:%M:%S.%3NZ)
  if ! record "$(jq -cn --arg host "$host" --arg hold "$hold" --arg by "$person" --arg commit "$rev" \
    --arg closure "$new" --arg until "$expires" \
    '{$host, kind: "hold", $hold, $by, session: "hand", $commit, $closure, $until}')"; then
    echo "clan-update-ask: could not append a hold to $host's deploy record; $host not activated" >&2
    exit 1
  fi
  echo "clan-update-ask: hold $hold on $host until $expires"
elif (($? == 1)); then
  echo "clan-update-ask: $host has no deploy-record-append, so no gate reads a hold there; activating without one" >&2
else
  echo "clan-update-ask: could not reach $target to hold $host; $host not activated" >&2
  exit 1
fi
# release <why>: release this run's hold, saying why and whether it was.
release() {
  if record "$(jq -cn --arg host "$host" --arg hold "$hold" --arg by "$person" '{$host, kind: "release", release: $hold, $by}')"; then
    echo "clan-update-ask: $1; hold $hold is released" >&2
  else
    echo "clan-update-ask: $1; hold $hold could not be released and stays until it expires" >&2
  fi
}
# With the hold written comin's gate accepts nothing new, so the update waits
# only for what comin already started, as the deployer does and through the
# same read; a host without comin is idle.
root=()
[[ $user == root ]] || root=(--sudo)
status=0
busy=$(comin-idle-wait "${root[@]}" --prefix "clan-update-ask: " "$host" "$(jq -r .cominWait <<<"$bounds")" "$probe" ssh "$target") || status=$?
if ((status != 0)); then
  [[ -n $busy ]] || busy="comin-idle-wait exited $status"
  if [[ -n $hold ]]; then
    release "$busy"
  else
    echo "clan-update-ask: $busy" >&2
  fi
  echo "clan-update-ask: $host not activated" >&2
  exit "$status"
fi
# A touch deploys only the fetched commit: the clone is still at it, with
# nothing changed or added.
if [[ $(git -C "$clone" rev-parse HEAD) != "$rev" || -n $(git -C "$clone" status --porcelain --untracked-files=all) ]]; then
  why="the clone is no longer the fetched ${rev:0:12} unchanged"
  if [[ -n $hold ]]; then
    release "$why"
  else
    echo "clan-update-ask: $why" >&2
  fi
  echo "clan-update-ask: $host not activated" >&2
  exit 1
fi
cmd=(with-root-key --alone clan machines update "$host" --flake "$clone" "${update[@]}")
echo "clan-update-ask: updating $host to $rev, origin's main as fetched, with the root key: ${cmd[*]}"
echo "clan-update-ask: expect one PIN prompt and one touch, to open $host's stored machine key for the upload, since only the two YubiKey root keys and the recovery key open it; a second request is a reason to stop with Ctrl-C, not to touch"
echo "clan-update-ask: this installs the machine key ${rev:0:12} stores for $host over the one $host holds; do not run it for a host whose replaced key is not on main yet"
"${cmd[@]}" || status=$?
# A failed update releases its hold unless the host runs the held closure
# anyway, since clan can fail after activating, as fleet-deploy-request does.
if ((status != 0)); then
  if [[ -n $hold ]]; then
    if ! running=$(timeout $((probe + 5)) ssh -o ConnectTimeout="$probe" "$target" readlink -f /run/current-system); then
      echo "clan-update-ask: clan machines update failed, and whether $host runs $new cannot be read; hold $hold stays until a steering key releases it or it expires" >&2
    elif [[ $running == "$new" ]]; then
      echo "clan-update-ask: clan machines update failed, but $host runs $new; hold $hold stays" >&2
    else
      release "clan machines update failed"
    fi
  fi
  exit "$status"
fi
if [[ -n $(git -C "$clone" status --porcelain) ]]; then
  echo "clan-update-ask: warning: the update changed the clone of ${rev:0:12}:" >&2
  git -C "$clone" status --porcelain >&2
fi
