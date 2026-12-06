#!/bin/sh
# Sent with `ssh … sh -s <remote-setup.sh`. Runs the repository's own
# sandbox-setup from main for the claude-sandbox profile, the published
# profile nearest the node profile, as root (directly or through sudo), and
# prints its marker line, which carries the select and realise timings.
set -eu
for f in /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh /nix/var/nix/profiles/default/etc/profile.d/nix.sh; do
  # shellcheck disable=SC1090
  [ -r "$f" ] && . "$f" && break
done
run() {
  if [ "$(id -u)" -eq 0 ]; then "$@"; else sudo -n env "PATH=$PATH" "$@"; fi
}
run env SANDBOX_PROFILE=claude-sandbox nix run \
  --option substituters 'https://cache.nixos.org https://cache.scientistexperience.net?priority=45' \
  --option trusted-public-keys 'cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY= cache.scientistexperience.net-1:N9ZeWasooJLXEwaN+rd4MMyBuGpAtcUAXrEUPBT5cXI=' \
  --option accept-flake-config false \
  'git+https://github.com/cameronraysmith/vanixiets?ref=main&shallow=1#sandbox-setup'
run tail -n 1 /var/log/claude-sandbox-bootstrap/setup.log
run du -sh /nix/store
