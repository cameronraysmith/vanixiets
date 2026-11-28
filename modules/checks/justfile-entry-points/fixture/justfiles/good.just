set working-directory := '..'

import 'common.just'

[private]
[default]
list:
  @just --list good

build:
  {{nix_cmd}} build .#vanixiets-docs
