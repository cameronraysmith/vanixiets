# shellcheck shell=bash
row bootstrap-installed bootstrap any
stub nix
stub direnv
run

row bootstrap-fresh-darwin bootstrap linux
platform Darwin arm64
stub mktemp '-d *' 0 @mktemp
stub curl '*-o *' 0 @installer
fixture profile
run

row bootstrap-install-nix-fails bootstrap linux
platform Linux x86_64
fixture systemd
stub mktemp '-d *' 0 @mktemp
stub curl '*' 22 ''
stub sleep
run
