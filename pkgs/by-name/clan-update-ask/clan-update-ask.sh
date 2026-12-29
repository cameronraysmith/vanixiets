# README.md says what is deployed and whose program runs. Without --released
# the program hands over to the release's own. --from-release says just that;
# the recipe names it because a program that would take main refuses it.
# --from-main is what an older recipe says.
usage="usage: clan-update-ask [--from-release] <host>"
released=
case ${1-} in
  --released)
    released=1
    shift
    ;;
  --from-release | --from-main) shift ;;
esac
host=${1:?$usage}
shift
if (($# != 0)) || [[ $host == -* ]]; then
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
# Set while this run's hold may stand on the host.
held=
on_exit() {
  rm -rf "$clone"
  if [[ -n $held ]]; then
    echo "clan-update-ask: this run ended without releasing hold $hold on $host, which stays until $expires" >&2
  fi
}
trap on_exit EXIT
git clone -q --shared --no-checkout "$repo" "$clone"
# The release is what the source setting's repository has now, read with the
# person's own git credentials. The checkout's refs can be days old, and an
# earlier commit would upload an earlier machine key over the installed one.
# The fetch runs in the clone, so a repository that jj sessions share keeps
# its refs, FETCH_HEAD and objects as they are.
url=$CLAN_UPDATE_ASK_ADDRESS
if ! git -C "$clone" fetch -q --no-tags "$url" refs/heads/deploy; then
  echo "clan-update-ask: could not fetch the release, the branch deploy, from $url; nothing local is deployed instead; $host not activated" >&2
  exit 1
fi
tip=$(git -C "$clone" rev-parse FETCH_HEAD)
# The check comin makes on the servers, against the same list. A server passes
# by an unsigned commit and keeps its release; here a person is told.
if [[ -z $CLAN_UPDATE_ASK_SIGNERS ]]; then
  echo "clan-update-ask: this build of the program knows no release key; run it as the flake's app: nix run .#clan-update-ask -- $host; $host not activated" >&2
  exit 1
fi
if ! git -C "$clone" -c gpg.ssh.program=ssh-keygen -c gpg.ssh.allowedSignersFile="$CLAN_UPDATE_ASK_SIGNERS" verify-commit "$tip"; then
  echo "clan-update-ask: ${tip:0:12}, the newest commit of deploy, is not signed by a release key this program knows, so it is no release; find out who pushed it, or fetch if the keys changed; $host not activated" >&2
  exit 1
fi
# $rev is the commit of main that the release names. Its hold names it too,
# because the servers count what they run by commits of main.
rev=$(git -C "$clone" log -1 --format='%(trailers:key=Main,valueonly)' "$tip")
if [[ ! $rev =~ ^[0-9a-f]{40}$ ]] || ! git -C "$clone" merge-base --is-ancestor "$rev" "$tip" ||
  [[ $(git -C "$clone" rev-parse "$rev^{tree}") != "$(git -C "$clone" rev-parse "$tip^{tree}")" ]]; then
  echo "clan-update-ask: the signed commit ${tip:0:12} of deploy does not hold the files of one commit of main that it names, so it is no release; $host not activated" >&2
  exit 1
fi
# The package sets the floor `vanixiets-activate --rev` has; it is never read
# from the clone, so an old commit cannot bring an older floor.
floor=$CLAN_UPDATE_ASK_FLOOR
if ! git -C "$clone" merge-base --is-ancestor "$floor" "$rev"; then
  echo "clan-update-ask: the release is $rev, which does not descend from the floor $floor (modules/lib/secret-rotation/_activation-floor.nix), so the machine key it stores for $host may be one that was replaced since; $host not activated" >&2
  exit 1
fi
git -C "$clone" checkout -q --detach "$rev"
# Of a plain path or a git reference clan evaluates the flake at the
# repository's top, whatever directory it names, so a flake in a directory is
# handed over as path:. At the top path: would copy .git into the source too.
flake=$clone
# The age of the release, for the person to judge: an earlier release on deploy
# is signed as well.
signed=$(git -C "$clone" log -1 --format=%cd --date=format-local:'%Y-%m-%d %H:%M' "$tip")
[[ $CLAN_UPDATE_ASK_DIRECTORY == . ]] || flake=path:$clone/$CLAN_UPDATE_ASK_DIRECTORY
if [[ -z $released ]]; then
  echo "clan-update-ask: running clan-update-ask of ${rev:0:12}, the signed release"
  status=0
  # The settings it accepts are those of the signed tree checked above.
  nix --accept-flake-config run "$flake#clan-update-ask" -- --released "$host" || status=$?
  # A program from before --released would deploy main, and refuses the option.
  if ((status == 2)); then
    echo "clan-update-ask: the program of the release ${rev:0:12} is from before it deployed releases: it takes main, signed or not, so it was not let; release a newer commit with just release and run again; $host not activated" >&2
  fi
  exit "$status"
fi
export CLAN_NO_COMMIT=1

deploy=$(nix eval --json "$flake#lib.hosts.$host" --apply 'h: { inherit (h) deployUser fqdn class; }')
user=$(jq -r .deployUser <<<"$deploy")
fqdn=$(jq -r .fqdn <<<"$deploy")
class=$(jq -r .class <<<"$deploy")
# The deployer's bounds on reading a target and on waiting for its comin.
bounds=$(nix eval --json "$flake#lib.fleetDeployer.requestConfig" --apply 'c: { inherit (c) cominWait probeTimeout; }')
probe=$(jq -r .probeTimeout <<<"$bounds")
echo "clan-update-ask: $host from ${rev:0:12}, the signed release (signed $signed)"

# The hold names the person, as the registry's personOf maps this account
# (crs58 -> cameron).
account=$(id -un)
if [[ ! $account =~ ^[a-z_][a-z0-9_-]*$ ]] || ! person=$(nix eval --raw "$flake#lib.personOf" --apply "f: f \"$account\""); then
  echo "clan-update-ask: $account is no person of the fleet (flake.lib.personOf), whom the hold on $host would name; $host not activated" >&2
  exit 1
fi

if ! clan vars check "$host" --flake "$flake"; then
  echo "clan-update-ask: $host's vars are incomplete at ${rev:0:12}, the signed release; generate them and release a commit that has them first" >&2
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
  launchd=$(nix eval --json "$flake#darwinConfigurations.\"$host\".config" \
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
  new=$(clan machines build "$host" --flake "$flake" --no-link | tail -n 1)
  [[ $new == /nix/store/* ]] || {
    echo "clan-update-ask: no system path from clan machines build: $new" >&2
    exit 1
  }
  dix diff "$(readlink -f /run/current-system)" "$new"
  update=(--target-host "$target" --build-host localhost)
else
  drv=$(nix eval --raw "$flake#${class}Configurations.\"$host\".config.system.build.toplevel.drvPath")
  new=$(nix build --no-link --print-out-paths --eval-store auto --store "ssh-ng://$target" "$drv^*")
  dixdrv=$(nix eval --raw "$flake#${class}Configurations.\"$host\".pkgs.dix.drvPath")
  dix=$(nix build --no-link --print-out-paths --eval-store auto --store "ssh-ng://$target" "$dixdrv^out")
  # Both store paths expand here on purpose; the target runs dix by its store path.
  # shellcheck disable=SC2029
  ssh "$target" "$dix/bin/dix" diff /run/current-system "$new"
  # Activation reaches the host by the name the diff used, and builds there.
  update=(--target-host "$target")
fi

printf 'Activate %s? [y/N] ' "$host"
read -r answer || answer=
if [[ $answer != [yY] ]]; then
  echo "clan-update-ask: $host not activated"
  exit 0
fi

# The hold keeps a converging host's gate from accepting a release while this
# runs, and its commit and closure are what attribute the deployed commit to
# the host afterwards. It is the line fleet-deploy-request writes, with the
# session `hand`, which the deployer reserves for a person's own deploys. It
# lasts until the update ends; `until` bounds a run that dies before that. It
# must outlast every run, since a release is accepted once it passes: after the
# wait for comin, clan evaluates, builds and switches in one command, which
# leaves no moment to renew the hold. It is appended as root through the
# record's helper. A host whose system predates the helper runs no gate, so it
# is activated without a hold.
append=/run/current-system/sw/bin/deploy-record-append
# record <line>: append one line to the target's deploy record as root.
record() {
  # The line expands here on purpose, quoted for the target's shell.
  # shellcheck disable=SC2029
  ssh "$target" "$sudo$append '${1//\'/\'\\\'\'}'"
}
# release <why>: say why, and release this run's hold when it has one.
release() {
  if [[ -z $held ]]; then
    echo "clan-update-ask: $1" >&2
  elif record "$(jq -cn --arg host "$host" --arg hold "$hold" --arg by "$person" '{$host, kind: "release", release: $hold, $by}')"; then
    echo "clan-update-ask: $1; hold $hold is released" >&2
  else
    echo "clan-update-ask: $1; hold $hold could not be released and stays until $expires" >&2
  fi
  held=
}
# stop <status> <why>: end without an update.
stop() {
  release "$2"
  echo "clan-update-ask: $host not activated" >&2
  exit "$1"
}
# judge <jq filter>: the filter over the target's deploy record, where $at is
# this run's hold line, active($i) says whether the hold at $i is neither
# released nor expired, finished($i) whether its closure was activated after
# it, and plain is a value as a message may show it. A person reads it beside
# commands to paste as root, so nothing in it may read as one or break the
# line. deploy-record-append takes no other, but root can write the file.
judge() {
  ssh "$target" "grep -E '\"(hold|release|closure)\":' /var/log/deploy-record.jsonl" | jq -Rnr --arg own "$hold" '
    def plain: if . == null or . == "" then "none" else tostring | gsub("[^A-Za-z0-9 ._@+:-]"; "?") | .[0:128] end;
    def seconds: sub("\\.[0-9]+Z$"; "Z") | fromdateiso8601;
    [inputs | fromjson? | objects] as $lines
    | def active($i): $lines[$i] as $h
        | (try ($h.until | seconds) catch 0) > now and (any($lines[]; .kind == "release" and .release == $h.hold) | not);
      def finished($i): $lines[$i] as $h
        | $h.closure != null and any($lines[$i + 1:][]; (.kind // "activation") == "activation" and .closure == $h.closure);
      ([$lines | to_entries[] | select(.value.kind == "hold" and .value.hold == $own).key][0]
        // error("the deploy record does not show this hold")) as $at
    | '"$1"
}
hold=
if ssh "$target" test -x "$append"; then
  hold=$(od -An -N6 -tx1 /dev/urandom | tr -d ' \n')
  expires=$(date -u -d '+24 hours' +%Y-%m-%dT%H:%M:%S.%3NZ)
  # The line can be there though the answer was lost.
  held=1
  if ! record "$(jq -cn --arg host "$host" --arg hold "$hold" --arg by "$person" --arg commit "$rev" \
    --arg closure "$new" --arg until "$expires" \
    '{$host, kind: "hold", $hold, $by, session: "hand", $commit, $closure, $until}')"; then
    stop 1 "could not append a hold to $host's deploy record"
  fi
  echo "clan-update-ask: hold $hold on $host until $expires, released when the update ends"
elif (($? == 1)); then
  echo "clan-update-ask: $host has no deploy-record-append, so no gate reads a hold there; activating without one" >&2
else
  echo "clan-update-ask: could not reach $target to hold $host; $host not activated" >&2
  exit 1
fi
# The record is read after the hold was appended: appends take the record's
# lock, so of two deploys that start together the later one finds the other's
# hold and gives way to it.
if [[ -n $hold ]]; then
  # A hand deploy's hold counts while it is active, also once its system was
  # activated: a restart into that system writes the activation line while the
  # program on the workstation still switches, and releases its hold only then.
  # The .ts of both lines is the host's clock, so their distance is the age.
  # shellcheck disable=SC2016
  older=$(judge 'range($at) as $i | $lines[$i]
    | select(.kind == "hold" and active($i) and (.session == "hand" or (finished($i) | not)))
    | ((($lines[$at].ts | seconds) - (.ts | seconds)) / 60 | floor) as $minutes
    | [(.hold, .by, .session, .until | plain), "\($minutes / 60 | floor) h \($minutes % 60) min", finished($i)] | @tsv') \
    || stop 1 "could not read $host's deploy record"
  if [[ -n $older ]]; then
    why='' command=''
    while IFS=$'\t' read -r id by session until _; do
      why+="${why:+ and }hold $id, set by $by (session $session), until $until"
    done <<<"$older"
    release "an older deploy of $host has not finished: $why"
    while IFS=$'\t' read -r id by session until age activated; do
      if ! [[ $id =~ ^[0-9a-f]{12}$ ]]; then
        echo "clan-update-ask: the id of hold $id has a form no deploy program writes, so no command is given for it; read it in /var/log/deploy-record.jsonl on $host"
        continue
      fi
      by_command=$(jq -cn --arg host "$host" --arg hold "$id" '{$host, kind: "release", release: $hold, by: "root on \($host)"}')
      by_command="$append ${by_command@Q}"
      # Two people deploying by hand settle it between them.
      if [[ $session == hand ]]; then
        echo "clan-update-ask: whether the deploy of hold $id is dead: the hold is $age old, and a hand deploy runs no rollback watcher, so ask $by whether that run goes on; the hold ends with it, or at $until"
        if [[ $activated == true ]]; then
          echo "clan-update-ask: only once that run is known to have ended, release hold $id with a steering key, or with this command as root on $host; a run that still switches would go on beside this one:"
          echo "$by_command"
        fi
        continue
      fi
      see="systemctl is-active fleet-deploy-watch-$id"
      [[ $class != darwin ]] || see="cat /var/run/fleet-deploy/watching (it prints $id while the watcher runs)"
      echo "clan-update-ask: whether the deploy of hold $id is dead: the hold is $age old; see on $host whether the rollback watcher fleet-deploy-watch-$id runs: $see; a deploy under way can wait $(jq -r '.cominWait / 60 | ceil' <<<"$bounds") min or more before it starts its watcher"
      echo "clan-update-ask: if it is dead, release hold $id with this command, as root on $host, or with a steering key:"
      echo "$by_command"
      command=1
    done <<<"$older" >&2
    if [[ -n $command ]]; then
      echo "clan-update-ask: after that command a deploy still under way is no longer kept apart from this one: it stops when it finds its hold released before it activates, and goes on beside this one when it is past that; then run just host update-ask $host again" >&2
    fi
    stop 4 "gave way to the older deploy"
  fi
fi
# With the hold written comin's gate accepts nothing new, so the update waits
# only for what comin already started, as the deployer does and through the
# same read; a host without comin is idle.
root=()
[[ $user == root ]] || root=(--sudo)
status=0
busy=$(comin-idle-wait "${root[@]}" --prefix "clan-update-ask: " "$host" "$(jq -r .cominWait <<<"$bounds")" "$probe" ssh "$target") || status=$?
((status == 0)) || stop "$status" "${busy:-comin-idle-wait exited $status}"
# A touch deploys only the fetched commit: the clone is still at it, with
# nothing changed or added.
if [[ $(git -C "$clone" rev-parse HEAD) != "$rev" || -n $(git -C "$clone" status --porcelain --untracked-files=all) ]]; then
  stop 1 "the clone is no longer the fetched ${rev:0:12} unchanged"
fi
# Someone who took this run for dead may have released its hold and deployed.
if [[ -n $hold ]]; then
  # shellcheck disable=SC2016
  still=$(judge 'active($at)') || stop 1 "could not read $host's deploy record"
  if [[ $still != true ]]; then
    held=
    stop 1 "hold $hold was released or expired on $host while this run waited"
  fi
fi
cmd=(with-root-key --alone clan machines update "$host" --flake "$flake" "${update[@]}")
echo "clan-update-ask: updating $host to $rev, the signed release, with the root key: ${cmd[*]}"
echo "clan-update-ask: expect one PIN prompt and one touch, to open $host's stored machine key for the upload, since only the two YubiKey root keys and the recovery key open it; a second request is a reason to stop with Ctrl-C, not to touch"
echo "clan-update-ask: this installs the machine key ${rev:0:12} stores for $host over the one $host holds; do not run it for a host whose replaced key is not released yet"
"${cmd[@]}" || status=$?
# The hold ends with the update, whether that activated or not.
if ((status != 0)); then
  [[ -z $hold ]] || release "clan machines update failed"
  exit "$status"
fi
[[ -z $hold ]] || release "clan machines update ended"
if [[ -n $(git -C "$clone" status --porcelain) ]]; then
  echo "clan-update-ask: warning: the update changed the clone of ${rev:0:12}:" >&2
  git -C "$clone" status --porcelain >&2
fi
