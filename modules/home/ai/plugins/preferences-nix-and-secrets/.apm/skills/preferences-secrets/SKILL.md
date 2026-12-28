---
name: preferences-secrets
description: Secrets management practices for handling API keys, credentials, and sensitive configuration. Load when working with secrets, sops-nix, or credential storage.
---

# Secrets management

## Where a secret lives

- A secret that a team, local development or CI needs is encrypted with sops and committed, by default in `vars/shared.yaml`.
- A secret that exists for one deployment environment only, or must not be in version control, lives in the platform's own store (GitHub Actions, Cloudflare Workers).
- Where a platform needs a value that sops holds, upload it from the sops file, so that the file stays the source:

  ```bash
  sops exec-env vars/shared.yaml 'printf %s "$API_TOKEN" | wrangler secret put API_TOKEN --env production'
  ```

- Non-sensitive settings stay in plain configuration, such as `vars` in `wrangler.jsonc`.
- On NixOS, nix-darwin and home-manager, use sops-nix.
  Secrets are decrypted at activation, never during evaluation; pass services the `config.sops.secrets.<name>.path`, not the value.

With sops-nix's home-manager defaults on a Mac, home-manager secrets live on a RAM disk under the account's `DARWIN_USER_TEMP_DIR` (`secrets.d`, linked from `~/.config/sops-nix/secrets`), which a restart erases.
Where a system LaunchDaemon recreates these secrets at boot and each activation restarts the user's LaunchAgent, a dangling link there means neither has run since the restart.

## Who can decrypt

- Use age keys; GPG only where a team already has it or a hardware token requires it.
- Keep one `.sops.yaml` with a rule per path, not one file per environment.
- Give each path only the keys that need it, and every path an admin recovery key that is kept offline:

  ```yaml
  creation_rules:
    - path_regex: users/<user>/.*\.yaml$
      key_groups:
        - age: [*admin, *user]
    - path_regex: hosts/<host>/.*\.yaml$
      key_groups:
        - age: [*admin, *user, *host]
    - path_regex: vars/production/.*\.yaml$
      key_groups:
        - age: [*admin, *ci, *deployer]
  ```

- A host's key is derived from its SSH host key (`ssh-to-age`, `sops.age.sshKeyPaths`); users and CI get a dedicated age key, not one derived from SSH.
- One shared development key is acceptable for one to three people.
  Beyond that, each developer has a key, and the secret values are replaced at the change, because the shared key can still read the old ones.
- Private keys are passed on and kept in a password manager, never in chat, mail, unencrypted cloud storage or git.
- Beside each key in `.sops.yaml`, a comment says what it is for, where the private half is stored and when it is due for rotation.

## Working with the files

- Run a program with secrets through `sops exec-env <file> '<command>'` rather than exporting them to a plaintext file.
- Set a value with `sops set --value-stdin`, which reads a JSON-encoded value, not as an argument, which other processes and the shell history can see.
  Build the JSON from a file, never from an `echo` of the value: `jq -Rs 'rtrimstr("\n")' <file> | sops set --value-stdin vars/shared.yaml '["NAME"]'`.
- After a change of recipients, every encrypted file has to be updated, wherever it lies.
  The steps below rest on this `updatekeys` recipe, which finds the files by their content, stops when it finds none, and reads each one again:

  ```make
  updatekeys:
      #!/usr/bin/env bash
      set -euo pipefail
      mapfile -d '' files < <(git grep -lz --untracked --no-recurse-submodules 'ENC\[AES256_GCM,' -- ':!*.md')
      [ "${#files[@]}" -gt 0 ] || { echo "no encrypted file found" >&2; exit 1; }
      for file in "${files[@]}"; do sops updatekeys -y "$file"; sops decrypt "$file" >/dev/null; done
      echo "${#files[@]} files updated and still readable"
  ```

- A pre-commit check refuses a staged `.env` file, and a staged file without sops metadata where only secrets belong; public values that share the directory are exempted by path.
  In a Nix repository, package it with `pkgs.writeShellApplication`, name its programs in `runtimeInputs`, and add it to the hooks the flake declares, so that it is linted and every checkout gets it.

## CI keys

A Nix CI service that runs effects gets their secrets from its own per-repository secrets file; see `preferences-nix-ci-cd-integration`, `references/nixbot-configuration.md`.

Where GitHub Actions workflows need secrets, give them one age key instead of one Actions secret per value:

- The private key is the secret `CI_AGE_KEY`, passed to sops as `SOPS_AGE_KEY`.
- Use a separate key for each repository.
- Scope it to a GitHub environment for deployments, with approval for production, and pass it only to the job that deploys, not to the one that builds.
- OIDC to the cloud provider avoids the long-lived credential, at the price of setting up the provider's side.

**Replacing the CI key**, in this order, so that no step leaves the workflows without a key that works:

1. Generate the new key outside the checkout, in a file only you can read; add its public key to `.sops.yaml` beside the old one, re-encrypt every file (`just updatekeys`), and push.
2. Store the private key in the password manager and in the GitHub Actions secret, in every environment that has one, delete the file, and see a workflow run decrypt with it.
   Both keys read at this point, so have the run print the public key it uses and compare it: `printf '%s\n' "$SOPS_AGE_KEY" | age-keygen -y`.
3. Remove the old public key from `.sops.yaml`, re-encrypt, give every file a new data key (`sops rotate -i <file>`), and push.
   `sops updatekeys` changes who can unwrap a file's data key but keeps the data key itself, so whoever held the old key could take it from an earlier revision and read values entered later.
4. Only now enter new values for the secrets: whoever held the old key can still decrypt every earlier revision of the files.

The key is replaced only when the values are.
Taking a person's or a machine's access away without a successor is steps 3 and 4.
If it may have leaked, go through the four steps without a pause; a value entered before step 3 can still be read with the old key.

## Rotation

- Choose the interval for each key from what it opens, how many people and machines hold it, and whether a leak would be noticed, and record it beside the key.
- Whatever the interval, rotate when somebody who held the key leaves, when access to the repository or its CI changes, when CI logs were exposed, and when a compromise is suspected.
- Replacing any other age key follows the same order as the CI key: the new one works before the old one is removed, then the data keys, then every value the old key could read.
- After a compromise, also check the logs of the services those values open.
