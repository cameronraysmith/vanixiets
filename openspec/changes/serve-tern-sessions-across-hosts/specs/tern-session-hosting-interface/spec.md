## ADDED Requirements

### Requirement: Trust boundary of the Tern session-hosting interface

These properties SHALL be read as guaranteeing only what the repository evaluates and builds and what the install recipe does on a host.

**Trust boundary**: they do not guarantee what Tern's binary does once run, including its self-update, what it contacts with the relay off, and what it accepts before authenticating (A702); that an archive matching the recorded hash is what Stencil meant to ship (A701); that the binary at the profile link is the one the install recipe put there, since root and every Nix trusted user can replace it; that a classical mesh link resists record-now-decrypt-later (A706, A707); or that a viewer's host is free of hostile software.

#### Scenario: A guarantee is claimed end to end

- **WHEN** a document or report states that Tern sessions are confidential from Stencil or from a future quantum adversary on every path
- **THEN** it contradicts this boundary and is corrected

### Requirement: The Tern package is pinned and supplied by hand

`packages.x86_64-linux.stencil-tern` SHALL be a `requireFile` with `pname` `stencil-tern`, version 0.9.44 and main program `tern`, holding the archive and hash the scenario below names; the package SHALL be null on every other system, `aarch64-darwin` included, and SHALL keep the macOS archive's hash as data only.

#### Scenario: The Linux pin is evaluated

- **WHEN** `packages.x86_64-linux.stencil-tern` is evaluated
- **THEN** its `pname` is `stencil-tern`, its version `0.9.44`, and its source `Tern-0.9.44-linux-x86_64.tar.gz` with hash `sha256-4cxeL33med8l0cQVXZxkFBKBw6egJwjQ+5zBh8noKEc=`
- Witness: `nix eval` of `.pname`, `.version` and the source's `outputHash`

#### Scenario: No darwin derivation exists

- **WHEN** `packages.aarch64-darwin` is evaluated
- **THEN** it holds no `stencil-tern` derivation, and the macOS archive `Tern-0.9.44-macos-arm64.zip` with sha256 `40b1f19bcc99c85bcf8cdc8508529ce6e2e1742a10c71405af6dda5944e005b9` is recorded as data in the Linux package's `passthru`
- Witness: `nix eval .#packages.aarch64-darwin --apply 'p: p ? stencil-tern'` giving `false`

### Requirement: No Tern download address is committed

No file of the repository SHALL hold a Tern build id or a Tern download address; the package's `requireFile` message SHALL name the archive and `nix-store --add-fixed sha256` only.

#### Scenario: A download address is committed

- **WHEN** a file of the repository holds a Tern build id or a download address that names one
- **THEN** the change is rejected before publishing
- Witness: `rg 'stencil\.so/(builds/tern|d/tern)/[A-Za-z0-9]'` over the tree printing nothing

### Requirement: Tern has no per-package check

`stencil-tern` SHALL be on the exclusion list of `modules/checks/packages.nix` with the reason that it is a closed-beta binary from a hand-added archive, so no `package-stencil-tern` check exists on any system.

#### Scenario: The checks are listed

- **WHEN** the check names of `x86_64-linux` and `aarch64-darwin` are evaluated
- **THEN** neither holds `package-stencil-tern`
- Witness: `nix eval .#checks.<system> --apply 'c: c ? package-stencil-tern'` giving `false` on both systems

### Requirement: The host records name each host's Tern roles

`flake.lib.tern.hosts` SHALL hold one record per host taking part, `{ viewer : bool; sessionHost : null | { fingerprint : null | string }; }`, keyed by name and not requiring a `flake.fleet.hosts` entry: pyrite `{ viewer = true; sessionHost.fingerprint = null; }` and stibnite `{ viewer = true; sessionHost = null; }`, and no record for magnetite until magnetite is enabled.
A fingerprint SHALL be recorded only from the host's console or a pinned SSH session.

#### Scenario: The records are read

- **WHEN** `nix eval --json .#lib.tern.hosts` runs
- **THEN** it prints exactly these two records
- Witness: `nix eval --json .#lib.tern.hosts`

### Requirement: The viewer aspect publishes Tern's paths read-only

The Tern home aspect SHALL expose read-only `vanixiets.tern.configDir`, `stateDir`, `cacheDir` and `carlyDir`: on darwin `~/Library/Application Support/Tern` for configuration, state and Carly (`carly/`) and `~/Library/Caches/Tern` for the cache; on Linux `$XDG_CONFIG_HOME/tern` and `$XDG_STATE_HOME/tern`, with `cacheDir` and `carlyDir` null until observed.
These names SHALL not change without notice to the work that reads them.

**Relies on**: A709.

#### Scenario: The paths are read on both platforms

- **WHEN** the four options are evaluated in stibnite's and pyrite's homes
- **THEN** they hold the values above and an attempt to set one fails evaluation
- Witness: `nix eval` of each option in `darwinConfigurations.stibnite` and `nixosConfigurations.pyrite` home configurations

### Requirement: Tern's settings are a managed file

The aspect SHALL declare `managedConfigs.tern` with `format = "json"` and `target = "<configDir>/settings.json"`, so the file is a real file rewritten at each activation as the declared settings plus the `appOwned` paths, never a store link.

**Relies on**: A704.

#### Scenario: A target becomes a symlink

- **WHEN** a `home.file` entry names the same target
- **THEN** evaluation fails or the entry is disabled through `replacesHomeFile`, so the target stays a real file

### Requirement: A viewer's declared Tern settings are exactly the chosen keys

On a viewer, the declared settings of `managedConfigs.tern` SHALL be exactly the key paths and values the scenario below lists, `font_size` defaulting to 15 and overridable per host through `vanixiets.tern.fontSize`, and SHALL declare neither `notifications` nor `notification_filters`.

#### Scenario: The declared viewer settings are rendered

- **WHEN** the declared settings of `managedConfigs.tern` are evaluated for stibnite's home
- **THEN** they are exactly `theme = "System"`, `tabs = "Vertical"`, `prompt_style = "starship"`, `prompt_parts.palette = "catppuccin"`, `prompt_parts.layout.left = ["dir", "vcs", "go_version", "node_version", "virtualenv", "rust_version", "command_execution_time", "background_jobs", "direnv", "vi_mode", "context", "kubecontext"]`, `prompt_parts.layout.right = []`, `git.diff_wrap = true`, `git.path_tree = true`, `carly.model = "@default"`, `agents.notify_turn_finished = true` and `font_size = 15`
- Witness: `nix eval --json` of `managedConfigs.tern.settings` in stibnite's home compared with this literal

### Requirement: Two pane widths are left to Tern

The `appOwned` paths of `managedConfigs.tern` SHALL be exactly `file_tree.width` and `git.inspector_width`, on every host that takes the aspect.

#### Scenario: The kept paths are rendered

- **WHEN** `managedConfigs.tern.appOwned` is evaluated for stibnite's and pyrite's homes
- **THEN** it is `["file_tree.width", "git.inspector_width"]` on both
- Witness: `nix eval --json` of `.appOwned` in both homes

### Requirement: A decided session account declares fish as Tern's shell

On a session host whose session account is decided, which in this change is pyrite alone, the declared settings of that account's `managedConfigs.tern` SHALL hold `shell = "fish"`, alongside the viewer keys where that host is also a viewer and alone where it is not; no viewer that is not a session host SHALL declare `shell`, and the account's login shell is left unchanged.

#### Scenario: pyrite's settings are rendered

- **WHEN** the declared settings of `managedConfigs.tern` are evaluated for pyrite's home
- **THEN** they are the viewer keys plus `shell = "fish"`
- Witness: `nix eval --json` of `managedConfigs.tern.settings` in pyrite's home

#### Scenario: stibnite's settings are rendered

- **WHEN** the same is evaluated for stibnite's home
- **THEN** it holds no `shell` key

### Requirement: The aspect delivers nothing to a home with no viewer record

The Tern home aspect SHALL take `osConfig ? null`, and SHALL deliver no Tern settings and no plugin links to a home whose host has no record in `flake.lib.tern.hosts`, whose record has `viewer = false`, or whose `osConfig` is null, as in a standalone home; it SHALL declare `shell` only where the record has a `sessionHost`.

#### Scenario: The aspect is evaluated with stub host records

- **WHEN** the home module is evaluated with a stub `osConfig` for a viewer with a session host, a viewer without one, a record with `viewer = false`, a host with no record, and a null `osConfig`
- **THEN** the first gets the viewer keys plus `shell = "fish"`, the second the viewer keys alone, and the other three no `managedConfigs.tern` entry, and the two widths are `appOwned` wherever the entry exists
- Witness: `checks.x86_64-linux.tern`

### Requirement: No host's package list holds Tern

A fleet obligation `ternInNoPackageList`, judged in every NixOS and darwin host's machine check, SHALL fail with its own message naming the host and the list when that host's declared `environment.systemPackages`, any `users.users.<name>.packages` or an integrated home's `home.packages` holds a package whose `pname` is `stencil-tern`; it judges those lists only, not closures, and SHALL force no derivation a machine check does not already force.

**Reason**: judging by `pname` recognises an overridden or wrapped copy too.

#### Scenario: Each guarded list is mutated

- **WHEN** the judge is fed literal host data, one mutant per list for a NixOS and for a darwin host, each with a `stencil-tern` package in `environment.systemPackages`, in `users.users.<name>.packages`, or in an integrated home's `home.packages`
- **THEN** each mutant is caught: the judge's output for it carries that obligation's message for that host and list, and the check fails if any mutant is not caught or the unmutated data raises a message
- Witness: `checks.x86_64-linux.tern`

#### Scenario: The obligation's evaluation cost is compared

- **WHEN** the machine checks' evaluation is compared before and after the obligation alone is added, with a baseline taken once the viewer aspect is in place
- **THEN** no derivation is forced after that was not forced before

### Requirement: The install recipe carries no Tern input

The `tern-install` package SHALL name Tern only by attribute, evaluated when it runs, so that its derivation has no input derived from the Tern package or its source.

#### Scenario: The package is put in the recipe's runtime inputs

- **WHEN** a mutant of `tern-install` carries the Tern package in its runtime inputs
- **THEN** the mutant is caught: the judge's output for it carries that guard's message, and the check fails otherwise
- Witness: `checks.x86_64-linux.tern`

### Requirement: The install recipe realises Tern on one host alone behind a profile link

`just host tern-install <host> <archive>` SHALL refuse a darwin host, local or remote; for a NixOS host it SHALL check the archive's hash before contacting the host, and as root on that host add the archive with `nix-store --add-fixed sha256`, realise the pinned `stencil-tern` with `--builders ''`, and point the root-owned profile `/nix/var/nix/profiles/tern` at it; it SHALL push nothing to any binary cache and copy the archive to no other host.

#### Scenario: A darwin host is named

- **WHEN** the recipe runs for stibnite or any other darwin host
- **THEN** it exits non-zero saying it installs on NixOS hosts only, having changed nothing

#### Scenario: The archive does not match

- **WHEN** the archive's hash differs from the pinned one
- **THEN** the recipe exits non-zero naming both hashes and contacts no host

#### Scenario: Tern is installed on pyrite

- **WHEN** the recipe runs for pyrite with the matching archive
- **THEN** `/nix/var/nix/profiles/tern` on pyrite points at the pinned path, which no other host's store holds

### Requirement: The session unit serves as the session account on the tincr mesh only

When `vanixiets.ternRemote.enable` is set, `flake.modules.nixos.tern-remote` SHALL define a system unit with `User=` the account `user`, needing no lingering, running `/nix/var/nix/profiles/tern/bin/tern remote serve --user --listen <listenAddress>:<port> --relay none --authorized-keys <authorizedKeysFile>` with one `--allow` per entry of the list `allow`; `relay` SHALL accept only `"none"`.

**Relies on**: A702, A703.

#### Scenario: The enabled module is evaluated

- **WHEN** a minimal NixOS configuration imports the module with it enabled and defaults taken
- **THEN** the unit is a system unit with `User` the configured account, its `ExecStart` carries `--relay none`, `--user` and `--listen <address on tinc-vanixiets>:8376`, and `allow` is a list
- Witness: `checks.x86_64-linux.tern-remote-closure`

#### Scenario: A relay is configured

- **WHEN** `relay` is set to anything but `"none"`
- **THEN** evaluation fails naming the option

### Requirement: The session port opens on the tincr interface only

The module SHALL open `port`, default 8376, only through `networking.firewall.interfaces.tinc-vanixiets` (`flake.lib.mesh.interface.nixos`), on no other interface (ZeroTier's included) and in no global list, and `listenAddress` SHALL default to the host's address on that interface, the one behind `<host>.vanixiets.internal`.

**Evidence**: the port is the one stencil-tern-sdk's issue #70 reports Tern's serve answering on ("no answer within 10 s over UDP to <host>:8376", https://github.com/stencil-hq/tern-sdk/issues/70), and Tern's CLI guide says the per-user and system services listen on the same port.

#### Scenario: The firewall is evaluated

- **WHEN** the enabled module's firewall is evaluated
- **THEN** the port appears under `tinc-vanixiets` only, not under ZeroTier's interface and not in `networking.firewall.allowedUDPPorts` or `allowedTCPPorts`
- Witness: `checks.x86_64-linux.tern-remote-closure`

### Requirement: The session unit refuses a missing or mismatched Tern loudly

Before serving, the unit SHALL compare the output of `/nix/var/nix/profiles/tern/bin/tern --version` with the declared `version`, which defaults to the `version` string of `pkgs.stencil-tern`, and SHALL fail, printing both, when the link is absent or the versions differ; it SHALL carry no `ConditionPathExists` that would skip it silently.

**Relies on**: A712.

#### Scenario: The profile link is absent

- **WHEN** the unit starts on a host with no `/nix/var/nix/profiles/tern`
- **THEN** the unit fails, and its log names the declared version and the absent link

#### Scenario: The installed version differs

- **WHEN** the declared version is moved and the installed one is not
- **THEN** the unit fails, and its log names both versions

### Requirement: The session module names no Tern package

The module SHALL take nothing from the Tern package but its context-free `version` string, and an assertion SHALL fail evaluation when the unit's `ExecStart` or `ExecStartPre` carries string context of a derivation whose `pname` is `stencil-tern`; context of any other derivation is allowed.

#### Scenario: The package is interpolated into the unit

- **WHEN** a mutant module's `ExecStart` interpolates `pkgs.stencil-tern`
- **THEN** the mutant is caught: the judge's output for it carries the assertion's message, and the check fails otherwise
- Witness: `checks.x86_64-linux.tern-remote-closure`

### Requirement: The session memory limit sits where sessions run

The module SHALL place `MemoryHigh` and a hard `MemoryMax` on the slice in which a session's shell runs, as A711's observation on pyrite shows it, and SHALL set `NoNewPrivileges`, `ProtectSystem=strict` and an empty capability set on the unit only if sessions run outside the unit's process tree.

**Relies on**: A711.

#### Scenario: The limits are evaluated

- **WHEN** the enabled module is evaluated
- **THEN** the slice the observation names carries both limits, and the unit carries the sandbox settings only in the case the requirement allows
- Witness: `checks.x86_64-linux.tern-remote-closure`

### Requirement: Only pyrite imports the session module

No host configuration but pyrite's SHALL import `tern-remote`, and pyrite's only after A703 has been observed between two hosts and A711 has been settled.

#### Scenario: The composition is read

- **WHEN** `just nix composition magnetite` runs
- **THEN** it does not list `tern-remote`

#### Scenario: A host closure is queried

- **WHEN** pyrite's toplevel closure is listed after it imports the module
- **THEN** it holds no path whose name contains `tern-0.9.44`, in any case, so neither the package nor its archive
- Witness: `nix path-info -r` of pyrite's toplevel piped to `rg -i 'tern-0\.9\.44'`
