#!/usr/bin/env bash
# Verifies the Nix, flakes and direnv installation and this flake.
# Runs on a host that may have no Nix and no make yet, under the system
# bash, which is 3.2 on macOS. Reads CI: when set, the devShell is only
# evaluated rather than entered.
set -euo pipefail

cd "$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"

printf "\nVerifying installation...\n\n"
printf "Checking nix installation: "
if command -v nix >/dev/null 2>&1; then
  printf "● nix found at %s\n" "$(command -v nix)"
  nix --version
else
  printf "⊘ nix not found\n"
  printf "Run 'make install-nix' to install nix\n"
  exit 1
fi

printf "\nChecking nix flakes support: "
case " $(nix config show experimental-features 2>/dev/null || true) " in
  *" flakes "*) printf "● flakes enabled\n" ;;
  *)
    printf "⊘ flakes not enabled\n"
    exit 1
    ;;
esac

printf "\nChecking direnv installation: "
if command -v direnv >/dev/null 2>&1; then
  printf "● direnv found\n"
else
  printf "⚠️  direnv not found (optional but recommended)\n"
  printf "Run 'make install-direnv' to install\n"
fi

printf "\nChecking flake validity: "
if nix flake metadata . >/dev/null 2>&1; then
  printf "● flake is valid\n"
else
  printf "⊘ flake has errors\n"
  exit 1
fi

printf "\nChecking devShell: "
if [ -n "${CI:-}" ]; then
  if nix eval --accept-flake-config ".#devShells.$(nix eval --raw --impure --expr builtins.currentSystem).default" --apply 'x: "ok"' >/dev/null 2>&1; then
    printf "● devShell evaluates (build verified by checks-devshells job)\n"
  else
    printf "⊘ devShell evaluation failed\n"
    exit 1
  fi
else
  if nix develop --accept-flake-config --command bash -c 'command -v age-keygen && command -v ssh-to-age && command -v sops && command -v just' >/dev/null 2>&1; then
    printf "● age-keygen, ssh-to-age, sops, just available\n"
  else
    printf "⊘ some tools missing from devShell\n"
    exit 1
  fi
fi

printf "\n/etc/nix/nix.conf:\n"
printf "==================\n"
cat /etc/nix/nix.conf 2>/dev/null || printf "(file not found)\n"
printf "==================\n"
if [ -f /etc/nix/nix.custom.conf ]; then
  printf "\n/etc/nix/nix.custom.conf:\n"
  printf "==================\n"
  cat /etc/nix/nix.custom.conf
  printf "==================\n"
fi
printf "\n● All verification checks passed!\n\n"
