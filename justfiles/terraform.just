set working-directory := '..'

import 'common.just'

[default]
[private]
list:
    @just --list terraform

[doc("Plan the cloud resources with the program, the configuration and the state on origin's main, never from the working copy, and keep the plan for `apply`")]
[positional-arguments]
plan *ARGS:
    {{ nix_cmd }} run ".?rev=$(git rev-parse origin/main)#terraform" -- "$(git rev-parse origin/main)" plan "$@"

[doc("Carry out the last plan, while main is still the commit it was made from; leaves the new state as a commit on a branch, and nothing runs again until that is on main")]
[positional-arguments]
apply *ARGS:
    {{ nix_cmd }} run ".?rev=$(git rev-parse origin/main)#terraform" -- "$(git rev-parse origin/main)" apply "$@"

[doc("List the resources in the state on origin's main")]
state:
    {{ nix_cmd }} run ".?rev=$(git rev-parse origin/main)#terraform" -- "$(git rev-parse origin/main)" state
