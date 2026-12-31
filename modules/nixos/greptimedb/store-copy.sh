# greptimedb-store-copy make | restore | forget | status
#
# Backs up the stopped store before an upgrade, so that a rollback can restore
# the data. The ZFS dataset holds the write-ahead log and the table catalog; the
# S3 bucket holds the data files and the table manifests. Restoring only one of
# them leaves references to missing tables or files, so both are always backed
# up and restored together.
#
#   make     creates the snapshot <dataset>@store-copy and copies <root>/ to
#            <root>-copy/ with server-side copies, so no data passes through the
#            host. After an interruption, run it again.
#   restore  restores both. Data written since the backup is lost.
#   forget   deletes the snapshot and the copy in the bucket.
#   status   prints the object count, size and newest object of both prefixes.
#
# `make` finally records the object count in a user property of the snapshot.
# Without that property the backup is incomplete and `restore` refuses it.
#
# modules/nixos/greptimedb.nix prepends the variables dataset, endpoint, bucket,
# root, region and credentials. credentials is the EnvironmentFile of
# greptimedb.service; its S3 key needs list, read, write and delete permission.
: "${dataset:?is empty}" "${bucket:?is empty}"
: "${root:?is empty; the storage prefix would be the whole bucket}"
snapshot=$dataset@store-copy
note=vanixiets:store-copy-objects
store=r2:$bucket/$root
copy=$store-copy

die() {
  echo "greptimedb-store-copy: $*" >&2
  exit 1
}

usage="usage: greptimedb-store-copy make | restore | forget | status"
[ "$#" -eq 1 ] || die "$usage"
[ "$(id -u)" -eq 0 ] || die "must be run as root to read the S3 credentials"

# shellcheck disable=SC1090
. "$credentials"
export RCLONE_CONFIG=/dev/null
export RCLONE_CONFIG_R2_TYPE=s3 RCLONE_CONFIG_R2_PROVIDER=Cloudflare RCLONE_CONFIG_R2_NO_CHECK_BUCKET=true
export RCLONE_CONFIG_R2_ENDPOINT=$endpoint RCLONE_CONFIG_R2_REGION=$region
export RCLONE_CONFIG_R2_ACCESS_KEY_ID=$GREPTIMEDB_STANDALONE__STORAGE__ACCESS_KEY_ID
export RCLONE_CONFIG_R2_SECRET_ACCESS_KEY=$GREPTIMEDB_STANDALONE__STORAGE__SECRET_ACCESS_KEY

objects() {
  rclone size --json "$1" | jq -er .count
}

exists() {
  zfs list -H -t snapshot -o name "$snapshot" >/dev/null 2>&1
}

noted() {
  zfs get -H -o value "$note" "$snapshot"
}

refuse_running() {
  local state
  state=$(systemctl show -P ActiveState greptimedb.service)
  case $state in
    inactive | failed) ;;
    *) die "greptimedb.service is $state; $1" ;;
  esac
}

# systemd's invocation ID, which changes with every start of the store.
# Starting greptimedb-schema.service also starts the store.
last_start() {
  systemctl show -P InvocationID greptimedb.service
}

# Compare by checksum, not only by size: the store overwrites a table's
# _last_checkpoint, often with content of the same size.
mirror() {
  rclone sync "$1" "$2" --checksum --transfers 32 --checkers 32 --stats-one-line --stats 10s &&
    rclone check "$1" "$2" --checksum --checkers 32
}

report() {
  local listed
  listed=$(rclone lsf --recursive --files-only --use-server-modtime --format tp --separator ' ' "$1")
  if [ -z "$listed" ]; then
    echo "$1: no objects"
  else
    echo "$1: $(rclone size --json "$1" | jq -r '"\(.count) objects, \(.bytes) bytes"'), newest $(sort <<<"$listed" | tail -n 1)"
  fi
}

case $1 in
  make)
    refuse_running "stop it first"
    run=$(last_start)
    if exists; then
      [ "$(noted)" = - ] || die "$snapshot belongs to a complete backup; run restore or forget first"
      echo "found an incomplete backup; recreating the snapshot and resuming the copy"
      zfs destroy "$snapshot"
    elif [ "$(objects "$copy")" -ne 0 ]; then
      die "$copy holds objects and $snapshot does not exist; nothing was changed"
    fi
    count=$(objects "$store")
    [ "$count" -gt 0 ] || die "$store holds no objects; nothing was changed"
    zfs snapshot "$snapshot"
    mirror "$store" "$copy"
    refuse_running "it was started during the copy; stop it and run this again"
    [ "$(last_start)" = "$run" ] ||
      die "greptimedb.service ran during the copy; run this again"
    [ "$(objects "$copy")" -eq "$count" ] || die "$copy does not hold the $count objects of $store; run this again"
    zfs set "$note=$count" "$snapshot"
    echo "copied $count objects in $SECONDS s"
    ;;
  restore)
    refuse_running "stop it first"
    run=$(last_start)
    exists || die "$snapshot does not exist; nothing was changed"
    # zfs rollback fails if the dataset has a newer snapshot or bookmark, so
    # check before modifying the bucket.
    newest=$(zfs list -H -d 1 -t snapshot,bookmark -o name -s createtxg "$dataset" | tail -n 1)
    [ "$newest" = "$snapshot" ] ||
      die "$newest is newer than $snapshot and blocks the rollback; delete it first. Nothing was changed by this run"
    count=$(noted)
    [ "$count" != - ] || die "the backup is incomplete; nothing was changed"
    held=$(objects "$copy")
    [ "$held" -eq "$count" ] || die "$copy holds $held objects, expected $count; nothing was changed"
    again="keep the store stopped and run this again; until it succeeds, the bucket and the dataset are inconsistent"
    mirrored=true
    mirror "$copy" "$store" || mirrored=false
    refuse_running "it was started during the restore. Stop it, $again"
    [ "$(last_start)" = "$run" ] || die "greptimedb.service ran during the restore; $again"
    [ "$mirrored" = true ] || die "restoring $store failed; $again"
    zfs rollback "$snapshot" || die "the bucket was restored, but the rollback of $dataset failed; $again"
    echo "restored $count objects and rolled back to $snapshot in $SECONDS s"
    ;;
  forget)
    # Delete the bucket copy first: `make` refuses to run if objects remain
    # without a snapshot.
    [ "$(objects "$copy")" -eq 0 ] || rclone purge "$copy" --checkers 32
    if exists; then
      zfs destroy "$snapshot"
    fi
    report "$copy"
    ;;
  status)
    report "$store"
    report "$copy"
    if exists; then
      count=$(noted)
      if [ "$count" = - ]; then
        echo "$snapshot: incomplete backup"
      else
        echo "$snapshot: $count objects recorded"
      fi
    else
      echo "$snapshot does not exist"
    fi
    ;;
  *) die "$usage" ;;
esac
