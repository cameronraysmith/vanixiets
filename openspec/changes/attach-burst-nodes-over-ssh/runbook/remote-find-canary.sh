#!/bin/sh
# Unpacked to /tmp/burst/remote-find-canary.sh and run with the canary on
# standard input, so the canary is in no argument list. Searches the root
# file system only (-xdev keeps /proc, /sys, /dev and tmpfs out) and prints
# each file holding the canary. The canary is copied to a tmpfs file first,
# because xargs starts grep more than once and only the first could read
# standard input.
set -eu
c=/dev/shm/burst-canary
umask 077
cat >"$c"
s=sudo
[ "$(id -u)" -eq 0 ] && s=
$s find / -xdev -type f -print0 2>/dev/null | $s xargs -0 grep -lFf "$c" 2>/dev/null || true
if [ -n "${BURST_ENV_CHECK:-}" ]; then
  if env | grep -qFf "$c"; then echo "canary in environment: yes"; else echo "canary in environment: no"; fi
fi
rm -f "$c"
