# shellcheck shell=bash
nix_ok() {
  stub nix '--version' 0 'nix (Nix) 2.35.4'
  stub nix 'eval --raw --impure --expr builtins.currentSystem' 0 'x86_64-linux'
}

row verify-nix-absent verify any
run

row verify-version-fails verify any
stub nix '--version' 4 ''
run

row verify-flakes-disabled verify any
nix_ok
stub nix 'flake --help' 1 ''
run

row verify-flake-invalid-direnv-absent verify any
nix_ok
stub nix 'flake metadata .' 1 ''
run

row verify-devshell-missing-tools verify any
nix_ok
stub direnv
stub nix 'develop *' 1 ''
run

row verify-ci-eval-fails verify any
nix_ok
stub direnv
setenv CI=1
stub nix 'eval --accept-flake-config *' 1 ''
run

row verify-passes-no-nix-conf verify linux
nix_ok
stub direnv
run

row verify-passes-ci-with-nix-conf verify linux
nix_ok
stub direnv
setenv CI=true
fixture nixconf
fixture customconf
run
