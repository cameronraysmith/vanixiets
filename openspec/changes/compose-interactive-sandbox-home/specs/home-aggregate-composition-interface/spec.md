## ADDED Requirements

### Requirement: Shared aggregate lists are named values

(C1) `modules/home/users/lib.nix` SHALL define `flake.lib.interactiveAggregates` (`core`, `development`, `shell`, `terminal`), `flake.lib.defaultAggregates` as `interactiveAggregates` followed by the remaining aggregates of `defaultAggregates` (`base-sops`, `agents`, `bioinformatics`, `compute`, `database`, `languages`, `publishing`, `security`, `tools`, `agents-md`) and the `development-*` aggregates of C2, and `flake.lib.agentSandboxAggregates`, the aggregates the sandbox profiles share.

**Discharged by**: `modules/home/users/lib.nix`.

#### Scenario: The lists are read

- **WHEN** `flake.lib.interactiveAggregates` and `flake.lib.defaultAggregates` are evaluated
- **THEN** the first is a prefix of the second and neither contains `herdr`

### Requirement: Homes take the shared lists whole

(C1a) Every user that takes `defaultAggregates` today SHALL take it unchanged; `crs58` SHALL take `defaultAggregates ++ [ ai herdr ]`; `claude-sandbox` SHALL take `[ base-sops sandbox ] ++ agentSandboxAggregates ++ [ claude-code-hooks ]`; `antigravity` SHALL take `[ base-sops sandbox ] ++ agentSandboxAggregates ++ interactiveAggregates ++ [ herdr ]`.
No profile SHALL restate the lists' members, and no person's home SHALL gain an aggregate.

**Discharged by**: the profiles' `meta.nix`, `just drv-diff` over x86_64-linux, aarch64-darwin and aarch64-linux.

**Trust boundary**: guarantees what each home composes; not that a list is the right one for a person.

#### Scenario: People's homes after the lists are named

- **WHEN** `just drv-diff` compares the commit before the lists with the commit after, on all three systems, with no home or toplevel in its allow-list
- **THEN** the activation drvPath of every home configuration, including crs58, christophersmith, janettesmith, raquel, tara and runner, and every toplevel are identical

### Requirement: Parts some homes cannot take are `development-*` aggregates

(C2) A part of `development` that declares a sops secret, enables a systemd user unit regardless of the fact of C3, or installs a graphical application SHALL be its own aggregate named `development-<part>` with its files under `modules/home/development/`: `development-radicle`, `development-gui` and `development-vcs-personal`; `defaultAggregates` SHALL list them and neither `interactiveAggregates` nor `agentSandboxAggregates` SHALL.

**Discharged by**: the split of `development`; the assertions of C5 for secrets and units and the check of C6 for graphical aggregates; review alone for a graphical part added to an aggregate not marked graphical.

#### Scenario: A sandbox home takes the interactive list

- **WHEN** `homeConfigurations."antigravity@x86_64-linux"` is evaluated with `interactiveAggregates`
- **THEN** evaluation succeeds without a sops file and the home declares no secret

### Requirement: A sandbox home states whether it has a per-user service manager

(C3) `sandbox` SHALL declare `vanixiets.sandbox.userServiceManager` and set it to `lib.mkDefault false`, with a description saying it states whether the account has any per-user service manager, a systemd user manager or launchd's per-user domain; every first-party part that enables a per-user service SHALL read it as `config.vanixiets.sandbox.userServiceManager or true` and enable the service only where that is true.

**Relies on**: A664.

**Discharged by**: the `sandbox` aggregate, each service-bearing part, and the unit assertion of C5, which fails a sandbox home whose part misreads the fact.

#### Scenario: A sandbox home with a service-bearing aggregate

- **WHEN** a home that takes `sandbox` also takes an aggregate with a user timer
- **THEN** the home's `systemd.user.timers` is empty

### Requirement: Platform facts are options the profile sets

(C4) `sandbox` SHALL declare `vanixiets.sandbox.startupFile` (`"none"` or `"platform-append"`, default `"none"`), `vanixiets.sandbox.rewriteRootNixProfiles` (default false) and `vanixiets.sandbox.handOverShell` (null or `"fish"`, default null), and SHALL keep `programs.bash.enable` forced off under `"none"`; a profile SHALL set them only in its own home.

**Discharged by**: `modules/home/sandbox/default.nix`; `users/antigravity/default.nix`.

#### Scenario: The Claude profile

- **WHEN** `homeConfigurations."claude-sandbox@x86_64-linux".activationPackage.drvPath` is evaluated before and after this change
- **THEN** the two are identical

### Requirement: Under platform-append, home-manager owns no shell startup file

(C4a) With `vanixiets.sandbox.startupFile = "platform-append"`, no `home.file` entry SHALL target `.bashrc`, `.profile` or `.bash_profile`, the generated bashrc and the entry file SHALL be under `.config/sandbox-shell/`, evaluation SHALL fail if `programs.bash.sessionVariables` or `programs.bash.profileExtra` is non-empty, and activation SHALL add the entry file's line to `~/.bashrc` as S3 states.

**Discharged by**: `modules/home/sandbox/default.nix`; evaluation of the profile.

**Trust boundary**: guarantees the generated files and the activation text; not that bash reads `~/.bashrc` (A660, A661).

#### Scenario: The interactive profile's files

- **WHEN** the home-file targets of `antigravity@x86_64-linux` are evaluated
- **THEN** none is `.bashrc`, `.profile` or `.bash_profile`, and `.config/sandbox-shell/bashrc` and `.config/sandbox-shell/entry.sh` are present

### Requirement: Secret and unit posture are assertions over plain-data functions

(C5) `flake.lib.sandboxSecretProblems` and `flake.lib.sandboxUnitProblems` SHALL map plain data (the profile, secrets with their defining files, enabled user units) to problems naming each secret defined outside the profile's own directory `modules/home/users/<profile>/` and each unit other than `sops-nix`, and `sandbox`'s assertions SHALL fail evaluation with those problems; a structure check SHALL call both on synthetic data and fail unless each mutant gives exactly the problems it names.

**Discharged by**: the two functions, `sandbox`'s assertions, the structure check with its size class.

#### Scenario: A mutant defines radicle's secret

- **WHEN** the structure check calls `sandboxSecretProblems` on the secret `ssh-signing-key` defined in `modules/home/development/radicle.nix`
- **THEN** the function returns one problem naming `ssh-signing-key`, and the check passes only because the mutant names exactly that

#### Scenario: A sandbox home enables a unit

- **WHEN** a home that takes `sandbox` enables the user service `radicle-node`
- **THEN** its evaluation fails with a problem naming `radicle-node`

### Requirement: Graphical posture is a check over the setup profiles' homes

(C6) A check on x86_64-linux SHALL fail, naming each module, when the graph of `homeConfigurations."<profile>@x86_64-linux"`, for each name in `attrNames flake.lib.sandboxSetupProfiles`, reaches a named module of `flake.lib.graphicalHomeAggregates`, through a function `flake.lib.sandboxGraphicalProblems` that the check also calls on synthetic graphs whose problems each mutant names.

**Relies on**: reach by aggregate sees a graphical aggregate reached, not a graphical part added to an aggregate that is not marked graphical; C2 forbids that, and nothing mechanical holds C2 for graphical parts.

**Discharged by**: the graphical check with its size class.

#### Scenario: A synthetic graph reaches development-gui

- **WHEN** the check calls `sandboxGraphicalProblems` on a synthetic graph holding `development-gui`
- **THEN** the function returns one problem naming `development-gui`, and the check passes only because the mutant names exactly that

### Requirement: A home whose terminal draws no private-use glyphs sets one fact, which parts that emit them read

(C7) `terminal` SHALL declare `vanixiets.terminal.drawsPrivateUseGlyphs` (bool, default true), whose description says a tool not wired to it still emits private-use glyphs; a home whose terminal does not draw them SHALL set it false in its own user file, and each part that reads it SHALL read it as `config.vanixiets.terminal.drawsPrivateUseGlyphs or true`.

**Relies on**: A666 for the `antigravity` profile's false setting.

**Discharged by**: `modules/home/terminal/private-use-glyphs.nix` and `users/antigravity/default.nix`.

#### Scenario: A home that does not set the fact

- **WHEN** the activation drvPaths of `crs58`, `christophersmith`, `janettesmith`, `raquel`, `tara` and `claude-sandbox` on x86_64-linux are evaluated before and after the fact and its readers are added
- **THEN** each is identical

### Requirement: Where the fact is false, readers switch to the tool's own plain mode or plain strings

(C8) Where the fact is false, each reader SHALL switch only to a mode its tool ships, or set a few of its tool's own documented keys, listed from the tool's shipped defaults, to plain strings, or walk a plugin's own default table in its `opts`, and SHALL keep no per-file-type or per-kind glyph map: starship, lsd, the editor's plugins, nnn and yazi, as design D8 states.

**Discharged by**: the readers in `development/starship.nix`, `development/neovim/default.nix` with `development/neovim/plain-glyphs.lua`, `shell/yazi.nix`, `terminal/lsd.nix` and `terminal/nnn.nix`.

**Scope**: emoji and standard Unicode symbols stay; glyphs a part does not read the fact for stay as boxes, as design D8 lists.

#### Scenario: The Antigravity home's generated configuration

- **WHEN** the `antigravity` home's starship, lsd and yazi configuration files are built
- **THEN** none holds a private-use character
