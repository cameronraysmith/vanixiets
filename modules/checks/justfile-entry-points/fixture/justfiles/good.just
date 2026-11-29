set working-directory := '..'

import 'common.just'

[default]
[private]
list:
    @just --list good

build:
    {{ nix_cmd }} build .#vanixiets-docs
