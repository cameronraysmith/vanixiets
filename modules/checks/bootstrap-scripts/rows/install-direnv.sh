# shellcheck shell=bash
row install-direnv-present install-direnv any
stub direnv
stub nix
run

row install-direnv-installs install-direnv linux
fixture profile
run

row install-direnv-install-fails install-direnv linux
fixture profile
rule nix 'profile install *' 1
run

row install-direnv-no-daemon-profile install-direnv linux
stub nix
run
