#!/usr/bin/env bash
# drill.sh [--clean-up | --rehearsal FILE]: restores magnetite's PostgreSQL
# databases and its Kanidm accounts from the off-host copy into scratch
# databases on this Mac, after decrypting Kanidm's and Rauthy's copies with the
# root key, opens Rauthy's with its key from the repository, judges them and
# deletes everything again. --clean-up removes what a killed run left; FILE
# replaces the settings below. It only reads the bucket. The runbook
# operations/postgresql-backup.md says how to run it and what a pass proves.
# Exit status: 0 passed, 1 judged as failed, 2 not completed.
set -euo pipefail
set +x
ulimit -c 0
umask 077

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo_url=https://github.com/sciexp/vanixiets
unlock=(with-root-key --alone)
needed=(git with-root-key age-plugin-yubikey)
dump_dir=/var/backup/postgresql-nightly
kanidm_version_file=/var/lib/kanidm-backup/version
kanidm_encrypted=/var/lib/kanidm-backup/copy.tar.age
rauthy_version_file=/var/lib/rauthy-main-backup/version
rauthy_encrypted=/var/lib/rauthy-main-backup/copy.tar.age
state=${XDG_STATE_HOME:-$HOME/.local/state}/postgresql-restore-drill
expected_dir=$state/expected
runs_dir=$state/runs
host=magnetite
quiet_window=yes
databases=(gitea gitea-mq matrix-synapse niks3 nixbot omnigent)
# The snapshot, restic check, the roles and six loads; 15 comparisons; two
# reads by Gitea; Kanidm's copy, its restore and three comparisons; Rauthy's
# copy, its key and its passkeys. A pass needs every one of them made, not only
# none failed.
judgements=34

mode=${1:-}
case $mode in
  '' | --clean-up) ;;
  --rehearsal) # shellcheck source=/dev/null
    source "$2" ;;
  *) echo "usage: drill.sh [--clean-up]" >&2; exit 2 ;;
esac

# macOS's own df, date, sed and mktemp first, whatever the caller's PATH holds.
caller_path=$PATH
git=$(command -v git) || true
PATH=/usr/bin:/bin:/usr/sbin:/sbin:$PATH

temporary=$(cd "${TMPDIR:-/tmp}" && pwd -P)
mkdir -p "$runs_dir" "$expected_dir"
log=$runs_dir/$(date -u +%Y%m%dT%H%M%SZ).log
work='' verdict='NOT COMPLETED' status=2 failures=0 passes=0 phase='preparing' credentials='never opened'

say() { printf '%s\n' "$*" | tee -a "$log" || true; }
stop() { say "STOPPED: $*"; exit 2; }
begin() { phase=$1; step_started=$SECONDS; say ""; say "== $1"; }
finish_step() { say "   ($((SECONDS - step_started)) s)"; }
zero_if() { if test "$@"; then echo 0; else echo 1; fi; }
judge() { # judge <0 when good> <text>
  if [[ $1 == 0 ]]; then say "pass  $2"; passes=$((passes + 1)); else say "FAIL  $2"; failures=$((failures + 1)); fi
}

# remove WORK: stops the scratch server, detaches the encrypted volume,
# deletes its image and the directory, in that order, then looks for remains.
remove() {
  local dir=$1 pid='' left=0 try
  if [[ -f $dir/v/pg/postmaster.pid ]]; then
    pid=$(head -n 1 "$dir/v/pg/postmaster.pid")
    # The number may be stale and belong to another process by now.
    if [[ $pid =~ ^[0-9]+$ && $(ps -ww -p "$pid" -o command= 2>/dev/null) == *"$dir/v/pg"* ]]; then
      kill -QUIT "$pid" 2>/dev/null || true
      for try in {1..50}; do kill -0 "$pid" 2>/dev/null || break; sleep 0.2; done
    else
      say "the scratch server's pid file is stale; no process was stopped"
    fi
  fi
  if mount | grep -qF " on $dir/v ("; then
    for try in 1 2 3; do
      hdiutil detach -quiet "$dir/v" 2>/dev/null && break
      sleep 1
    done
    ! mount | grep -qF " on $dir/v (" || hdiutil detach -quiet -force "$dir/v" 2>/dev/null || true
  fi
  # Never a recursive delete through a volume that is still attached.
  if ! mount | grep -qF " on $dir/v ("; then rm -rf "$dir"; fi
  if [[ $(ps -axww -o command=) == *"postgres -D $dir/v/pg"* ]]; then say "LEFT  a scratch server on $dir/v/pg"; left=1; fi
  if mount | grep -qF " on $dir/v ("; then say "LEFT  mounted volume $dir/v"; left=1; fi
  if hdiutil info | grep -qF "$dir/"; then say "LEFT  attached image of $dir"; left=1; fi
  if [[ -e $dir ]]; then say "LEFT  $dir"; left=1; fi
  [[ $left == 1 ]] || say "nothing left: no scratch server, no mounted volume, no attached image, no directory $dir"
  return "$left"
}

# shellcheck disable=SC2329 # the EXIT trap calls it
finish() {
  local code=$?
  trap '' HUP INT TERM PIPE
  set +e
  if [[ $verdict == 'NOT COMPLETED' ]]; then
    say ""
    say "stopped during: $phase (status $code)"
    say "credentials: $credentials"
    status=2
  fi
  if [[ -n $work ]]; then
    say ""
    say "== Clean-up"
    remove "$work" || { verdict="$verdict, BUT THE CLEAN-UP LEFT SOMETHING: run $here/drill.sh --clean-up"; status=2; }
  fi
  say ""
  [[ $mode != --rehearsal ]] || verdict="REHEARSAL, not the real copy: $verdict"
  say "RESULT: $verdict (${SECONDS} s in all; log: $log)"
  exit "$status"
}
trap finish EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

leftovers=()
for each in "$temporary"/pgdrill.*; do [[ ! -e $each ]] || leftovers+=("$each"); done
if [[ $mode == --clean-up ]]; then
  phase='removing leftovers' status=0 verdict='CLEAN'
  [[ ${#leftovers[@]} -gt 0 ]] || say "no leftovers"
  for each in "${leftovers[@]}"; do remove "$each" || { status=2 verdict='SOMETHING IS STILL LEFT'; }; done
  exit
fi

begin "Preparing (no key needed yet)"
[[ $(uname) == Darwin ]] || stop "this drill is written for macOS"
[[ ${#leftovers[@]} == 0 ]] || stop "an earlier run left ${leftovers[*]}, or one is still running; if none is running: $here/drill.sh --clean-up"
for each in "${needed[@]}"; do command -v "$each" >/dev/null || stop "$each is not on PATH"; done
nix=$(command -v nix-stock || command -v nix) || stop "nix is not on PATH"
if [[ $quiet_window == yes ]]; then
  now=$((10#$(date -u +%H) * 60 + 10#$(date -u +%M)))
  ((now < 140 || now > 175)) || stop "the nightly backup runs now (02:20 to 02:55 UTC); start again after 02:55 UTC"
fi
[[ $(df -g "$temporary" | awk 'NR == 2 { print $4 }') -ge 15 ]] || stop "less than 15 GB free"

newest() { find "$expected_dir" -name '20??-??-??.json' | sort | tail -n 1; }
age_days() { echo $((($(date -u +%s) - $(date -u -j -f %Y-%m-%d "$(basename "$1" .json)" +%s)) / 86400)); }
expected=$(newest)
if [[ -z $expected || $(age_days "$expected") -gt 5 ]]; then
  say "the recorded comparison values are missing or older than 5 days; reading last night's from magnetite"
  PATH=$caller_path "$here/expected.sh" "$expected_dir" 2>&1 | tee -a "$log" || stop "magnetite's comparison values could not be read"
  expected=$(newest)
fi
night=$(basename "$expected" .json)
say "comparison values: night of $night (UTC), the only thing here that came from magnetite"

work=$(mktemp -d "$temporary/pgdrill.XXXXXX")
mkdir "$work/v"
# The volume's key exists only in this shell's memory and in hdiutil's.
image_key=$(head -c 32 /dev/urandom | od -An -tx1 | tr -d ' \n')
printf %s "$image_key" | hdiutil create -quiet -size 12g -type SPARSE -fs APFS -volname pgdrill \
  -encryption AES-256 -stdinpass "$work/i.sparseimage"
printf %s "$image_key" | hdiutil attach -quiet -stdinpass -nobrowse -mountpoint "$work/v" "$work/i.sparseimage"
unset image_key
v=$work/v
mount | grep -qF " on $v (" || stop "the encrypted volume did not mount"
: >"$v/.metadata_never_index"
chmod 700 "$v"
mkdir "$v"/{tmp,cache,out,s,gitea,copy,copy/kanidm,copy/rauthy}
export TMPDIR=$v/tmp
tmutil isexcluded "$work" | grep -q Excluded || stop "Time Machine would back up $work"
say "scratch volume: encrypted, not indexed, not backed up: $v"

say "script: $("$git" -C "$here" describe --always --dirty --abbrev=12 --exclude="*" 2>/dev/null || echo "at no commit")"
# The signed release: what is evaluated below runs while the root key is at
# hand, and the encrypted values come from it. main holds commits that nobody
# has judged. The list of release keys is this checkout's, never the clone's.
"$git" clone -q --depth 1 --branch deploy "$repo_url" "$v/repo" || stop "the release, the branch deploy of $repo_url, could not be cloned"
"$nix" eval --accept-flake-config --raw "$(cd "$here/../.." && pwd -P)#lib.fleetConvergence" --apply 'c: c.allowedSignersText c.signers' \
  >"$v/out/signers" 2>>"$v/out/nix.err" || stop "the release keys could not be read from this checkout: $(tail -n 1 "$v/out/nix.err")"
"$git" -C "$v/repo" -c gpg.ssh.program=ssh-keygen -c gpg.ssh.allowedSignersFile="$v/out/signers" verify-commit HEAD 2>"$v/out/signature" ||
  stop "$("$git" -C "$v/repo" rev-parse --short=12 HEAD), the newest commit of deploy, is not signed by a release key this checkout knows, so it is no release"
say "repository: $repo_url at $("$git" -C "$v/repo" log -1 --format='%h, the release signed %cd' --abbrev=12 --date=format-local:'%Y-%m-%d %H:%M')"
module=$v/repo/modules/nixos/postgresql-backup.nix
endpoint=$(sed -n 's/^ *endpoint = "\(.*\)";$/\1/p' "$module")
bucket=$(sed -n 's/^ *bucket = "\(.*\)";$/\1/p' "$module")
[[ -n $endpoint && -n $bucket ]] || stop "the module no longer names the endpoint and the bucket on one line each"
key_file=$v/repo/vars/per-machine/$host/postgresql-backup-r2/env/secret
password_file=$v/repo/vars/per-machine/$host/postgresql-backup-restic/password/secret
[[ -f $key_file && -f $password_file ]] || stop "the repository does not hold the two encrypted values"
rauthy_keys=()
for each in "$v/repo/vars/per-machine/$host"/rauthy-main-encryption-*/*/secret; do [[ ! -f $each ]] || rauthy_keys+=("$each"); done
[[ ${#rauthy_keys[@]} -gt 0 ]] || stop "the repository does not hold Rauthy's encryption key"
# The two values, Kanidm's and Rauthy's encrypted copies and Rauthy's keys.
touches=$((4 + ${#rauthy_keys[@]}))

tool() { "$nix" build --no-link --print-out-paths --inputs-from "$v/repo" "nixpkgs#$1" 2>>"$v/out/nix.err" | head -n 1; }
restic=$(tool restic.out)/bin/restic
sops=$(tool sops.out)/bin/sops
age=$(tool age.out)/bin/age
curl=$(tool curl.bin)/bin/curl
python=$("$nix" build --no-link --print-out-paths --impure --expr "(builtins.getFlake \"git+file://$v/repo?shallow=1\")\
.inputs.nixpkgs.legacyPackages.\${builtins.currentSystem}.python3.withPackages (p: [ p.cryptography ])" 2>>"$v/out/nix.err")/bin/python3
gitea=$(tool gitea.out)/bin/gitea
pg=$(tool postgresql_16.out)/bin
for each in "$restic" "$sops" "$age" "$curl" "$python" "$gitea" "$pg/postgres"; do [[ -x $each ]] || stop "nixpkgs gave no $each"; done
say "from the repository's nixpkgs: $("$pg/postgres" --version), $("$restic" version | cut -d' ' -f1,2), $("$sops" --version --disable-version-check | head -n 1)"

export LC_ALL=en_US.UTF-8
"$pg/initdb" -D "$v/pg" -U postgres --auth=trust -E UTF8 --locale=en_US.UTF-8 --no-sync >"$v/out/initdb" 2>&1 || stop "initdb failed"
cat >>"$v/pg/postgresql.conf" <<CONF
listen_addresses = ''
unix_socket_directories = '$v/s'
unix_socket_permissions = 0700
fsync = off
synchronous_commit = off
full_page_writes = off
wal_level = minimal
max_wal_senders = 0
autovacuum = off
shared_buffers = 512MB
maintenance_work_mem = 512MB
max_wal_size = 4GB
CONF
"$pg/pg_ctl" -D "$v/pg" -l "$v/out/server" -w start >/dev/null || stop "the scratch server did not start"
psql() { "$pg/psql" -X -q -h "$v/s" -U postgres "$@"; }
say "scratch server: private socket only, listen_addresses is '$(psql -d postgres -Atc 'SHOW listen_addresses')'"
finish_step

begin "Unlocking and fetching from the bucket"
# Everything secret happens in this subshell. The values live in its
# variables, reach restic and curl through pipes, and end with it.
fetch() (
  set -euo pipefail
  unset "${!AWS_@}" "${!RESTIC_@}" "${!MINIO_@}"
  # The writer of the named pipe below must not outlive this subshell.
  writer=''
  trap '[[ -z $writer ]] || kill "$writer" 2>/dev/null || true' EXIT
  trap 'exit 129' HUP
  trap 'exit 130' INT
  trap 'exit 143' TERM
  # open_with_key COMMAND ARGS...: its output in the variable value.
  open_with_key() {
    local try
    for try in 1 2; do
      if value=$("${unlock[@]}" "$@"); then return 0; fi
      [[ $try == 1 && -t 0 ]] || return 1
      say "The decryption failed, which is known to happen on the first attempt. If the PIN was right, press Return to try once more; otherwise Ctrl-C."
      read -r
    done
  }
  open_value() { open_with_key "$sops" decrypt "$1"; }
  say "NOW: type the PIN when asked, then touch the key when it blinks. This happens $touches times, with a pause"
  say "     after the second; the PIN once, or more often if it is asked again. Nothing on screen asks for the touch."
  printf '\a'
  unlocking=$SECONDS
  open_value "$password_file" || { say "the repository password could not be opened"; exit 1; }
  password=$value
  open_value "$key_file" || { say "the bucket key could not be opened"; exit 1; }
  key_id='' key_secret=''
  while IFS='=' read -r name content; do
    case $name in
      AWS_ACCESS_KEY_ID) key_id=$content ;;
      AWS_SECRET_ACCESS_KEY) key_secret=$content ;;
    esac
  done < <(printf '%s\n' "$value")
  unset value
  [[ -n $password && -n $key_id && -n $key_secret ]] || { say "an opened value is empty"; exit 1; }

  # restic's S3 client rereads a credentials file for every request, so a pipe
  # cannot stand in for the file. The file therefore names a command, which
  # restic runs once and which reads the key from a named pipe: a pipe's bytes
  # stay in memory, and the date keeps the client from asking again.
  mkfifo "$v/tmp/key" || { say "the named pipe for the bucket key could not be made"; exit 1; }
  printf '[default]\ncredential_process = /bin/cat %s\n' "$v/tmp/key" >"$v/tmp/aws"
  repository() {
    local code=0
    # Never write the key to anything but a pipe.
    [[ -p $v/tmp/key ]] || { say "the bucket key's named pipe is missing"; exit 1; }
    printf '{"Version":1,"AccessKeyId":"%s","SecretAccessKey":"%s","Expiration":"2099-01-01T00:00:00Z"}' \
      "$key_id" "$key_secret" >"$v/tmp/key" &
    writer=$!
    RESTIC_PASSWORD_FILE=/dev/fd/8 AWS_SHARED_CREDENTIALS_FILE=$v/tmp/aws \
      "$restic" --no-lock --cache-dir "$v/cache" -o s3.bucket-lookup=path -o s3.region=auto \
      -r "s3:$endpoint/$bucket/$host" "$@" 8< <(printf %s "$password") || code=$?
    kill "$writer" 2>/dev/null || true
    wait "$writer" 2>/dev/null || true
    writer=''
    return "$code"
  }
  ask_bucket() {
    "$curl" -sS --max-time 60 --aws-sigv4 aws:amz:auto:s3 --config /dev/fd/9 "$@" \
      9< <(printf 'user = "%s:%s"\n' "$key_id" "$key_secret")
  }

  repository snapshots --host "$host" --json >"$v/out/snapshots.json" 2>"$v/out/snapshots.err" ||
    { say "the repository did not open: $(tail -n 1 "$v/out/snapshots.err")"; exit 1; }
  chosen=$("$python" -B "$here/tables.py" pick "$expected" "$v/out/snapshots.json" 2>&1) || { say "$chosen"; exit 1; }
  read -r snapshot taken missing count <<<"$chosen"
  say "snapshot ${snapshot:0:8} of $taken, one of $count"
  echo "$missing" >"$v/out/missing"

  # fetch_own SERVICE VERSION_FILE ENCRYPTED: the newest snapshot's encrypted
  # copy; fails when no snapshot holds one.
  fetch_own() {
    local found id at
    found=$("$python" -B "$here/tables.py" pick-path "$v/out/snapshots.json" "$2" 2>&1) ||
      { say "$1: $found; the key touches announced for it are not needed"; return 1; }
    read -r id at <<<"$found"
    repository restore "$id" --include "$2" --include "$3" --target "$v/$1" >"$v/out/$1.restore" 2>&1 ||
      { say "restic restore of the copy of $1 failed: $(tail -n 2 "$v/out/$1.restore")"; exit 1; }
    echo "$at" >"$v/out/$1.taken"
    say "$1's newest copy: snapshot ${id:0:8} of $at"
  }
  # decrypt_own SERVICE ENCRYPTED: into copy/SERVICE, on the encrypted volume.
  decrypt_own() {
    say "one touch to decrypt the copy of $1"
    # shellcheck disable=SC2016 # with-root-key sets the variable
    open_with_key bash -c 'exec "$1" -d -i "$SOPS_AGE_KEY_FILE" -o "$2" "$3"' _ \
      "$age" "$v/$1.tar" "$v/$1$2" || { say "the copy of $1 could not be decrypted"; exit 1; }
    tar -xf "$v/$1.tar" -C "$v/copy/$1" || { say "the decrypted copy of $1 could not be unpacked"; exit 1; }
  }
  fetch_own kanidm "$kanidm_version_file" "$kanidm_encrypted" && kanidm_there=yes || kanidm_there=no
  fetch_own rauthy "$rauthy_version_file" "$rauthy_encrypted" && rauthy_there=yes || rauthy_there=no
  printf '\a'
  [[ $kanidm_there == no ]] || decrypt_own kanidm "$kanidm_encrypted"
  if [[ $rauthy_there == yes ]]; then
    decrypt_own rauthy "$rauthy_encrypted"
    say "$((touches - 4)) more for Rauthy's encryption key"
    # One line for each key, `k<number> <key>`, as Rauthy names it in its database.
    rauthy_opened=''
    for each in "${rauthy_keys[@]}"; do
      open_value "$each" || { say "Rauthy's encryption key could not be opened"; exit 1; }
      number=${each#*/rauthy-main-encryption-}
      rauthy_opened+="k${number%%/*} $value"$'\n'
    done
    unset value
    # Here, because the key ends with this process.
    read -r _ name <"$v/rauthy$rauthy_version_file"
    "$python" -B "$here/tables.py" rauthy "$v/copy/rauthy/$name" < <(printf %s "$rauthy_opened") \
      >"$v/out/rauthy" 2>"$v/out/rauthy.err" || true
  fi
  say "everything is opened ($((SECONDS - unlocking)) s). You are done; the rest runs alone."

  at=$SECONDS
  if repository check --read-data >"$v/out/check" 2>&1; then echo 0; else echo 1; fi >"$v/out/check.status"
  say "restic check, reading every byte: $(tail -n 1 "$v/out/check") ($((SECONDS - at)) s)"
  at=$SECONDS
  repository restore "$snapshot" --target "$v/restore" >"$v/out/restore" 2>&1 || { say "restic restore failed: $(tail -n 2 "$v/out/restore")"; exit 1; }
  say "restored $(du -sm "$v/restore" | cut -f1) MB ($((SECONDS - at)) s)"

  # For information, not judged: two reads of the bucket itself.
  size=$(ask_bucket "$endpoint/$bucket/?list-type=2&max-keys=1000" | "$python" -B "$here/tables.py" bucket) || size='not readable'
  say "information: the bucket holds $size"
  answer=$(ask_bucket -o "$v/out/lifecycle" -w '%{http_code}' "$endpoint/$bucket/?lifecycle") || answer='no answer'
  say "information: asked for the bucket's expiry rules with this key: HTTP $answer$([[ $answer != 200 ]] || printf '; rules: %s' "$(grep -oE '<(ID|Days|Status)>[^<]*' "$v/out/lifecycle" | tr '\n' ' ' | tr -d '<')")"
)
credentials='forgotten; the process that held them has ended, and this one never had them'
# Not `fetch || ...`: bash ignores errexit in whatever stands left of ||.
set +e
fetch
fetched=$?
set -e
say "credentials forgotten: the process that held them has ended; they were never written to disk, an environment or a command line"
[[ $fetched == 0 ]] || stop "the copy could not be fetched"
finish_step

begin "Loading into the scratch server"
missing=$(<"$v/out/missing")
judge "$(zero_if "$missing" = -)" "the snapshot of $night is present and lists all seven files$([[ $missing == - ]] || echo ", except $missing")"
judge "$(<"$v/out/check.status")" "restic check --read-data"
files=$v/restore$dump_dir

if [[ -f $files/globals.sql ]]; then
  psql -v VERBOSITY=terse -d postgres -f "$files/globals.sql" >/dev/null 2>"$v/out/globals" || true
  # The one error named in advance: the scratch server's own superuser.
  others=$(grep -E 'ERROR|FATAL|PANIC' "$v/out/globals" | grep -vcE 'ERROR:  role "postgres" already exists$' || true)
  judge "$others" "roles load with no error but the expected 'role \"postgres\" already exists' ($others others)"
else
  judge 1 "roles: globals.sql is not in the copy"
fi
for db in "${databases[@]}"; do
  if [[ ! -f $files/$db.sql ]]; then judge 1 "$db: $db.sql is not in the copy"; continue; fi
  at=$SECONDS
  # sqlstate verbosity: a code and a line number, never a value from a row.
  if psql -v ON_ERROR_STOP=1 -v VERBOSITY=sqlstate -d postgres -f "$files/$db.sql" >/dev/null 2>"$v/out/load" &&
    ! grep -qE 'ERROR|FATAL|PANIC' "$v/out/load"; then
    judge 0 "$db loads without an error ($((SECONDS - at)) s)"
  else
    judge 1 "$db: $(grep -m 1 -oE '[0-9]+: (ERROR|FATAL|PANIC):.*' "$v/out/load" || echo 'the load ended early')"
  fi
done
finish_step

begin "Comparing with magnetite's dump files of $night"
if "$python" -B "$here/tables.py" restored "$v/s" "$pg/psql" >"$v/out/restored.json" 2>"$v/out/restored.err"; then
  "$python" -B "$here/tables.py" compare "$expected" "$v/out/restored.json" "$files" >"$v/out/compare" 2>"$v/out/compare.err" || true
  say "$(<"$v/out/compare")"
  wrong=$(grep -c '^FAIL' "$v/out/compare" || true)
  good=$(grep -c '^pass' "$v/out/compare" || true)
  failures=$((failures + wrong)) passes=$((passes + good))
  # Seven files, the roles, no extra database, six databases.
  [[ $((wrong + good)) == 15 ]] || judge 1 "the comparison made $((wrong + good)) of its 15 judgements"
else
  judge 1 "the restored tables could not be read"
fi
finish_step

begin "Gitea itself reads its restored database"
# A write is refused three times over: the role is read-only in this copy, and
# macOS's sandbox denies all network but the scratch server's socket and every
# file write outside the scratch volume.
if psql -v ON_ERROR_STOP=1 -v VERBOSITY=sqlstate -d postgres -c 'ALTER ROLE gitea SET default_transaction_read_only = on' 2>/dev/null &&
  people=$(psql -v VERBOSITY=sqlstate -d gitea -Atc 'SELECT count(*) FROM public."user" WHERE type = 0' 2>/dev/null); then
  cat >"$v/gitea/app.ini" <<INI
RUN_USER = $(id -un)
WORK_PATH = $v/gitea
[database]
DB_TYPE = postgres
HOST = $v/s
NAME = gitea
USER = gitea
SSL_MODE = disable
[repository]
ROOT = $v/gitea/repositories
[security]
INSTALL_LOCK = true
SECRET_KEY = scratch
INTERNAL_TOKEN = scratch
[oauth2]
ENABLED = false
[log]
MODE = console
LEVEL = Error
INI
  cat >"$v/gitea/sandbox" <<SANDBOX
(version 1)
(allow default)
(deny network*)
(allow network-outbound (literal "$v/s/.s.PGSQL.5432"))
(deny file-write*)
(allow file-write* (subpath "$v") (subpath "/dev"))
SANDBOX
  run_gitea() { (cd "$v/gitea" && HOME=$v/gitea /usr/bin/sandbox-exec -f "$v/gitea/sandbox" "$gitea" --config "$v/gitea/app.ini" "$@"); }
  if run_gitea doctor check --run check-db-consistency >"$v/out/doctor" 2>&1 && ! grep -qE '\[(E|C)\]|ERROR|FAIL' "$v/out/doctor"; then answer=0; else answer=1; fi
  judge "$answer" "gitea doctor opens the database, accepts its schema version and finishes its consistency check"
  notes=$(grep -c ' - \[W\]' "$v/out/doctor" || true)
  [[ $notes == 0 ]] || say "information: the consistency check has $notes remarks about old rows; the source has the same rows"
  if run_gitea admin user list >"$v/out/users" 2>/dev/null; then
    listed=$(awk 'seen && $1 ~ /^[0-9]+$/ { n++ } $1 == "ID" { seen = 1 } END { print n + 0 }' "$v/out/users")
  else
    listed=none
  fi
  [[ $people -gt 0 ]] || people='no account'
  judge "$(zero_if "$listed" = "$people")" "gitea lists $listed accounts, the database holds $people"
else
  judge 1 "gitea's database is not there to read"
fi
finish_step

begin "Kanidm restores its own copy"
# Kanidm restores only a backup of its own release series, so the copy's
# version file chooses the package. It gets no network, and no server starts.
cat >"$v/kanidm.sandbox" <<SANDBOX
(version 1)
(allow default)
(deny network*)
(deny file-write*)
(allow file-write* (subpath "$v") (subpath "/dev"))
SANDBOX
kanidm_taken=none
if [[ -f $v/out/kanidm.taken ]] && read -r version name <"$v/kanidm$kanidm_version_file" &&
  copy=$v/copy/kanidm/$name && gzip -t "$copy" 2>/dev/null; then
  kanidm_taken=$(<"$v/out/kanidm.taken")
  judge 0 "a snapshot holds a complete Kanidm backup, written by Kanidm $version; the newest is of $kanidm_taken"
  series=${version%.*}
  kanidmd=$(tool "kanidm_${series//./_}.out" || true)/bin/kanidmd
  if [[ -x $kanidmd ]]; then
    mkdir "$v/kanidm.db"
    cat >"$v/kanidm.toml" <<TOML
version = "2"
domain = "scratch.invalid"
origin = "https://scratch.invalid"
db_path = "$v/kanidm.db/kanidm.db"
tls_chain = "$v/unused"
tls_key = "$v/unused"
TOML
    run_kanidmd() { HOME=$v /usr/bin/sandbox-exec -f "$v/kanidm.sandbox" "$kanidmd" database "$1" -c "$v/kanidm.toml" "$2"; }
    run_kanidmd restore "$copy" >"$v/out/kanidmd.restore" 2>&1 || true
    # Not the exit status: kanidmd exits 0 when it cannot open the file.
    if grep -qF 'Restore Success!' "$v/out/kanidmd.restore"; then
      judge 0 "kanidmd $version restores it and says 'Restore Success!'"
      run_kanidmd backup "$v/out/again.json.gz" >"$v/out/kanidmd.backup" 2>&1 || true
      "$python" -B "$here/tables.py" kanidm "$copy" "$v/out/again.json.gz" >"$v/out/kanidm" 2>"$v/out/kanidm.err" || true
      say "$(<"$v/out/kanidm")"
      wrong=$(grep -c '^FAIL' "$v/out/kanidm" || true)
      good=$(grep -c '^pass' "$v/out/kanidm" || true)
      failures=$((failures + wrong)) passes=$((passes + good))
      [[ $((wrong + good)) == 3 ]] || judge 1 "the comparison of Kanidm's accounts made $((wrong + good)) of its 3 judgements"
    else
      judge 1 "kanidmd $version did not say 'Restore Success!'"
    fi
  else
    judge 1 "the repository's nixpkgs has no Kanidm $series, which alone restores this copy; see the runbook"
  fi
else
  judge 1 "no snapshot holds a complete Kanidm backup"
fi
finish_step

begin "Rauthy's copy and its key"
rauthy_taken=none
if [[ -f $v/out/rauthy ]]; then
  rauthy_taken=$(<"$v/out/rauthy.taken")
  say "$(<"$v/out/rauthy")"
  wrong=$(grep -c '^FAIL' "$v/out/rauthy" || true)
  good=$(grep -c '^pass' "$v/out/rauthy" || true)
  failures=$((failures + wrong)) passes=$((passes + good))
  [[ $((wrong + good)) == 3 ]] || judge 1 "the reading of Rauthy's copy made $((wrong + good)) of its 3 judgements"
else
  judge 1 "no snapshot holds a copy of Rauthy"
fi
finish_step

phase='done'
if [[ $failures == 0 && $passes != "$judgements" ]]; then
  verdict="FAILED: none failed, but only $passes of $judgements judgements were made" status=1
elif [[ $failures == 0 ]]; then
  verdict="PASSED: all six databases and the roles came back from the off-host copy of $night, Kanidm's accounts from that of $kanidm_taken, and Rauthy's copy of $rauthy_taken opens with its key" status=0
else
  verdict="FAILED: $failures judgements failed for the off-host copy of $night" status=1
fi
exit
