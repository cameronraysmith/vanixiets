set working-directory := '..'

import 'common.just'

[default]
[private]
list:
    @just --list cluster

# pkgs/by-name/cluster-test holds the program of both recipes.
[doc('Run a cluster test (local, from-git, from-git-cilium, from-git-stream) on the computer one sits at, a Mac or Linux with kvm; shows the cases as they pass, keeps the whole output under logs/cluster/; --again runs a test that has passed')]
[positional-arguments]
test cluster *FLAGS:
    @{{ nix_stock }} run --no-warn-dirty .#cluster-test -- test "$@"

[doc("Start a cluster test's machines, leave them running until Ctrl-C, and print how to reach kubectl, a shell on the server and the database's page")]
[positional-arguments]
up cluster:
    @{{ nix_stock }} run --no-warn-dirty .#cluster-test -- up "$@"
