set working-directory := '..'

import 'common.just'

[default]
[private]
list:
    @just --list terraform

[doc('Run terraform via the terranix flake app (init + apply, arguments not supported); deletes terraform/.terraform.lock.hcl first, so tofu init records the providers nix bundles instead of checking them against a lock file written for other provider versions')]
run:
    rm -f terraform/.terraform.lock.hcl
    {{ nix_cmd }} run .#terraform

[doc('Link terraform/config.tf.json to the configuration rendered from the current tree, then initialize; deletes terraform/.terraform.lock.hcl first, so tofu init records the providers nix bundles instead of checking them against a lock file written for other provider versions')]
init:
    rm -f terraform/.terraform.lock.hcl
    {{ nix_cmd }} run .#terraform.init -- -input=false

# Save terraform plan for review (writes terraform/tfplan)
plan *ARGS: init
    {{ nix_cmd }} run .#terraform.terraform -- plan -out=tfplan {{ ARGS }}

# Apply a saved terraform plan (reads terraform/tfplan)
apply *ARGS: init
    {{ nix_cmd }} run .#terraform.terraform -- apply tfplan {{ ARGS }}
    rm -f terraform/tfplan
    @echo "Applied. Commit the encrypted state: terraform/terraform.tfstate and terraform/terraform.tfstate.backup"

# Run terraform destroy
destroy *ARGS: init
    {{ nix_cmd }} run .#terraform.terraform -- destroy {{ ARGS }}
