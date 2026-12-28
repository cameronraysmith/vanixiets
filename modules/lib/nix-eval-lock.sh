# shellcheck shell=bash
# Body of the host-evaluation-lock wrapper around nix-eval-jobs. The Nix side
# (modules/lib/nix-eval-lock.nix) prepends `lock_file`, `evaluator`,
# `oom_score_adj` and lock-holder.sh's describe_holder.
#
# One evaluation runs per host at a time. The wrapper takes an exclusive
# flock(2) on lock_file, waiting (and reporting the holder every 30 s) while
# another evaluation holds it. The wrapper then raises its own oom_score_adj
# to `oom_score_adj` and execs the real evaluator with the lock descriptor
# still open. The lock therefore lives exactly as long as the evaluator and
# any worker it forks, and the kernel drops it when they exit, however they
# exit.
#
# Two inodes, because flock(1) takes the lock in its own process: /proc/locks
# records that process's pid, and once a short-lived flock(1) exits the kernel
# hides the entry (fs/locks.c locks_show skips owners whose pid is gone). The
# queue lock (lock_file) is therefore taken through a descriptor this shell
# keeps, so waiting can be reported every 30 s, and the owner lock
# (lock_file.owner) is taken by `flock --no-fork`, which execs the evaluator in
# the process that locked it. Only a holder of the queue lock ever takes the
# owner lock, so it never waits, and its /proc/locks entry carries the live
# evaluator's pid.
#
# Both locks are taken on read-only descriptors. flock(2) needs no write
# access, and nixbot runs its evaluator in a bubblewrap sandbox that sees the
# lock files only through a read-only bind mount. A flock is on the inode, so
# it is shared across mount and PID namespaces.
#
# The holder is named from /proc/locks (lock-holder.sh). From inside a PID
# namespace it may not be visible; the waiting line then says so instead of
# naming it.

owner_file=$lock_file.owner
report_interval=30
conflict=75

for file in "$lock_file" "$owner_file"; do
  if [ ! -r "$file" ]; then
    echo "nix-eval-jobs: the host evaluation lock $file is missing or unreadable; refusing to run an unserialised evaluation" >&2
    exit 1
  fi
done
exec {lock_fd}<"$lock_file"

status=0
flock -n -E "$conflict" "$lock_fd" || status=$?
while [ "$status" -ne 0 ]; do
  [ "$status" -eq "$conflict" ] || exit "$status"
  if holder=$(describe_holder "$owner_file"); then
    echo "nix-eval-jobs: waiting for the host evaluation lock held by $holder; evaluations on this host run one at a time to avoid exhausting memory" >&2
  else
    echo "nix-eval-jobs: waiting for the host evaluation lock held by another evaluation on this host (its process is not visible from here); evaluations on this host run one at a time to avoid exhausting memory" >&2
  fi
  status=0
  flock -w "$report_interval" -E "$conflict" "$lock_fd" || status=$?
done

# The evaluator is the kernel's first victim when the host runs out of memory:
# the alternatives it otherwise picks (nix-daemon connection workers, the CI
# daemon, the desktop) are worse to lose. nix-eval-jobs >= 2.35.3 requeues an
# OOM-killed worker and retries it alone. iets, magnetite's evaluator for
# nixbot (CAM-111), fails the whole evaluation instead, so there headroom is
# kept by CAM-111 design D9's capacity decisions, and reverting nixbot to the
# stock evaluator is the safety valve. Raising the value needs no privilege.
# Hosts without the interface (darwin) skip it.
if [ -e /proc/self/oom_score_adj ]; then
  echo "$oom_score_adj" >/proc/self/oom_score_adj
fi

exec flock --no-fork "$owner_file" "$evaluator" "$@"
