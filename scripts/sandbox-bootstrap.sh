#!/usr/bin/env bash
# The install command of .agents/environment.json and of the Makefile's
# `sandbox-bootstrap` target, run before Nix exists and needing no Makefile:
# installs the pinned Nix with scripts/bootstrap/install-nix.sh when there is
# none, puts the default Nix profile on an Antigravity PATH line, and runs
# the sandbox-setup app from main, which does everything else, naming this
# checkout in SANDBOX_CLONE for its dev shell warm-up. On Antigravity, whose
# agent reads this checkout's GEMINI.md before every turn, it then writes
# that git-ignored file when setup activated no profile and removes it when
# setup did. Exits with the first failing step's status; the caller's
# `|| true` keeps the platform's install from failing. The
# `claude-sandbox-setup-script` check shellchecks this file, holds its
# /etc/environment step and `nix run` command, and runs it with
# ANTIGRAVITY_BIN naming a fixture for /opt/antigravity/bin.
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
log_dir=$HOME/.local/state/sandbox-bootstrap
log=/dev/null
if mkdir -p "$log_dir"; then
  log=$log_dir/install.log
fi
etc_environment=${ETC_ENVIRONMENT:-/etc/environment}
daemon=/nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh
antigravity=${ANTIGRAVITY_BIN:-/opt/antigravity/bin}
# shellcheck source=/dev/null
. "$root/modules/apps/sandbox-setup-notice.sh"

# errexit does not apply in here: this runs as the non-final part of an `||` list in a pipeline, so each step that must stop the run needs `|| return`.
bootstrap() {
  if ! command -v nix >/dev/null 2>&1 && [ ! -e "$daemon" ]; then
    "$BASH" "$root/scripts/bootstrap/install-nix.sh" || return
  fi

  # Puts nix on an agent command's PATH even when sandbox-setup fails before
  # its own /etc/environment rewrite, whose result this step leaves in a form
  # that rewrite accepts.
  if awk "/^PATH=[\"']?\/opt\/antigravity\/bin:/ && !/\/nix\/var\/nix\/profiles\/default\/bin/ { found = 1 } END { exit !found }" "$etc_environment" 2>/dev/null; then
    if ! sudo -n true 2>/dev/null; then
      echo "sandbox-bootstrap: cannot write $etc_environment without sudo"
    elif ! sudo -n sed -i --follow-symlinks -E "/\/nix\/var\/nix\/profiles\/default\/bin/!s|^(PATH=[\"']?/opt/antigravity/bin:)|\1/nix/var/nix/profiles/default/bin:|" "$etc_environment"; then
      echo "sandbox-bootstrap: could not add /nix/var/nix/profiles/default/bin to $etc_environment"
    fi
  fi

  if [ -r "$daemon" ]; then
    # The profile script is not written for nounset.
    set +u
    # shellcheck source=/dev/null
    . "$daemon"
    set -u
  fi

  export SANDBOX_CLONE=$root
  nix --extra-experimental-features 'nix-command flakes' run \
    --option substituters 'https://cache.nixos.org https://cache.scientistexperience.net?priority=45' \
    --option trusted-public-keys 'cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY= cache.scientistexperience.net-1:N9ZeWasooJLXEwaN+rd4MMyBuGpAtcUAXrEUPBT5cXI=' \
    --option accept-flake-config false \
    'git+https://github.com/cameronraysmith/vanixiets?ref=main&shallow=1#sandbox-setup'
}

lines=$(notice_lines "$log_dir/setup.log")
run_bytes=$(notice_bytes "$log_dir/run.log")
install_bytes=$(notice_bytes "$log")
status=0
bootstrap </dev/null 2>&1 | tee -a "$log" || status=${PIPESTATUS[0]}

# With no marker the setup app never ran or stopped early, and its error is
# in this script's own log rather than in run.log.
if [ -d "$antigravity" ]; then
  marker=$(notice_marker "$log_dir/setup.log" "$lines")
  if [ -n "$marker" ]; then
    error=$(notice_error "$log_dir/run.log" "$run_bytes")
  else
    error=$(notice_error "$log" "$install_bytes")
  fi
  rule_notice "$root/GEMINI.md" "$marker" "$(notice_kind "$HOME")" "$error" "$log_dir" ||
    echo "sandbox-bootstrap: could not write $root/GEMINI.md"
fi
exit "$status"
