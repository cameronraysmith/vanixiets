set working-directory := '..'

import 'common.just'

[default]
[private]
list:
    @just --list terraform

# Run terraform via terranix flake app (init + apply, arguments not supported)
run:
    rm -f terraform/.terraform.lock.hcl
    {{ nix_cmd }} run .#terraform

# Link terraform/config.tf.json to the configuration rendered from the current tree, then initialize
init:
    rm -f terraform/.terraform.lock.hcl
    {{ nix_cmd }} run .#terraform.init -- -input=false

# Save terraform plan for review (writes terraform/tfplan)
plan *ARGS: init
    {{ nix_cmd }} run .#terraform.terraform -- plan -out=tfplan {{ ARGS }}

# Apply a saved terraform plan (reads terraform/tfplan)
apply *ARGS: init
    {{ nix_cmd }} run .#terraform.terraform -- apply tfplan {{ ARGS }}

# Run terraform destroy
destroy *ARGS: init
    {{ nix_cmd }} run .#terraform.terraform -- destroy {{ ARGS }}
