## ADDED Requirements

### Requirement: Designations for fleet convergence

The corpus SHALL provide one designation record for each term the `fleet-convergence` requirements introduce, recording the term, the phenomenon it denotes and whether that phenomenon is world-only, shared or machine-only, in addition to the records of the requirement `Grounded vocabulary for behavioral requirements`.

#### Scenario: The added designation records are read

- **WHEN** the designation records this requirement adds are read
- **THEN** they are the rows of this table

| Term | Sense | Phenomenon it denotes | Status |
|---|---|---|---|
| vetted commit | — | a merged commit at which the build service built every host's configuration under the required checks and the binary cache holds the result, and which the operator has released | shared |
| convergence | — | a host coming, by its own action, to run the configuration of the newest vetted commit it may take | shared |
| development hold | — | a person's mark on one host, set by a deploy through the deployer, asking that convergence leave the host alone until released or expired | shared |
| release | of a commit | the operator's act of admitting a merged commit that the build service built to the fleet: one signature, made with a steering key, on the commit that carries that commit's tree to the hosts | shared |
| release | of a hold | a requester's or the person steering's act of ending a development hold before it expires | shared |
| steering key | — | a key of a person's that a hardware security key holds and uses only after its PIN was entered, so that no session of any account can use it without that PIN; each use is also meant to take a touch of the security key | shared |
| observing host | — | a converging host whose host agent fetches, verifies and evaluates each vetted commit but takes none, because convergence is not yet enabled on it | shared |

#### Scenario: A term resolves to two phenomena

- **WHEN** a term in this table is found to denote two phenomena in the repository's vocabulary
- **THEN** it is split into two rows with senses, as the requirement `Grounded vocabulary for behavioral requirements` requires

### Requirement: A399 — The build service runs a push's effects only after every build of that push succeeded

It is true of nixbot at the locked revision, independent of what this fleet builds, that it runs the onPush effects of a push to `main` only after every build of that push succeeded.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: Mic92/nixbot `b0472661`, `docs/EFFECTS.md:50-67` and `nixbot/nixbot/after_build.py:36`, read 2026-11-28.

#### Scenario: Read at the source

- **WHEN** nixbot's effects documentation and `after_build.py` are read at `b0472661`
- **THEN** effects are scheduled from the after-build step only when no build of the push failed

#### Scenario: An effect runs for a failed or partial build

- **WHEN** an onPush effect runs for a push one of whose builds failed or had not finished
- **THEN** this assumption is void; `deploy-proposed` may name a commit whose configuration was not built, which the operator could then release, and the `fleet-convergence` requirement `Only vetted commits are converged to` loses its discharge until the effect's ordering is re-established

### Requirement: A400 — The binary cache holds every output of a build before that build's effects start

It is true of nixbot as patched in this fleet, independent of what any host does, that every output a build produced is in the binary cache before the push's effects start. This is inferred from the upload-local patch (`modules/nixos/nixbot.nix:251-269`), not read in nixbot's documentation.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Observed on the first advance-deploy runs

- **WHEN** `advance-deploy` first creates and twice moves `deploy-proposed`
- **THEN** every machine check's output of each of those builds is in `https://cache.scientistexperience.net` (`nix path-info --store`)

#### Scenario: A host finds a built path missing

- **WHEN** a host following `deploy` finds missing from the binary cache a path that the build of that commit produced
- **THEN** this assumption is void; convergence stops on that host rather than build, and the `fleet-convergence` requirement `A converging host comes to run the newest vetted commit by itself` loses its discharge until uploads precede effects again

### Requirement: A401 — comin verifies only the selected commit's signature and refuses a non-descending branch

It is true of comin at the locked revision that it verifies the signature of the commit it selects and of no other, against signers it reads once, when it starts; that its verifier tests neither the touch nor the PIN flag of such a signature; and that it refuses a followed branch that moved to a commit not descending from the last one it deployed.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: nlewo/comin v0.15.0 (`fdc631cb`), the locked revision since 2026-12-22. `internal/repository/repository.go:51-61` (the signers file is read when the repository is opened) and `:220-232` (only the selected head is verified), and `docs/design.md` (a non-descending branch), both files identical to `21ad96a`'s, where they were read on 2026-11-28 and 2026-12-21. `internal/repository/git.go:337-385`: `commitSignedBySSH` tries every listed key whose namespaces allow `git` and hands key and signature to the library without reading a flag. golang.org/x/crypto v0.45.0, which that revision locks, `ssh/keys.go:1036-1088`: `Verify` parses an `sk-ssh-ed25519@openssh.com` key, copies the signature's flags byte into the data whose signature it checks, and tests no bit of it. A signature without the touch flag is first refused in v0.52.0 (`ssh/keys.go:1123`); no version read, up to v0.54.0, tests the PIN flag. Read on 2026-12-22 and 2026-12-23.

#### Scenario: A security-key signature is verified

- **WHEN** the first release, signed with a steering key, becomes the head a converging or observing host follows
- **THEN** comin on that host selects it and logs it as signed by `release@vanixiets`

#### Scenario: Read at the source

- **WHEN** comin's design notes and repository code are read at v0.15.0, and golang.org/x/crypto's `ssh/keys.go` at v0.45.0
- **THEN** signature verification runs on the selected commit only, a non-descending branch head is refused, an SSH signature in namespace `git` is accepted from any key in the allowed-signers file, which comin reads once, when it starts, and no flag of a security-key signature is tested

#### Scenario: Observed in the runtime test

- **WHEN** `vmTests.x86_64-linux.fleet-convergence` ran on pyrite on 2026-12-22 with comin v0.15.0 and cases added for the purpose
- **THEN** a head signed by a signer that the running configuration had removed was accepted until comin restarted, and a head signed by a signer it had added was refused until then

#### Scenario: A comin update changes either rule

- **WHEN** a comin update verifies other commits, verifies none, accepts a non-descending head, reads its signers at another time, or begins to test a flag of a security-key signature
- **THEN** this assumption is void; the `fleet-convergence` requirements `Only vetted commits are converged to` and `A host never converges to an older commit than the one it runs` lose their discharge until the update is re-read, and a verifier that refuses a signature made without a touch removes the limit that `A merge alone changes no host` states

### Requirement: A402 — comin always activates on nix-darwin

It is true of comin at the locked revision, independent of what this fleet builds, that on nix-darwin it activates whatever the configured deployment operation: it runs `activate-user` when the new system has one, and then `activate`. For the operations `switch` and `boot` it first sets the system profile, which macOS starts from, to the new system.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: nlewo/comin v0.15.0 (`fdc631cb`), `internal/executor/utils.go:270-300` and `:337-362`, and `internal/profile/profile.go:118-128`, read 2026-12-23. At `21ad96a`, read 2026-11-28 (`internal/executor/utils.go:268-295,332-347`), comin ran `activate-user` unconditionally, so a system without one, as this fleet's Macs have, failed its deployment, and comin set only its own profile. On 2026-12-30 `darwinVmTests.aarch64-darwin.fleet-convergence` converged a macOS 26 guest at v0.15.0 to systems without `activate-user`, under the operation `test`, which left the system profile to the health check.

#### Scenario: Read at the source

- **WHEN** comin's executor and profile code are read at v0.15.0
- **THEN** the darwin path runs `activate` whatever the operation, runs `activate-user` only when that file exists, and sets `/nix/var/nix/profiles/system` before either for `switch` and `boot`

#### Scenario: comin honours boot or test on darwin

- **WHEN** a comin update honours `boot` or `test` on nix-darwin
- **THEN** this assumption is void, and the laptop apply mode of the `fleet-convergence` requirements must be re-decided for the nix-darwin hosts

### Requirement: A403 — No host closure depends on the commit hash

It is true of this fleet's configurations, as read in the repository, that no host's closure depends on the commit's hash: no configuration reads `self.rev`, `self.shortRev` or `self.lastModified`, and `system.configurationRevision` is unset.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Read in the repository

- **WHEN** `modules/` and `lib/` are searched for those reads
- **THEN** none is found, and the `fleetConvergence` obligation keeps `system.configurationRevision` null on every enrolled host

#### Scenario: Two commits with one tree evaluate differently

- **WHEN** two commits with the same tree evaluate a converging host to different toplevels
- **THEN** this assumption is void; the configuration nixbot built for a `main` commit is not the one its `deploy` commit evaluates to, and convergence stops for lack of a cached path until the dependency is removed

### Requirement: A404 — Darwin configurations are required checks before a commit lands

It is true of the merge gates, as configured, that the `darwin-<host>` machine checks are required, so a commit lands on `main` only after every darwin configuration built. This supersedes the delegated deployer's assumption that darwin builds are best effort.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Observed on 2026-11-25

- **WHEN** the required checks of the merge gates were read on 2026-11-25
- **THEN** the aarch64-darwin machine checks were among them

#### Scenario: The darwin checks become optional

- **WHEN** the darwin machine checks are no longer required for a commit to land
- **THEN** this assumption is void; a darwin host may follow a `deploy` commit whose configuration was not built, and its convergence stops on a missing path

### Requirement: A405 — Laptops are often unreachable

It is true of the fleet's laptops, independent of what this fleet builds, that they are often asleep, closed or away from any network for hours or days at a time. This reuses the delegated deployer's assumption.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: A laptop sleeps across merges

- **WHEN** rosegold is suspended across two merges and then woken
- **THEN** it converges once, to the newer vetted commit, once it is on mains power

#### Scenario: Laptops become always reachable

- **WHEN** every laptop is reachable whenever a vetted commit appears
- **THEN** this assumption no longer motivates pulling, and the choice of a pull loop for the laptops may be re-decided

### Requirement: A406 — A host's stock evaluation gives the drvPath nixbot's evaluation gave

It is true of the fleet's two evaluators, as regulated by `just nix eval-identity` at every `iets` bump, that a converging host's stock Nix evaluation of a `deploy` commit gives the drvPath nixbot's iets evaluation gave for its `Main:` commit.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: eval-identity passes

- **WHEN** `just nix eval-identity` runs at an `iets` bump
- **THEN** stock Nix and iets agree on every machine check and every host system's drvPath and `.drv` closure

#### Scenario: A host's system is missing although nixbot built it

- **WHEN** a host on `deploy` finds its system missing from the binary cache while nixbot's machine check for that commit succeeded
- **THEN** this assumption is void; convergence stops on that host until the evaluators agree again

### Requirement: A407 — The NixOS system derivation forbids substitution and the nix-darwin one does not

It is true of nixpkgs and nix-darwin at their locked revisions, independent of what this fleet builds, that the NixOS system derivation sets `allowSubstitutes = false`, so a host that may only substitute needs `always-allow-substitutes = true` to take it from the binary cache, and that the nix-darwin system derivation sets no such attribute.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: nixpkgs `bd5b7d01` `nixos/modules/system/activation/top-level.nix:62`; NixOS/nix `src/libstore/derivation/options.cc`; nix-darwin `c2c8034c`, read 2026-11-29.

#### Scenario: Read at the source

- **WHEN** the two system derivations are read at the locked revisions
- **THEN** the NixOS one forbids substitution and the nix-darwin one sets only `preferLocalBuild`

#### Scenario: A bump changes either derivation

- **WHEN** a nixpkgs or nix-darwin bump changes whether its system derivation may be substituted
- **THEN** this assumption is void, and the `always-allow-substitutes` rule of the `fleetConvergence` obligation must be re-read for that class

### Requirement: A408 — nixbot_queue_depth counts the builds pending or running

It is true of nixbot at the locked revision, independent of what this fleet builds, that its loopback metrics endpoint exports `nixbot_queue_depth` as the number of builds pending or running.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: Mic92/nixbot `nixbot/web/metrics.py`; the series read 0 on magnetite's `127.0.0.1:9180/metrics` on 2026-11-29.

#### Scenario: Read at the source and on magnetite

- **WHEN** nixbot's metrics module is read and magnetite's endpoint is queried
- **THEN** `nixbot_queue_depth` is exported and counts pending and running builds

#### Scenario: A bump renames or redefines the series

- **WHEN** a nixbot bump renames `nixbot_queue_depth` or changes what it counts
- **THEN** this assumption is void; magnetite's gate refuses on a missing series rather than read it as idle, and its rule must be re-read before magnetite converges again

### Requirement: A588 — comin's darwin activation lacks Full Disk Access

It is true of comin at the locked revision on macOS 26 with System Integrity Protection on, independent of what this fleet builds, that it runs as a root LaunchDaemon without Full Disk Access, and that an activation it runs (A402) cannot create a file under `/etc/pam.d`. It is believed that such an activation is denied every other write there too.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: nlewo/comin `21ad96a`, whose `nix/darwin-module.nix` is identical at v0.15.0, and nix-darwin `c2c8034c`, read 2026-12-03; `darwin-vm-tests` measurement M7; `darwinVmTests.aarch64-darwin.fleet-convergence`, 2026-12-30, in which comin's activation of a release with a new file there failed.

#### Scenario: Read at the source and in a clone

- **WHEN** comin's `nix/darwin-module.nix:32-57`, nix-darwin's `modules/system/etc.nix:94-130` and `modules/security/pam.nix:74-104`, and M7 are read
- **THEN**:
  - comin runs as `launchd.daemons.comin`, with no user, so as root;
  - in a Tart clone of macOS 26.6.2, a first nix-darwin activation run as root by a LaunchDaemon (the Tart guest agent) stops at `ln: failed to create symbolic link '/etc/pam.d/sudo_local': Operation not permitted`, tccd denying that daemon `kTCCServiceSystemPolicyAllFiles`, while the same activation through sshd with `sudo` completes;
  - activation relinks `/etc/static` and leaves an entry alone when `/etc/<path>` already links to `/etc/static/<path>`, so once `sudo_local` is nix-darwin's link a change to its content needs no write under `/etc/pam.d`, and a later activation by the daemon completes;
  - the writes that remain are a new entry under `/etc/pam.d`, a removed one (disabling `sudo_local`), a `sudo_local` that is not nix-darwin's link (for instance replaced by a macOS update), and the pam script's `sed -i` on `/etc/pam.d/sudo` in its deprecated-option and disable paths;
  - other protected paths are not yet observed: M7 exercised neither `/etc/shells`, `chsh` nor account creation by `dscl`.

#### Scenario: comin activates a change under /etc/pam.d

- **WHEN** comin activates, on an enrolled Mac, a configuration that creates, replaces or removes an entry under `/etc/pam.d`, or edits `/etc/pam.d/sudo`
- **THEN**:
  - the activation stops at that write after its earlier steps have applied, the health check rejects the release, since comin records its deployment as failed, and the watcher returns the host at once with one rejected line (`fleet-convergence-interface`: `The watcher is armed before every convergence and confirmed only by a passing health check`, `The watcher takes one local verdict, from root, for the id it watches`);
  - the operator activates that change through `sudo`: a PPPC Full Disk Access payload installs only through MDM, which the fleet does not run, and a grant made in System Settings would name comin's store path, which changes with each update.

#### Scenario: A Mac is enrolled

- **WHEN** an existing Mac, set up by an operator's activation and so holding nix-darwin's `/etc/pam.d/sudo_local` link, is enrolled with comin
- **THEN** this assumption does not block it; the operator activates it once through `sudo` at enrolment, and its exposure is a later change under `/etc/pam.d`

#### Scenario: comin's activation is not denied

- **WHEN** a Mac enrolled with comin activates through comin a configuration that creates, replaces or removes an entry under `/etc/pam.d`, and the activation exits 0
- **THEN** this assumption is void, and the operator activation it calls for at enrolment and for `/etc/pam.d` changes is dropped

### Requirement: A593 — A host's secrets at a commit open with the machine key that commit names for it

It is believed of this repository's secret files, and of sops-nix as the fleet's hosts run it, that every secret a host's configuration carries at a commit on `main` is encrypted to a public key that `sops/machines/<host>/key.json` lists at that commit, and that sops-nix on the host recovers it with any identity in the host's machine key file whose public half is that key, whatever else the file holds.
A requirement relying on this assumption SHALL name it.

**Evidence**: read and observed on 2026-12-21. clan-core `0bf280e5`, `nixosModules/clanCore/vars/secret/sops/default.nix`: a host's secret vars become sops-nix secrets, and `sops.age.keyFile` defaults to `/var/lib/sops-nix/key.txt` where the host has a stored machine key; pyrite's evaluates to that path. In the reference copies of Mic92/sops-nix at `d797e27` (`pkgs/sops-install-secrets/main.go:1408-1437`) and getsops/sops at `00fce188a` (`age/keysource.go:420-486,547`), neither the fleet's locked revision, sops-nix hands sops the key file as `SOPS_AGE_KEY_FILE` and sops loads every identity it holds. The `secret-custody-interface` requirement `The correspondence check compares machine anchors with clan machine keys` keeps `.sops.yaml`'s machine anchors equal to `key.json`.

**Gated since 2026-12-22**: the `secret-custody-interface` requirement `The correspondence check compares each vars file's recipients with its reading machine's key` fails the merge gate when a secret file under `vars/` that a machine reads lists no key of that machine's `key.json`. Until then that half of this assumption was observed and not gated.

**Reconciliation**: until 2026-12-21 this number stated that every push deploy uploads a host's push-only secrets from the commit its deploy record attributes to that deploy. The operator decided on that day that no deploy uploads anything to a host, which makes that statement false of the deployer and ends the rule that rested on it; the number now carries the belief the machine-key rule rests on.

#### Scenario: Observed in the tree

- **WHEN** the secret files that name each deploy target as a reader (a `machines/<host>` link beside the file) are read at `main` `93d714d19afc`
- **THEN** every one lists the public key of that target's `key.json` among its recipients: 8 files for argentum, 17 for cinnabar, 75 for magnetite, 37 for pyrite and 7 for rosegold

#### Scenario: A secret is encrypted to a key its commit does not name

- **WHEN** a secret that a host's configuration carries at a commit is found encrypted to no public key that `sops/machines/<host>/key.json` lists at that commit
- **THEN** this assumption is void for that host; the gate's comparison passes on a host that cannot recover that secret, and the `fleet-convergence` requirement `A host does not converge to a commit that names a machine key it does not hold` loses its discharge for that host until the file is encrypted to the named key

#### Scenario: sops-nix does not use the identity the gate found

- **WHEN** sops-nix on a converging host takes its identities from somewhere other than the key file the gate reads, or uses only the first identity that file holds
- **THEN** this assumption is void; a host passes the gate's comparison on an identity sops-nix does not decrypt with, and that requirement loses its discharge until the comparison is re-read against sops-nix

### Requirement: A731 — A steering key signs only with its security key's PIN

It is believed of the operator's security keys that a steering key signs only after its security key's PIN was entered, because it was made with user verification required, and that its private half cannot be read out. A touch is asked for by the program that requests a signature; the security key is not known to demand one.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: the option `flake.users.<account>.meta.steeringKeys` (`modules/home/users/lib.nix`) gives the command the keys are made with, resident on a security key with user verification required. A session's note of 2026-12-02 records both of the operator's steering keys as made so, on the YubiKeys with serials 32720546, kept at stibnite, and 32720759, kept at pyrite, the two that also hold the root keys; that note is a summary, not command output, and the operator's to correct. Neither property shows in a public half, so nothing in the repository can check it. When a steering key releases a hold, the fleet deployer's sshd checks user verification on every use (`verify-required` on the key's line, `modules/lib/fleet-deployer.nix`). When it signs a release, the verifying side tests neither flag (A401), so there the PIN rests on the security key alone and the touch on the program that asks for the signature. Whether the security keys refuse to sign without the PIN, and whether they sign without a touch, has not been tried on them. Read 2026-12-21, restated 2026-12-23.

#### Scenario: Observed at the first release

- **WHEN** the operator starts the release command and gives a wrong PIN, and starts it again and withholds the touch
- **THEN** neither run produces a signature; the second shows that the release command asks for a touch, not that the security key demands one

#### Scenario: Tried on each security key

- **WHEN** the operator, once per security key, asks a steering key for a signature with the correct PIN through a program told to require no touch, and once with a wrong PIN
- **THEN** the wrong PIN gives no signature, and the other result records whether that security key signs without a touch; a signature made so confirms the stated limit and voids nothing

#### Scenario: A signature without the person

- **WHEN** a release signature is found that was made without the PIN, or a steering key's private half is found outside its security key
- **THEN** this assumption is void; the `fleet-convergence` requirement `A merge alone changes no host` loses its discharge until that key is removed from the signers and replaced
