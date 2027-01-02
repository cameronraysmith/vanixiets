## ADDED Requirements

### Requirement: Trust boundary of the Tern session-hosting interface

These properties SHALL be read as guaranteeing only what the repository evaluates, builds and declares.

**Trust boundary**: they do not guarantee what Tern's binary does once run, including what it contacts with the relay off and what it accepts before authenticating (A702), and how it updates itself on a Mac (A736); that Stencil's prebuilt archive corresponds to its published source (A701); that the phone's classical mesh link resists record-now-decrypt-later (A706, A707); or that a viewer's host is free of hostile software.

#### Scenario: A guarantee is claimed end to end

- **WHEN** a document or report states that Tern sessions are confidential from Stencil or from a future quantum adversary on every path
- **THEN** it contradicts this boundary and is corrected

### Requirement: The Tern package is Stencil's published Linux build, pinned

`packages.x86_64-linux.stencil-tern` SHALL be built from Stencil's archive `Tern-<version>-linux-x86_64.tar.gz`, fetched by `fetchurl` from its public address, with `pname` `stencil-tern`, main program `tern` and the MIT licence; its version, build id and sha256 SHALL come from `pkgs/by-name/stencil-tern/pin.json`, and the package SHALL be null on every other system.

**Relies on**: A701.

#### Scenario: The Linux pin is evaluated

- **WHEN** `packages.x86_64-linux.stencil-tern` is evaluated
- **THEN** its `pname` is `stencil-tern`, its `version` is the pin's `version`, its source address holds the pin's `build` value and its source hash is the pin's `sha256` value
- Witness: `nix eval` of `.pname`, `.version`, `.src.url` and `.src.outputHash`

#### Scenario: No darwin derivation exists

- **WHEN** `packages.aarch64-darwin` is evaluated
- **THEN** it holds no `stencil-tern` derivation
- Witness: `nix eval .#packages.aarch64-darwin --apply 'p: p ? stencil-tern'` giving `false`

### Requirement: Tern has an ordinary per-package check

`checks.x86_64-linux.package-stencil-tern` SHALL build the Tern package, which SHALL not be on the exclusion list of `modules/checks/packages.nix`.

#### Scenario: A pinned archive no longer unpacks as the package expects

- **WHEN** a pin update names an archive whose layout the package does not handle, or a hash the archive does not have
- **THEN** the check fails
- Witness: `checks.x86_64-linux.package-stencil-tern`

### Requirement: The host records name each host's Tern roles

`flake.lib.tern.hosts` SHALL hold one record per host taking part, `{ viewer : bool; sessionHost : null | { fingerprint : null | string; account : string; reachesRoot : bool }; }`, keyed by name and not requiring a `flake.fleet.hosts` entry: pyrite and stibnite, each a viewer with a `sessionHost`; and none for magnetite until it is enabled, then with `viewer = false`.

#### Scenario: The records are read before magnetite is enabled

- **WHEN** `nix eval --json .#lib.tern.hosts` runs
- **THEN** it prints exactly two records, pyrite's and stibnite's, each with a `sessionHost`
- Witness: `nix eval --json .#lib.tern.hosts`

### Requirement: The login key attaches on pyrite and stibnite alone

A `sessionHost` record SHALL hold `acceptsLoginKey : bool`, false unless set, and a host's keys file SHALL list exactly `loginKeys.current`, where that is true, and `attachKeys.phones`, both read from the person's `meta`.
`acceptsLoginKey` SHALL be true on pyrite and stibnite and on no other host, and no key in `attachKeys.phones` SHALL be in `loginKeys`.

#### Scenario: Another host's record accepts the login key

- **WHEN** a record other than pyrite's or stibnite's sets `acceptsLoginKey`
- **THEN** the check fails, naming the two hosts allowed
- Witness: `checks.x86_64-linux.tern-remote`

#### Scenario: The login key is replaced

- **WHEN** `loginKeys.current` changes
- **THEN** the keys files of pyrite and stibnite list the new key and not the old one
- Witness: `checks.x86_64-linux.tern-remote`

### Requirement: A session host that reaches root says so

A Linux session host whose record says `reachesRoot = false` SHALL fail evaluation while its account is in wheel or the docker group, is named by a sudo rule, itself or by a group, or is a trusted user of the Nix daemon.

#### Scenario: A record understates what a session reaches

- **WHEN** an enabled host's record says `reachesRoot = false` and its account has one of these routes to root
- **THEN** the host's evaluation fails naming the route
- Witness: `checks.x86_64-linux.tern-remote`

### Requirement: A Tern fingerprint is recorded only when read out of band

A `fingerprint` in `flake.lib.tern.hosts` SHALL be recorded only from the host's console or a pinned SSH session, and SHALL be null until then.

#### Scenario: A fingerprint is known only from a first Tern connection

- **WHEN** a session host's fingerprint has been seen only in a viewer's first connection to it
- **THEN** its record's `fingerprint` stays null

### Requirement: The viewer aspect publishes Tern's paths read-only

The Tern home aspect SHALL expose read-only `vanixiets.tern.configDir`, `stateDir`, `cacheDir` and `carlyDir`: on darwin `~/Library/Application Support/Tern` for configuration, state and Carly (`carly/`) and `~/Library/Caches/Tern` for the cache; on Linux `$XDG_CONFIG_HOME/tern`, `$XDG_STATE_HOME/tern`, `$XDG_CACHE_HOME/tern` and, for Carly, `$XDG_CACHE_HOME/tern/carly`.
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

On a viewer, the declared settings of `managedConfigs.tern` SHALL be exactly the key paths and values the scenario below lists, with `shell` added on a session host, `font_size` defaulting to 15 and overridable per host through `vanixiets.tern.fontSize`, and SHALL declare neither `notifications` nor `notification_filters`.

#### Scenario: The declared viewer settings are rendered

- **WHEN** the declared settings of `managedConfigs.tern` are evaluated for stibnite's home
- **THEN** apart from `shell` they are exactly `theme = "System"`, `tabs = "Vertical"`, `prompt_style = "starship"`, `prompt_parts.palette = "catppuccin"`, `prompt_parts.layout.left = ["dir", "vcs", "go_version", "node_version", "virtualenv", "rust_version", "command_execution_time", "background_jobs", "direnv", "vi_mode", "context", "kubecontext"]`, `prompt_parts.layout.right = []`, `git.diff_wrap = true`, `git.path_tree = true`, `carly.model = "@default"`, `agents.auto_acp = true`, `agents.notify_turn_finished = true` and `font_size = 15`
- Witness: `nix eval --json` of `managedConfigs.tern.settings` in stibnite's home compared with this literal

### Requirement: Two pane widths are left to Tern

The `appOwned` paths of `managedConfigs.tern` SHALL be exactly `file_tree.width` and `git.inspector_width`, on every host that takes the aspect.

#### Scenario: The kept paths are rendered

- **WHEN** `managedConfigs.tern.appOwned` is evaluated for stibnite's and pyrite's homes
- **THEN** it is `["file_tree.width", "git.inspector_width"]` on both
- Witness: `nix eval --json` of `.appOwned` in both homes

### Requirement: A decided session account declares fish as Tern's shell

On a session host whose session account is decided, the declared settings of that account's `managedConfigs.tern` SHALL hold `shell = "fish"`, alongside the viewer keys where that host is also a viewer and alone where it is not; no viewer that is not recorded as a session host SHALL declare `shell`, and the account's login shell is left unchanged.

**Scope**: in this change pyrite, and stibnite from the commit that records it as a session host.

#### Scenario: pyrite's settings are rendered

- **WHEN** the declared settings of `managedConfigs.tern` are evaluated for pyrite's home
- **THEN** they are the viewer keys plus `shell = "fish"`
- Witness: `nix eval --json` of `managedConfigs.tern.settings` in pyrite's home

#### Scenario: A viewer that is no session host has its settings rendered

- **WHEN** the same is evaluated for the home of a viewer whose record's `sessionHost` is null
- **THEN** it holds no `shell` key

### Requirement: The aspect delivers nothing to a home with no viewer record

The Tern home aspect SHALL take `osConfig ? null`, and SHALL deliver no Tern settings, no plugin links, no package and no desktop entry to a home whose host has no record in `flake.lib.tern.hosts`, whose record has `viewer = false`, or whose `osConfig` is null, as in a standalone home; it SHALL declare `shell` only where the record has a `sessionHost`.

#### Scenario: The aspect is evaluated with stub host records

- **WHEN** the home module is evaluated with a stub `osConfig` for a viewer with a session host, a viewer without one, a record with `viewer = false`, a host with no record, and a null `osConfig`
- **THEN** the first gets the viewer keys plus `shell = "fish"`, the second the viewer keys alone, and the other three no `managedConfigs.tern` entry, and the two widths are `appOwned` wherever the entry exists
- Witness: `checks.x86_64-linux.tern`

### Requirement: A Linux viewer runs the Tern package from its home

On a Linux viewer the aspect SHALL install `stencil-tern` through `home.packages`, and its desktop entry SHALL run that package; on darwin the aspect SHALL install no Tern package and deliver no desktop entry.

#### Scenario: A Linux viewer and a darwin viewer are evaluated

- **WHEN** the home module is evaluated for a Linux viewer and for a darwin viewer
- **THEN** the first holds the package and a desktop entry whose command is that package's `tern`, and the second holds neither
- Witness: `checks.x86_64-linux.tern`

### Requirement: A darwin viewer takes Tern from Homebrew's cask

Each nix-darwin host whose record has `viewer = true` SHALL list the Homebrew cask `stencil-tern`, SHALL take no Tern app from `environment.casks`, and SHALL activate with Homebrew's `upgrade` off, so that an activation neither replaces an installed Tern nor uninstalls it as undeclared.

**Reason**: the cask's uninstall step quits Tern and ends its sessions, and `environment.casks` deletes an app before it copies the new one.
**Relies on**: A736, A739.

#### Scenario: stibnite's configuration is evaluated

- **WHEN** stibnite's Homebrew configuration is evaluated
- **THEN** its casks hold `stencil-tern`, `onActivation.upgrade` is `false`, and `environment.casks` holds no Tern package
- Witness: `nix eval` of `homebrew.casks`, `homebrew.onActivation.upgrade` and `environment.casks` in `darwinConfigurations.stibnite`

### Requirement: The session unit serves as the session account on the tincr mesh only

When `vanixiets.ternRemote.enable` is set, `flake.modules.nixos.tern-remote` SHALL define a system unit with `User=` the account `user`, needing no lingering, whose `ExecStart` runs the Tern package of the same configuration as `tern remote serve --user --listen <listenAddress>:<port> --relay none --authorized-keys <authorizedKeysFile>`; `relay` SHALL accept only `"none"`, and `authorizedKeysFile` SHALL be in the Nix store or under `/etc`.

**Relies on**: A702, A703.

#### Scenario: The enabled module is evaluated

- **WHEN** a minimal NixOS configuration imports the module with it enabled and defaults taken
- **THEN** the unit is a system unit with `User` the configured account, and its `ExecStart` runs `pkgs.stencil-tern` and carries `--relay none`, `--user` and `--listen <address on tinc-vanixiets>:8376`
- Witness: `checks.x86_64-linux.tern-remote`

#### Scenario: A relay is configured

- **WHEN** `relay` is set to anything but `"none"`
- **THEN** evaluation fails naming the option

### Requirement: The session unit serves the daemon Tern's window started

The session unit SHALL set `XDG_RUNTIME_DIR` to `/run/user/<uid>` of the session account and want the unit that creates that directory, so that it serves a session daemon Tern's window started where one runs, and SHALL not start unless the account owns that directory.

**Relies on**: A711.

#### Scenario: The runtime directory is dropped

- **WHEN** a mutant module leaves `XDG_RUNTIME_DIR` unset, or drops the ownership test
- **THEN** the check reports it by that rule's message
- Witness: `checks.x86_64-linux.tern-remote`

### Requirement: The session port opens on the tincr interface only

The module SHALL open `port`, default 8376, only through `networking.firewall.interfaces.tinc-vanixiets` (`flake.lib.mesh.interface.nixos`), on no other interface (ZeroTier's included) and in no global list, and `listenAddress` SHALL default to the host's address on that interface, the one behind `<host>.vanixiets.internal`.

**Evidence**: 8376 is `DEFAULT_PORT` in Tern's `app/tern/src/daemon/remote/spec.rs` at commit fd4e077.

#### Scenario: The firewall is evaluated

- **WHEN** the enabled module's firewall is evaluated
- **THEN** the port appears under `tinc-vanixiets` only, not under ZeroTier's interface and not in `networking.firewall.allowedUDPPorts` or `allowedTCPPorts`
- Witness: `checks.x86_64-linux.tern-remote`

### Requirement: Restarting the session unit leaves its sessions running

The session unit SHALL set `KillMode=process`, so that stopping or restarting it signals only the serving process and not the session daemon or the shells it started, and SHALL be restarted by a deploy rather than stopped and started.

**Relies on**: A737.

#### Scenario: The unit's kill mode is dropped

- **WHEN** a mutant module leaves `KillMode` at systemd's default
- **THEN** the check reports it by that rule's message
- Witness: `checks.x86_64-linux.tern-remote`

### Requirement: The session unit waits out a late mesh

The session unit SHALL set `Restart=always` with a delay and `StartLimitIntervalSec=0`, so that a boot on which the mesh address appears late ends with the unit serving.

#### Scenario: The start limit is left at its default

- **WHEN** a mutant module leaves systemd's default start limit
- **THEN** the check reports it by that rule's message
- Witness: `checks.x86_64-linux.tern-remote`

### Requirement: The session memory limit sits where sessions run

The module SHALL place `MemoryMax`, `MemorySwapMax=0` and `OOMPolicy=kill` on the session unit, in whose control group the sessions of a daemon it started run, and the same three on the scope `app-so.stencil.tern.daemon-<pid>.scope` of a daemon Tern's window started; reaching the limit SHALL end every session in that group.
The unit SHALL set no sandbox option such as `NoNewPrivileges`, `ProtectSystem`, `ProtectHome` or a capability bound, because it would confine every session.

**Relies on**: A711.

#### Scenario: The limits are evaluated

- **WHEN** the enabled module is evaluated
- **THEN** the unit and the scope's drop-in carry the same limits, the unit carries no sandbox option, and a mutant that drops any of these is reported
- Witness: `checks.x86_64-linux.tern-remote`

### Requirement: Only pyrite imports the session module

No host configuration but pyrite's SHALL import `tern-remote`, until pyrite's service has been observed on the host; then magnetite's may.

#### Scenario: The composition is read

- **WHEN** `just nix composition magnetite` runs
- **THEN** it does not list `tern-remote`

### Requirement: stibnite's declared agent serves on the tincr mesh only

Once stibnite's record has a `sessionHost`, stibnite's configuration SHALL declare a launch agent that runs `/Applications/Tern.app/Contents/MacOS/tern remote serve --user` with `--listen` on stibnite's tincr address and port 8376, `--relay none`, and `--state-dir` the aspect's `stateDir`.

**Relies on**: A702, A703.

#### Scenario: The agent's arguments are read

- **WHEN** stibnite's configuration with the agent is built
- **THEN** the property list's arguments hold those options and no other listen address
- Witness: the built property list, read with `plutil -p`

### Requirement: stibnite's declared agent keeps what Tern and the phone rely on

The declared agent SHALL have the label `so.stencil.tern.remote` and the file `~/Library/LaunchAgents/so.stencil.tern.remote.plist`, SHALL give its command as separate words beginning with Tern's executable, `remote` and `serve`, and SHALL keep the state directory the hand-made agent used.

**Reason**: Tern restarts its service after an update by that file, and the state directory holds the host key the phone has pinned.
**Relies on**: A705, A738.

#### Scenario: The agent is built

- **WHEN** stibnite's configuration with the agent is built
- **THEN** the property list holds that label and starts Tern with no shell or launcher before it
- Witness: the built property list, read with `plutil -p`

### Requirement: stibnite's declared agent waits for the phone and the person

The declared agent SHALL not be activated on stibnite before the service's log shows the phone attaching from its mesh address and the person has given an explicit go for that step.

**Reason**: afterwards a phone that cannot attach over the mesh cannot attach at all.

#### Scenario: The phone has not attached over the mesh

- **WHEN** the service's log shows no attach from the phone's mesh address
- **THEN** the agent is not activated and the hand-made one stays
