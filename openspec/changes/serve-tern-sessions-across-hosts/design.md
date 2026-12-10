## Context

Tern is Stencil's closed-beta terminal (0.9.44 here).
Its window, the viewer, shows terminal sessions that a daemon keeps; `tern remote serve` lets a host keep sessions that a viewer on another host attaches to over QUIC after Tern itself checks an SSH key against an authorized-keys file.
On stibnite it is installed by hand and configured in its UI; nothing of Tern is in the repository.

Constraints that shape everything below:

- The binary cache `cache.scientistexperience.net` is public, and nixbot builds every host and home closure and every package not on the `modules/checks/packages.nix` exclusion list (A708).
  A Tern store path in any of those would be published, if it could be built there.
- Builds are obtained only through a signed-in Stencil account, via a redirect to an address naming a build id (A701).
  Neither a build id nor a download address is ever committed.
- Tern rewrites `settings.json` and saves by rename (A704), so a store symlink there is replaced or breaks.
- `tern remote serve` uses Stencil's relay `my.omp.sh` unless given `--relay none` (A702), and Tern, not sshd, checks the attaching key (A703).
- stibnite's tincr link is classical while pyrite's is post-quantum, so their link is classical (A706), and OpenSSH defaults to a post-quantum hybrid exchange that Tern's QUIC is assumed not to have (A707).
- Where Tern places a session's shell, inside the serving unit's processes and sandbox or in a login session PAM opens outside them, is not known (A711); the unit's hardening and its memory limit cannot be chosen before it is.
- pyrite and stibnite embed their homes in their system configurations, so a home change moves the host's toplevel and arrives with its system deploy.
- Several sessions edit `modules/lib/` and `modules/checks/` at once; the secret-rotation registry is mid-change elsewhere.

Facts of the design: hashes and version are committed, never a build id or URL; pyrite's session host runs as a NixOS unit under the person's account with `--user`, not Tern's root system service; magnetite is a session host, headless; the change is tracked in Linear project `workstation-parity`.

## Goals / Non-Goals

**Goals:**

- A pinned, hand-supplied Tern that a host realises and runs through one root-owned profile link, and that never enters a CI-built closure.
- One data record per host saying viewer and session-host roles.
- Viewer settings held declaratively in a file Tern may rewrite, with each key's ownership chosen.
- A session-host module written from an observation of where sessions run, with its reach, memory and binary placement enforced by checks.
- Both new credentials registered for rotation in the commit that creates each.

**Non-Goals:**

- Enabling magnetite (a separate change, part 3).
- Namespace VMs or other burst nodes as session hosts (`attach-burst-nodes-over-ssh`); only room for them in the options and data.
- Carly's memory link, sync job and transcript copy (another session's change, which reads this change's paths and lands after it).
- Upgrading stibnite's mesh link to post-quantum.
- Delivering a Tern settings file to magnetite's session account, which has no home here until part 3 chooses the account.

## Decisions

### D1: A `requireFile` package, version and hashes only

- **Choice**: `pkgs/by-name/stencil-tern/package.nix`, with `pname = "stencil-tern"`, `version = "0.9.44"` and `meta.mainProgram = "tern"`, a `requireFile` of `Tern-0.9.44-linux-x86_64.tar.gz` (`sha256-4cxeL33med8l0cQVXZxkFBKBw6egJwjQ+5zBh8noKEc=`) on `x86_64-linux`, and null on every other system, `aarch64-darwin` included, so no check exists there. Nothing in this change installs Tern on a Mac (the Mac viewer is the person's self-updating Tern.app), so there is no darwin derivation; the hash of `Tern-0.9.44-macos-arm64.zip` (sha256 `40b1f19bcc99c85bcf8cdc8508529ce6e2e1742a10c71405af6dda5944e005b9`) is kept as data in the package's `passthru` for the change that first installs it on a Mac. The `requireFile` message says to add the archive with `nix-store --add-fixed sha256` and gives no address. It carries no `pin.json` and no `update.sh`, so `pin-realized` and `updater-repository-paths` have nothing of it to judge; task 2.2 confirms both still pass. The version the session unit checks is read from the package's `version`, a string with no context; there is no second copy.
- **Rationale**: the hash is a public fact of the release page; the address is a credential-like capability. The package is `stencil-tern`, not `tern`, because nixpkgs already has an unrelated `tern`, and a by-name package of that name would shadow it in every host's package set through the overlay; the binary, the profile link and the `tern` option and library names are unchanged.
- **Alternatives considered**: `fetchurl` with a signed URL (commits a build id); vendoring the archive (redistribution of a closed-beta product).
- **Boundary**: vendored versus first-party. The archive is vendored and never in the repository; the derivation that unpacks it is first-party.

### D2: Excluded from the per-package checks, and the backstop

- **Choice**: add `stencil-tern` to the `blacklist` in `modules/checks/packages.nix` with the comment "closed-beta binary from a hand-added archive: CI holds no archive, and a built output would reach the public cache". `tern-install` is an ordinary package with its `package-tern-install` size entries, and its script names Tern only by attribute, evaluated at run time, never with string context, so its own closure holds neither the package nor its source.
- **Backstop**: the package is `requireFile`, so any closure that takes it fails to build on nixbot, whose stores hold no archive. On the Macs this holds throughout this change, since nothing installs Tern on a Mac; for the Linux hosts it holds as long as no archive is in magnetite's store, and it stops holding the day one is, which is why part 3's first condition exists. The fleet obligation and the module assertion of D7 catch the named ways in at evaluation; the backstop catches the rest at build time.
- **Alternatives considered**: a check that only evaluates the drvPath (adds evaluation cost and proves nothing a host evaluation does not).

### D3: Host data in `modules/lib/tern.nix`

- **Choice**: `flake.lib.tern.hosts.<name> = { viewer = bool; sessionHost = null | { fingerprint = null | "SHA256:…"; }; }`, with pyrite `{ viewer = true; sessionHost = { fingerprint = null; }; }` and stibnite `{ viewer = true; sessionHost = null; }`. Magnetite has no record until part 3, where adding it is the reviewed act. Keys are names, not references into `flake.fleet.hosts`, so a machine with no NixOS configuration here (reached over an SSH forward) can hold a record.
- **Rationale**: one place says who serves and who views; the viewer aspect reads fingerprints, the module reads roles.
- **Alternatives considered**: fields on the host registry record (would force a burst node into the registry).

### D4: The viewer aspect and its paths

- **Choice**: a home-manager aspect `tern` under `modules/home/` with read-only options `vanixiets.tern.configDir`, `stateDir`, `cacheDir`, `carlyDir`: on darwin all under `~/Library/Application Support/Tern` except `cacheDir = ~/Library/Caches/Tern`; on Linux `configDir = $XDG_CONFIG_HOME/tern`, `stateDir = $XDG_STATE_HOME/tern`, and `cacheDir`, `carlyDir` null until observed on pyrite (A709). It declares settings (D5), plugins (`vanixiets.tern.plugins`, empty by default, linked into `<configDir>/plugins/`), and the pinned fingerprints of every `sessionHost` record whose fingerprint is not null, in the form and place A705 leaves open.
  It takes `osConfig ? null` and treats a null `osConfig`, as in a standalone home, as a host with no record, so it delivers nothing there; a host whose record has `viewer = false` gets no viewer keys.
  A session host's account takes the host-side key; on pyrite viewer and host keys share `$XDG_CONFIG_HOME/tern/settings.json`. Nothing delivers magnetite's: its session account is part 3's to choose.
  The aspect names no Tern package; the Mac viewer is the person's Tern.app, and pyrite's viewer program is run from `/nix/var/nix/profiles/tern` (D8).
- **Rationale**: Carly's sync job and memory link read these paths; they are the published interface to that work, and their names stay as written (renames are announced first).
- **Boundary**: source versus delivered. The options name delivered runtime paths Tern owns; nothing is written there except the managed settings file and the plugin links.

### D5: Settings through `managedConfigs`, key by key

- **Choice**: one `managedConfigs.tern` entry, `format = "json"`, `target = "<configDir>/settings.json"`, through `modules/home/modules/managed-configs.nix`: a real file rewritten each activation as the declared `settings` plus the `appOwned` paths kept from the existing file, never a store symlink.

| Key | Value | Ownership | Where |
|---|---|---|---|
| `theme` | `"System"` | declared | every viewer |
| `tabs` | `"Vertical"` | declared | every viewer |
| `prompt_style` | `"starship"` | declared | every viewer |
| `prompt_parts.palette` | `"catppuccin"` | declared | every viewer |
| `prompt_parts.layout.left` | `["dir", "vcs", "go_version", "node_version", "virtualenv", "rust_version", "command_execution_time", "background_jobs", "direnv", "vi_mode", "context", "kubecontext"]` | declared | every viewer |
| `prompt_parts.layout.right` | `[]` | declared | every viewer |
| `git.diff_wrap` | `true` | declared | every viewer |
| `git.path_tree` | `true` | declared | every viewer |
| `carly.model` | `"@default"` | declared | every viewer |
| `agents.notify_turn_finished` | `true` | declared; the macOS notification permission stays a manual grant in System Settings | every viewer |
| `font_size` | `15` | declared, fleet-wide default with a per-host override (`vanixiets.tern.fontSize`) | every viewer |
| `shell` | `"fish"` | declared; the login shell stays zsh | session hosts only |
| `file_tree.width` | Tern's | `appOwned` | every viewer |
| `git.inspector_width` | Tern's | `appOwned` | every viewer |
| `notifications`, `notification_filters` | none | not declared; absent from the live file | — |

  Every activation rewrites the file as the declared settings plus the `appOwned` paths; any other key Tern has added since is dropped and named on stderr.
  So a setting changed only in Tern's window reverts at the next activation unless it is declared or made `appOwned`, and that stderr report is how a new key is noticed and classified into this table.
- **Alternatives considered**: `home.file` symlink (Tern's rename-on-save replaces it, A704); leaving the file to Tern (settings drift per host).
- **Boundary**: source versus delivered; the declared file is generated, the delivered file is co-owned by Tern for the `appOwned` keys only.

### D6: The session module, written in part 2 from an observation

- **Choice**: `flake.modules.nixos.tern-remote` in `modules/nixos/tern-remote.nix`, written only after task 8.1 has settled A711, options under `vanixiets.ternRemote`: `enable`, `user` (the serving account), `listenAddress` (default the host's address on the tincr interface `tinc-vanixiets`, `flake.lib.mesh.interface.nixos`, the address behind `<host>.vanixiets.internal`), `port` (default 8376), `allow` (a list of account names, default `[ user ]`), `relay` (enum `[ "none" ]`), `authorizedKeysFile`, `memoryHigh`, `memoryMax`, `version` (default the `version` string of `pkgs.stencil-tern`).
  Port 8376 is the port Tern's serve listens on: stencil-tern-sdk's issue #70 reports "no answer within 10 s over UDP to <host>:8376" (https://github.com/stencil-hq/tern-sdk/issues/70), and Tern's CLI guide says the per-user and system services listen on the same port.
  A system unit `tern-remote`, with `User=` set to `user`, not a user unit, so it needs no lingering, runs `/nix/var/nix/profiles/tern/bin/tern remote serve --user --listen <listenAddress>:<port> --relay none --authorized-keys <authorizedKeysFile>` with one `--allow` per account.
  `networking.firewall.interfaces.tinc-vanixiets.allowedUDPPorts` holds the port; no other interface, ZeroTier's included, and no global list.
  The memory limits sit on the slice where A711's observation places a session's shell: the unit's own slice if sessions are its children, the serving account's `user-<uid>.slice` if PAM places them in a login scope. `NoNewPrivileges`, `ProtectSystem=strict` and an empty capability set are set on the unit only if sessions run outside its process tree; if they run inside it, the unit is not sandboxed and the design says sessions are confined by the account alone.
  The options take an address and a key file rather than a fleet host, so a node with no NixOS configuration here, reached over an SSH forward, can be described by the same values later.
- **Rationale**: the person's account and not root; tincr because a viewer on a Mac reaches session hosts by their `*.vanixiets.internal` names, macOS Local Network privacy refusing ZeroTier's `feth` interface to Nix-built clients; the sandbox and the session promise cannot both be had if sessions are the unit's children (A711).
- **Alternatives considered**: Tern's root system service (runs as root); a user unit with lingering (state outside the system configuration); sshd forwarding only (Tern checks keys itself, A703).

### D7: The unit runs a profile link, and the module never names the package

- **Choice**: the unit's `ExecStart` names the string `/nix/var/nix/profiles/tern/bin/tern`, which the install recipe sets (D8); the module takes nothing from `pkgs.stencil-tern` but its `version` string, which carries no string context. An `ExecStartPre` runs `/nix/var/nix/profiles/tern/bin/tern --version` and fails the unit, printing the declared and the found version, when the link is absent or the versions differ (A712); there is no `ConditionPathExists`, so an absent or stale install fails loudly rather than skipping the unit. A nixpkgs update cannot move the path, because the link, not an evaluated store path, is what runs.
  The guard that keeps Tern out of the fleet's closures is split in two, and neither part judges a closure.
  Part 1 adds a fleet obligation `ternInNoPackageList`, judged in every NixOS and darwin host's machine check, which fails, with its own message naming the host and the list, when that host's declared `environment.systemPackages`, any `users.users.<n>.packages` or an integrated home's `home.packages` holds a package whose `pname` is `stencil-tern`, so an overridden or wrapped copy is still recognised. It judges those declared lists only, not closures, and it forces no derivation a machine check does not already force, which a before-and-after comparison of the machine checks' evaluation shows.
  Part 1's check `checks.x86_64-linux.tern` holds the obligation's mutants as literal attribute sets fed to the judge (a host's `nixpkgs.hostPlatform.system`, `environment.systemPackages`, `users.users` and `home-manager.users`), one per list and per class, NixOS and darwin, with no system evaluated. It also judges the aspect's rules on the home module evaluated with a stub `osConfig`: `shell = "fish"` only where the record has a `sessionHost`, the two widths `appOwned`, and nothing delivered where `viewer` is false or there is no record; and it judges that `tern-install`'s derivation has no input from the package or its source.
  Part 2's module carries one assertion, that it references no Tern package: neither `ExecStart` nor `ExecStartPre` carries string context of a derivation whose `pname` is `stencil-tern`; context of any other derivation, such as a store script for the version check, is allowed. `checks.x86_64-linux.tern-remote-closure` judges it, with one mutant whose `ExecStart` interpolates `${pkgs.stencil-tern}`.
  A mutant is caught when the judge's output for it carries that guard's message, for the obligation that obligation's message for that host and list; a check passes only when every mutant is caught and the code as written raises no message.
  The `requireFile` source stays the end-to-end backstop (D2) for every other way in.
- **Who may replace the binary**: whatever the profile link points at runs. Root sets the link; root and every Nix trusted user can put any store path on the host, and on pyrite the serving account is a trusted user through wheel. Nothing checks the installed output against a hash beyond the version string.
- **Alternatives considered**: the package's output path with its string context discarded and `ConditionPathExists` (goes stale silently: the input-addressed path moves with nixpkgs while the installed copy stays, and the unit is skipped without error).

### D8: The install recipe and the profile link

- **Choice**: `pkgs/by-name/tern-install/` (`writeShellApplication`), app `modules/apps/tern-install.nix`, recipe `just host tern-install <host> <archive>` running it from `origin/main` because it acts on a remote host. It refuses a darwin host, local or remote, so nothing installs Tern on a Mac in this change. For a NixOS host it checks the archive's hash against the pinned one and stops on a mismatch before contacting the host; evaluates the drvPath with the stock `nix` of its runtime inputs, on purpose, since a drvPath from iets is not valid for `nix copy --derivation`, and its header says so; copies the archive and derivation to the host; and as root there, over SSH to `root@<host>.vanixiets.internal`, runs `nix-store --add-fixed sha256 <archive>`, realises with `--builders ''`, which takes effect because root is a trusted user, so no remote builder receives the archive, and sets `nix-env --profile /nix/var/nix/profiles/tern --set <path>`, which is also its GC root. The remote side removes its temporary directory in a trap, so a failed step leaves no archive behind.
  pyrite's Linux viewer runs from the same link, never as a home package. The archive must sit where the recipe can read it when run from a Tern pane, outside `~/Downloads` (A710).
- **Rationale**: one path per host, with no build service and no cache involved.

### D9: Verification without a whole-fleet diff

- **Choice**: pyrite's and stibnite's toplevel and home drvPaths before and after (stock Nix); both move, because the homes are embedded, and the home diff shows only the Tern aspect; the check `tern` with its mutants, and each host's machine check carrying the obligation, compared before and after the obligation alone with a baseline taken once the aspect is in place; in part 2 the module check and its mutant, and a query that pyrite's toplevel closure holds no Tern path. The whole-fleet drv-diff is skipped because nothing else imports what this change adds.

## Risks / Trade-offs

- [Risk] A later edit adds `pkgs.stencil-tern` to a package list or interpolates it into a unit → Mitigation: `ternInNoPackageList` or the module assertion fails evaluation, each mutant proves its guard can fail, and the `requireFile` backstop fails the build on nixbot.
- [Risk] The install recipe dispatches the unpack to a remote builder, putting the binary in magnetite's store → Mitigation: `--builders ''` as root; part 3's first condition checks magnetite's cache for a narinfo after a build.
- [Risk] A nixpkgs update or a garbage collection leaves the unit without a binary → Mitigation: the profile link does not move with nixpkgs and is its own GC root; the version check fails the unit loudly on absence or mismatch.
- [Risk] Sessions are the unit's children and the sandbox breaks sudo and home writes, or sessions are outside it and the memory limit does not bind them → Mitigation: task 8.1 observes which before the module is written, and D6 places limits and sandbox by the result.
- [Risk] Tern adds a settings key that activation then drops → Mitigation: activation names it on stderr; classify it into D5's table.
- [Risk] Tern's daemon updates itself → Mitigation: the store is read-only; what the update then does is open (part 3 condition 2).
- [Trade-off] stibnite-to-pyrite traffic is classical, weaker than OpenSSH's post-quantum exchange → accepted until stibnite's mesh link is post-quantum.
- [Trade-off] Fingerprints are trusted on first use unless read from the console → accepted; part 2 reads them from pyrite's console or a trusted SSH session only.
- [Trade-off] The binary run is whatever root last installed → accepted; root and the trusted users can already run anything on the host.

## Migration Plan

Part 1 creates no credential and starts no unit.
The viewer aspect moves pyrite's and stibnite's toplevels, because their homes are embedded, and reaches each with its next system deploy: stibnite's `settings.json` becomes the declared table plus the two widths, and every other key is dropped and named; read that report and classify each name. This writes only inside the account's home, a user-level effect, so no darwin clone test is needed.
Rollback is the previous generation.

Part 2, held until the fleet secrets frame is decided:
1. Install Tern on pyrite with the recipe; nothing is installed on stibnite, whose viewer stays the person's Tern.app.
2. Observe on pyrite, with `tern remote serve` run by hand, where a session's shell runs (its cgroup) and whether it can write the home and run sudo; record the command and its output in a log under `logs/` as A711's evidence.
3. Show, from stibnite's Tern.app, that an attach with a key not in the authorized-keys file is refused by pyrite and that a listed key is accepted; record the commands and their output in a log as A703's evidence.
4. Write `tern-remote` and its check from step 2.
5. Create the Tern-only attach key in Bitwarden, approved per signature, the only key in the authorized-keys file, and add its `flake.secretRotation` entry (class `signing-key`, whose description names session keys, unless the person names another) in the same commit.
6. Import and enable `tern-remote` on pyrite; first start makes the host key; read its fingerprint on pyrite's console, record it in `modules/lib/tern.nix`, and add the host key's `flake.secretRotation` entry (class `host-identity`, store outside, procedure `unrecorded` until run once, `tern` added to the class description in `modules/lib/secret-rotation/classes.nix`) in the same commit; each entry is brought to the person with what it reaches.
7. Deploy pyrite and read every alert posted since.
8. Record in the verify step each day of the 14 that follow, with any failed unit or missed attach.

Part 3, a separate change after those 14 days pass with no failed unit and no missed attach, enables magnetite under seven conditions:
1. Observed, not filtered: after a build of Tern on magnetite its path has no narinfo in the cache; nixbot's effects and closure pushes of magnetite's toplevel are covered by condition 3, and the day the archive is in magnetite's store the `requireFile` backstop of D2 no longer holds there.
2. The daemon's self-update, what it calls out to with `--relay none`, and what it accepts before authenticating are established.
3. `ternInNoPackageList` and the module assertion are evaluated by magnetite's machine check, with their mutants.
4. A hard `MemoryMax` on the slice where sessions run, killed on exceeding it; evaluations in sessions only through the lock-wrapped `nix-eval-jobs`, builds through `nix-build-locked`.
5. Sessions run as a separate account not in wheel, not in the daemon's trusted users and reading no sops secret, asserted with a mutant; the admin account only in the person's words.
6. The unit binds the tincr interface only and the firewall opens the port on no other interface, asserted, and checked once from outside the mesh.
7. Deployed by hand with the previous generation kept; removable by a direct deploy from a workstation without a working Tern session or queue.
Part 3 also adds magnetite's record to `flake.lib.tern.hosts` and delivers its session account its `shell` key.

## Open Questions

- Which account magnetite's sessions run as: a separate account not in wheel, not a Nix trusted user and reading no sops secret is the proposal; the admin account is chosen only by the person's words. Enabling magnetite waits on it.
- Where Tern places a session's shell, and so whether a session can run sudo and write the home and whether the memory limit binds it (A711); settled by task 8.1 before the module is written.
- Whether each host's Tern state directory (`stateDir`, holding the host key) is backed up.
- Where Tern on Linux keeps its cache and Carly's data; `cacheDir` and `carlyDir` stay null until observed on pyrite.
- Where a viewer reads pinned host keys from, and in what form (A705); until known, the aspect's fingerprint pinning is unverified.
- What `tern --version` prints (A712), which the version check parses.
- What the daemon's self-update does and what it accepts before authenticating.
