## MODIFIED Requirements

### Requirement: The `.#darwin` app refuses activation without the host's machine key

Before invoking `nh darwin switch`, the `.#darwin` app SHALL, for a hostname whose `sops/secrets/<host>-age.key/secret` exists in the flake it was built from, compare `age-keygen -y /var/lib/sops-nix/key.txt` with `sops/machines/<host>/key.json`, accepting a second identity only after a recorded post-quantum key, and on a missing file or a mismatch SHALL exit non-zero before activation, naming the host's install command.
It SHALL print at most public keys, never the private key.

#### Scenario: Dry run
- **WHEN** the app runs with `--dry` and the key is missing or differs
- **THEN** it prints the same message and continues to `nh darwin switch --dry`

#### Scenario: Host without a machine key
- **WHEN** the hostname has no `sops/secrets/<host>-age.key/secret`, as for blackphos
- **THEN** the app skips the comparison and does not read `/var/lib/sops-nix/key.txt`

#### Scenario: Key file missing on a host with a machine key
- **WHEN** `just host darwin argentum` runs on argentum and `/var/lib/sops-nix/key.txt` does not exist
- **THEN** the app exits non-zero before `nh` runs and the message names `just host update-ask argentum` and `with-root-key clan vars upload argentum --directory "$dir"`, and does not name the fleet deployer

#### Scenario: Key file missing on stibnite
- **WHEN** `just activate` runs on stibnite and `/var/lib/sops-nix/key.txt` does not exist
- **THEN** the app exits non-zero before `nh` runs and the message names `with-root-key clan vars upload stibnite --directory "$dir"`

#### Scenario: Matching key
- **WHEN** the public key of `/var/lib/sops-nix/key.txt` equals `sops/machines/<host>/key.json`
- **THEN** the app proceeds to `nh darwin switch`

#### Scenario: The earlier identity follows the recorded one
- **WHEN** `/var/lib/sops-nix/key.txt` holds the recorded post-quantum identity followed by one other identity
- **THEN** the app proceeds to `nh darwin switch`

#### Scenario: Another identity comes first
- **WHEN** `/var/lib/sops-nix/key.txt` holds another identity before the recorded one, holds three identities, or holds two while the recorded key is not post-quantum
- **THEN** the app exits non-zero before `nh` runs
