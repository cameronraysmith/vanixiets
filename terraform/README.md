# terraform

`terraform.tfstate` and `terraform.tfstate.backup` are OpenTofu's state, encrypted. Their newest version on `main` is the only true one.

`just terraform plan` and `just terraform apply` run `terraform-from-main` (`pkgs/by-name/terraform-from-main`). It takes itself, the configuration (`modules/terranix/`) and the state from `origin/main`, not from the working copy, so a change has to land before it can be planned.
The one exception is the install of a new machine during an apply: clan builds that machine from the working copy, unfinished edits included.

- `apply` carries out the last plan, and only while `main` is still the commit that the plan was made from.
- After an apply, also one that failed halfway, the state is a signed commit on a branch `terraform-state-<serial>-<commit>` of this checkout. Nothing runs again until it is on `main`: with the older state, OpenTofu would make again what exists.
- That refusal only knows the applies of one account on one machine. From another one, the older state would be taken, so all applies happen on the same one.
- Everything else that OpenTofu writes lies in `~/.local/state/terraform-from-main` (under `$XDG_STATE_HOME`, if set). The state and the plan in it are encrypted, and an apply that succeeds removes them.

`manifests/workspace-manifest.json` and `manifests/workspace-manifest.yaml` are generated from the CUE workspace manifest, which is the source of truth, and are git-ignored.
