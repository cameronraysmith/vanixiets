# The dev shell warm-up, which sandbox-setup.sh starts after its marker.
# sandbox-setup.nix defines the profile's L, H and W (its dev shells) above
# this text.

# In the clone, in a session of its own: each dev shell as the person's first
# `direnv allow` would evaluate it, its hook included, then the archive
# nix-direnv runs after that evaluation, so that entry fetches nothing.
# The flags are the ones .envrc and nix-direnv pass, so the evaluation cache
# entry this fills is the one direnv looks up; --no-write-lock-file because
# setup writes into the clone only through the dev shell's hook. Appends one
# line to $2 with each part's status and seconds.
# shellcheck disable=SC2329 # warm_dev_shells runs it through `declare -f`.
warm_up_job() {
  local clone=$1 log=$2 shell t rc line
  shift 2
  line="$(date -u +%FT%TZ) clone=$clone"
  if ! cd "$clone"; then
    echo "$line cd=failed" >>"$log"
    return
  fi
  line="$line head=$(git rev-parse --short=12 HEAD 2>/dev/null || echo none) nix=$(nix --version 2>/dev/null | awk '{print $NF}')"
  for shell in "$@"; do
    t=$(date +%s)
    timeout -k 30 600 nix --extra-experimental-features 'nix-command flakes' develop \
      --accept-flake-config --no-write-lock-file ".#$shell" --command true
    rc=$?
    line="$line develop.$shell=$rc/$(($(date +%s) - t))s"
  done
  t=$(date +%s)
  timeout -k 30 900 nix --extra-experimental-features 'nix-command flakes' flake archive \
    --accept-flake-config --no-write-lock-file
  rc=$?
  echo "$line archive=$rc/$(($(date +%s) - t))s" >>"$log"
}

# Starts warm_up_job detached and returns at once, starting nothing without a
# clone or a dev shell. nix resolves in the order put_profiles_on_path writes
# into the person's PATH, so the evaluation cache it fills is in the format
# the nix of his `direnv allow` reads.
warm_dev_shells() {
  local clone=$1
  shift
  [ -n "$clone" ] && [ "$#" -gt 0 ] || return 0
  PATH=$H/.nix-profile/bin:/nix/var/nix/profiles/default/bin:$PATH \
    setsid -f "$BASH" -c "$(declare -f warm_up_job); warm_up_job \"\$@\"" warm-up "$clone" "$L/warm-up.log" "$@" \
    </dev/null >>"$L/devshell.log" 2>&1
  return 0
}
