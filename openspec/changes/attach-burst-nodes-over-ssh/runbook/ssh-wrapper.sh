#!/bin/sh
# Installed as $T/bin/ssh for the measurement only. Drops every -F its caller
# passes (herdr passes its own generated file, which includes ~/.ssh/config)
# and runs the real ssh with the measurement's file instead, so no identity,
# known-hosts file or option of the person's own configuration takes part.
# Exports HOME as the measurement's home so a ProxyCommand the devbox CLI
# wrote finds the devbox login kept there.
set -eu
: "${BURST_SSH_CONFIG:?BURST_SSH_CONFIG names the measurement ssh_config}"
: "${BURST_REAL_SSH:?BURST_REAL_SSH names the real ssh binary}"
: "${BURST_HOME:?BURST_HOME names the measurement home}"
n=$#
while [ "$n" -gt 0 ]; do
  if [ "$1" = -F ]; then
    shift 2
    n=$((n - 2))
    continue
  fi
  set -- "$@" "$1"
  shift
  n=$((n - 1))
done
HOME=$BURST_HOME
export HOME
exec "$BURST_REAL_SSH" -F "$BURST_SSH_CONFIG" "$@"
