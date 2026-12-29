# shellcheck shell=bash
nix_there() {
  stub nix '--version' 0 'nix (Nix) 2.35.4'
  stub mktemp '-d *' 0 @mktemp
}

row bootstrap-installed bootstrap any
nix_there
stub direnv
run

row bootstrap-installs-direnv bootstrap any
nix_there
run

row bootstrap-no-installer bootstrap linux
platform Linux riscv64
stub mktemp '-d *' 0 @mktemp
run
