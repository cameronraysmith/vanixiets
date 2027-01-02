## Context

Tern is Stencil's terminal multiplexer (1.0.1 here).
Its window, the viewer, shows terminal sessions that a session daemon keeps; `tern remote serve` lets a host offer its sessions to a viewer on another host, which attaches over QUIC after Tern itself checks an SSH key against an authorized-keys file.

This change was first written while Tern was a closed-beta binary (0.9.44) that only a signed-in Stencil account could download.
The fleet's binary cache is public, so the first plan kept the binary out of everything CI builds: an archive added to the store by hand, an install recipe, a profile link outside every closure, and guards on each way in.
Tern is now MIT-licensed and its builds download without an account (A701), so those parts are removed.
What stays stands for its own reasons: sessions are reached over the mesh only, the relay is off, memory is limited, magnetite's sessions get a separate account if the proposal below is taken, and magnetite comes last, by hand, with a way back.

What runs today:

- stibnite runs `/Applications/Tern.app`, which updates itself, and serves its sessions from a hand-made launch agent, `~/Library/LaunchAgents/so.stencil.tern.remote.plist`, which runs `tern remote serve --user --state-dir "~/Library/Application Support/Tern"`. It listens on `[::]:8376` with Stencil's relay up. The phone attaches to it over the internet and the home network; no attach from a mesh address was in `~/Library/Logs/tern-remote.log` on 2026-12-22.
- pyrite has Tern 0.9.58 behind the profile link `/nix/var/nix/profiles/tern`, set by the install recipe, and serves no sessions.
- magnetite has no Tern.

Constraints that shape everything below:

- nixbot builds every host and home closure and every package not excluded in `modules/checks/packages.nix`, and what it builds is served by the public cache `cache.scientistexperience.net` (A708).
- Tern's download address names a build id as well as the version, and Stencil's record of each version gives both the id and the archive's sha256 (A701).
- Tern rewrites `settings.json` and saves by rename (A704), so a store symlink there is replaced or breaks.
- `tern remote serve` uses Stencil's relay `my.omp.sh` unless given `--relay none` (A702), and Tern, not sshd, checks the attaching key (A703).
- A Tern that runs from a directory it cannot write, such as the Nix store, takes no update; on a Mac Tern swaps its own bundle in one step, because an app path left empty even briefly makes macOS forget the app's Local Network permission (A736).
- A session's shell belongs to the session daemon, not to the service that lets viewers in (A737). On pyrite that daemon stays in the control group of the unit that started it, or in a scope of its own where Tern's window started it (A711), which decides the unit's hardening and where its memory limit sits.
- pyrite and stibnite embed their homes in their system configurations, so a home change moves the host's toplevel and arrives with its system deploy.

Tern's source is read at commit fd4e077 (2026-12-20), the day 1.0.1 was built from commit 5803524; paths below `app/` and `lib/` name files in that source.

Facts of the design: pyrite's session host runs as a NixOS unit under the person's account with `--user`, not Tern's root system service; magnetite is a session host, headless; the change is tracked in Linear project `workstation-parity`.

## Goals / Non-Goals

**Goals:**

- Tern on Linux as an ordinary pinned package that arrives with each deploy, and on the Macs as a declared app that the person updates when they choose.
- One data record per host saying viewer and session-host roles.
- Viewer settings held declaratively in a file Tern may rewrite, with each key's ownership chosen.
- Session services on stibnite and pyrite that accept attaches over the mesh only, with the relay off, and whose restart ends no session.
- Each Tern credential registered for rotation in the commit that creates it or first declares it.

**Non-Goals:**

- Enabling magnetite (a separate change, part 3).
- Building Tern from source.
- Namespace VMs or other burst nodes as session hosts (`attach-burst-nodes-over-ssh`); only room for them in the options and data.
- Carly's memory link, sync job and transcript copy, which read this change's paths.
- A post-quantum mesh link for the phone, whose mesh client has none.
- Delivering a Tern settings file to magnetite's session account, which has no home here until part 3 chooses the account.

## Decisions

### D1: On Linux, Stencil's prebuilt archive as an ordinary package

- **Choice**: `pkgs/by-name/stencil-tern/package.nix` fetches `Tern-<version>-linux-x86_64.tar.gz` with `fetchurl` from `https://build.stencil.so/d/tern/<build id>/`. `pin.json`, read through `lib/pins.nix`, holds `version` and two single values, `build` (the build id) and `sha256`, which the updater reads from Stencil's record of that version, `https://build.stencil.so/api/products/tern/versions/<version>/linux-x86_64`; `/latest/linux-x86_64` names the newest version. The package is null on every system but `x86_64-linux`, `meta.license` is MIT and `meta.mainProgram` is `tern`. Renovate proposes each bump.
- **Rationale**: Tern then reaches a Linux host the way every other program does, with a rollback that carries it. The build id is a separate pinned value because the address cannot be formed from the version alone. The package is `stencil-tern`, not `tern`, because nixpkgs already has an unrelated `tern`, and a by-name package of that name would shadow it in every host's package set through the overlay.
- **Alternatives considered**: building from source (a large Rust workspace, for a binary Stencil already publishes); an archive added to each host's store by hand (needed only while the download required an account).
- **Boundary**: vendored versus first-party. The archive is Stencil's binary; the derivation that unpacks and wraps it is first-party. Nothing here shows that the archive corresponds to the published source. The hash and the archive come from the same vendor, so the pin fixes and makes reviewable what each version is; it does not prove where it came from.
- **Cost**: the package's closure is 1.7 GB, because the one binary is also the window and its wrapper names WebKitGTK, GTK, GStreamer and `perf`. Magnetite's system already holds the first three, so there it adds about 400 MiB, 368 MiB of them Tern itself (measured 2026-12-22 on 1.0.1). Whether the serving process runs without them is not tested; a second output without the window's libraries would be a later change.

### D2: Built by CI and served by the public cache

- **Choice**: `stencil-tern` leaves the exclusion list in `modules/checks/packages.nix`, so `checks.x86_64-linux.package-stencil-tern` builds it like any other package, with its size class declared beside the others.
- **Rationale**: a bump that no longer unpacks fails on its own pull request, and hosts download the package rather than build it. The MIT licence permits the cache to serve it.
- **Removed**: the fleet obligation `ternInNoPackageList`, the `tern-install` package, app and recipe, and their cases in the check `tern`. Each only kept the closed-beta binary out of a closure or put it on a host without one.

### D3: Host data in `modules/lib/tern.nix`

- **Choice**: `flake.lib.tern.hosts.<name> = { viewer = bool; sessionHost = null | { fingerprint = null | "SHA256:…"; }; }`, with pyrite `{ viewer = true; sessionHost = { fingerprint = null; }; }` and stibnite `{ viewer = true; sessionHost = null; }`. stibnite's `sessionHost` is set in the commit that declares its launch agent (D9), with the fingerprint read on its own console. Magnetite has no record until part 3, where adding it is the reviewed act. Keys are names, not references into `flake.fleet.hosts`, so a machine with no NixOS configuration here (reached over an SSH forward) can hold a record. The phone has no record: nothing here configures it.
- **Rationale**: one place says who serves and who views; the viewer aspect reads roles from it.
- **Alternatives considered**: fields on the host registry record (would force a burst node into the registry).

### D4: The viewer aspect, its paths and its package

- **Choice**: a home-manager aspect `tern` (`modules/home/tern/default.nix`) with read-only options `vanixiets.tern.configDir`, `stateDir`, `cacheDir`, `carlyDir`: on darwin all under `~/Library/Application Support/Tern` except `cacheDir = ~/Library/Caches/Tern`; on Linux `$XDG_CONFIG_HOME/tern`, `$XDG_STATE_HOME/tern`, `$XDG_CACHE_HOME/tern` and `$XDG_CACHE_HOME/tern/carly` (A709). It declares settings (D5) and plugins (`vanixiets.tern.plugins`, empty by default, linked into `<configDir>/plugins/`).
  It takes `osConfig ? null` and treats a null `osConfig`, as in a standalone home, as a host with no record, so it delivers nothing there; a host whose record has `viewer = false` gets no viewer keys.
  A session host's account takes the host-side key `shell`; on pyrite viewer and host keys share one `settings.json`. Nothing delivers magnetite's: its session account is part 3's to choose.
  On a Linux viewer the aspect installs `stencil-tern` through `home.packages`, and its desktop entry runs that package. On a Mac it names no package (D8).
- **Fingerprints**: a viewer pins session-host keys in `known_hosts` in Tern's configuration directory, and `tern remote trust HOST[:PORT] SHA256:…` adds one (A705). Tern writes that file itself, so the aspect does not manage it; the person runs `tern remote trust` with the recorded fingerprint before the first attach.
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
| `agents.auto_acp` | `true` | declared; typed `claude`, `codex`, `copilot`, `agy` and `vibe` open in Tern's chat, and `tern plain <command>` opens the agent's own interface | every viewer |
| `agents.notify_turn_finished` | `true` | declared; the macOS notification permission stays a manual grant in System Settings | every viewer |
| `font_size` | `15` | declared, fleet-wide default with a per-host override (`vanixiets.tern.fontSize`) | every viewer |
| `shell` | `"fish"` | declared; the login shell stays zsh | session hosts only |
| `file_tree.width` | Tern's | `appOwned` | every viewer |
| `git.inspector_width` | Tern's | `appOwned` | every viewer |
| `notifications`, `notification_filters` | none | not declared; absent from the live file | — |

  Every activation rewrites the file as the declared settings plus the `appOwned` paths; any other key Tern has added since is dropped and named on stderr.
  So a setting changed only in Tern's window reverts at the next activation unless it is declared or made `appOwned`, and that stderr report is how a new key is noticed and classified into this table.
  `share_sessions` is one such key: it is on by default, and `tern remote serve --user` refuses to start while it is off, so switching sharing off in Tern's window lasts only until the next activation.
- **Alternatives considered**: `home.file` symlink (Tern's rename-on-save replaces it, A704); leaving the file to Tern (settings drift per host).
- **Boundary**: source versus delivered; the declared file is generated, the delivered file is co-owned by Tern for the `appOwned` keys only.

### D6: The session module, written in part 2 from an observation

- **Choice**: `flake.modules.nixos.tern-remote` in `modules/nixos/tern-remote.nix`, options under `vanixiets.ternRemote`: `enable`, `package` (default `pkgs.stencil-tern`), `user` (the serving account), `uid` (that account's user id, by default the one the configuration declares), `listenAddress` (default the host's address on the tincr interface `tinc-vanixiets`, `flake.lib.mesh.interface.nixos`, the address behind `<host>.vanixiets.internal`), `port` (default 8376, Tern's own default), `relay` (enum `[ "none" ]`), `authorizedKeysFile` (in the store or under `/etc`, so that nothing running as the account can add a key to it), `memoryMax`.
  A system unit `tern-remote`, with `User=` set to `user`, not a user unit, so it needs no lingering, runs `<package>/bin/tern remote serve --user --listen <listenAddress>:<port> --relay none --authorized-keys <authorizedKeysFile>`.
  There is no option naming accounts that may log in: with `--user` Tern serves the account it runs as and no other, and `tern remote serve` has no `--allow` argument; it exits with status 2 on one (`app/tern/src/daemon/remote/serve.rs`).
  `networking.firewall.interfaces.tinc-vanixiets.allowedUDPPorts` holds the port; no other interface, ZeroTier's included, and no global list.
  `MemoryMax` sits on the unit, because the daemon it starts and every shell stay in its control group (A711), and `MemorySwapMax=0` beside it. Without the second a program past the limit is not stopped but grows on into swap, which on pyrite is zram, compressed memory of the same host. `OOMPolicy=kill` ends the whole group when the limit is reached, rather than one process of it, and the unit then starts again: one runaway program ends every Tern session on the host. There is no `MemoryHigh`: with swap closed to the group it only slows the sessions down before they end. A daemon Tern's window started runs in its own scope, so the module gives the same three settings to that scope through a drop-in for the unit-name prefix `app-so.stencil.tern.daemon-`; an account has one daemon at a time, so one of the two limits holds all its sessions.
  The unit carries no sandbox: `NoNewPrivileges`, `ProtectSystem` or an empty capability set would bind every shell in it. Sessions are confined by the account alone.
  The unit sets `XDG_RUNTIME_DIR` to `/run/user/<uid>` and wants `user-runtime-dir@<uid>.service`, which creates that directory for an account that is not logged in; without the variable the service would start a second daemon and a viewer elsewhere would not see the sessions open in the window (A711). `ExecStartPre` tests that the serving account owns the directory, so a `uid` that is not the account's fails the first start. On pyrite the person's account lingers, so its directory outlives a logout; for an account that does not linger, the directory and a file in it were still there 90 seconds after its last login ended while a unit wanted it (`logs/serve-tern-sessions-across-hosts/pyrite-logout-long-20261222-022539.log`).
  The options take an address and a key file rather than a fleet host, so a node with no NixOS configuration here, reached over an SSH forward, can be described by the same values later.
- **Rationale**: the person's account and not root; tincr because a viewer on a Mac reaches session hosts by their `*.vanixiets.internal` names, macOS Local Network privacy refusing ZeroTier's `feth` interface to Nix-built clients; the sandbox and the session promise cannot both be had, since sessions are the unit's children (A711). Observed on pyrite: the prefix drop-in's settings, `OOMPolicy=kill` among them, applied to a scope of that name (`logs/serve-tern-sessions-across-hosts/pyrite-memory-limit-20261222-021744.log`); a program that outgrew `MemoryMax` with swap closed took every process of its unit with it, after which the unit was started again (`logs/serve-tern-sessions-across-hosts/pyrite-memory-kill-20261222-021830.log`), and every process of its scope; and with swap open the same program was not stopped, 200 MB of it going to swap (`logs/serve-tern-sessions-across-hosts/pyrite-limits-and-logout-20261222-022421.log`).
- **Alternatives considered**: Tern's root system service (runs as root); a user unit with lingering (state outside the system configuration); sshd forwarding only (Tern checks keys itself, A703).

### D7: The unit runs the package, and its restart ends no session

- **Choice**: `ExecStart` names the package directly, so a deploy that moves Tern moves the unit and a rollback takes it back; no version is compared at start, because the unit and the binary come from the same closure. The unit sets `KillMode=process`, as Tern's own user unit does (`app/tern/dist/tern-remote-user.service`).
- **Rationale**: a new Tern version changes the unit, so a deploy restarts it. systemd's default kills every process left in the unit's control group, the session daemon and every shell among them (A737); `KillMode=process` stops the serving process only.
- **Consequence**: after a deploy that moves Tern, the session daemon and every shell keep running the old binary until those sessions end or Tern hands them to the new one, which on magnetite could take weeks. For an ordinary bump that is intended. A bump that fixes a fault in the daemon is not in effect until the old daemon stops, so such a bump is followed by `systemctl kill tern-remote`, announced first because it ends every session: it signals everything in the unit's control group, and the unit's restart brings up the new version. It does not reach a daemon outside that group, such as one Tern's window started on pyrite; that one ends with Stop Sessions in Tern's tray menu. Tasks 8.2 and 8.7 observe what a restart does to a session on pyrite.
- **Boot order**: the unit binds the mesh address, which exists only once tincr is up. It sets `Restart=always` with a delay and `StartLimitIntervalSec=0`, so it keeps trying however late the mesh comes up; a failed bind makes `tern remote serve` exit with an error (`app/tern/src/daemon/remote/serve.rs`). It needs no ordering after tincr, which would not show that the address is there.
- **Check**: `checks.x86_64-linux.tern-remote` evaluates the module and judges the unit, its restart settings, the firewall and the limits, with one mutant per judged property.

### D8: On the Macs, Homebrew's cask, with Tern updating itself

- **Choice**: the cask `stencil-tern` in the Homebrew casks of each darwin host whose record says viewer, which today is stibnite. `modules/darwin/homebrew.nix` has `upgrade = false`, so an activation never replaces the app; Tern's own updater does, when the person restarts it to update or quits it with an update ready (A736).
- **Rationale**: replacing the app ends the program in every pane. Tern restored every pane by itself after the updates of 2026-12-20 and 2026-12-21 on stibnite, but it restarted the programs in them, so the person at the Mac should choose when.
- **Alternatives considered**: a Nix-built app through `environment.casks`. `modules/darwin/casks.nix` deletes the app and copies the new one, which leaves the path empty for a moment and loses the Local Network permission (A736), and it would replace the app during a deploy.
- **Hazard**: the cask's uninstall step unloads `so.stencil.tern.daemon` and quits Tern, which ends every session (A739). It runs on `brew uninstall`, on `brew upgrade --greedy`, and at an activation whose cask list lacks an installed cask, because `cleanup = "uninstall"`. So the existing app is handed to Homebrew only together with the activation that declares the cask, never before it.
- **Handing over the existing app**: `/Applications/Tern.app` is already there, and Homebrew refuses to install over it unless told to adopt it. The step is untested. It waits for the person's explicit go, and is done when the app and the cask hold the same version, so that nothing is replaced.

### D9: stibnite's service becomes a declared agent on the mesh

- **Choice**: a declared launch agent runs `/Applications/Tern.app/Contents/MacOS/tern remote serve --user --state-dir "<stateDir>" --listen [<stibnite's mesh address>]:8376 --relay none`.
  It keeps three things of the hand-made agent. The label `so.stencil.tern.remote` and the file `~/Library/LaunchAgents/so.stencil.tern.remote.plist`, because Tern reads that file to restart the service after it updates itself. The state directory `~/Library/Application Support/Tern`, because it holds the host key the phone has pinned.
- **Constraint on how it is declared**: Tern looks in that file for the program followed by the separate words `remote` and `serve` (A738). home-manager's `launchd.agents` rewrites a command into a single shell string or a launcher script, in which Tern finds neither, so the service would keep running the replaced build after each update. The agent is declared by a route that writes `ProgramArguments` unchanged.
- **Two preconditions**: the phone has been seen in `~/Library/Logs/tern-remote.log` attaching from its mesh address, and the person has given an explicit go for the step. With the relay off and only the mesh address bound, a phone that cannot attach over the mesh cannot attach at all.
- **Declared by**: an activation step of its own (`modules/home/tern/session-agent.nix`), which compares the arguments of the job launchd has loaded with the declared ones and fails when they do not match. It runs after every other step, so its failure costs only this service.
- **Way back**: the hand-made file is kept beside the change's evidence until the phone has attached to the declared agent.
- **Also in the same commit**: stibnite's `sessionHost` record with its fingerprint (D3), its host key's rotation entry, and, through the record, `shell = "fish"` in its Tern settings (D5).

### D10: What protects each attach path

Tern's host keys are post-quantum (Ed448 with ML-DSA-44), but its key exchange is classical (A707), so whether recorded traffic stays private rests on the mesh link beneath it (A706).

| Path | Mesh link | Against traffic recorded now and decrypted later |
|---|---|---|
| between stibnite, pyrite and magnetite | post-quantum hybrid (`x25519-mlkem768`) | as strong as OpenSSH's default exchange |
| phone to any session host | classical | weaker than OpenSSH's default exchange |

The phone's mesh client cannot take the post-quantum exchange, and `modules/lib/hosts.nix` refuses the setting on a phone.

### D11: Verification without a whole-fleet diff

- **Choice**: pyrite's and stibnite's toplevel drvPaths before and after the package commit (stock Nix): pyrite's moves by the package, its desktop entry and the removed obligation's absence; stibnite's by nothing. The checks `package-stencil-tern` and `tern` pass, and in part 2 `tern-remote`. The whole-fleet comparison is skipped because nothing else imports what this change adds.

### D12: Who sees an attach

A Tern attach gives a shell as the session account without passing sshd.
The fleet records every login sshd accepts off the host and alerts on one whose key is not declared (`SshLoginWithUndeclaredKey`); neither sees a Tern attach, on any of the three hosts.
The declared authorized-keys file decides who may attach on a Linux session host, but nothing there reports who did.
What would close the gap is Tern's own log, which names the key's fingerprint, the source address and the account of every login, shipped as rows like sshd's and judged against the declared attach keys by the same kind of rule.
On the NixOS session hosts `journald/tern-attach` now ships each such line into `devloop.login_event` with method `tern`, and `TernAttachWithUndeclaredKey` judges it against `flake.lib.tern.attachEnvelope`. That is a condition for magnetite (condition 8). On stibnite the attach log stays on the host, and that gap is accepted.

### D13: The keys that may attach, and how one is withdrawn

- **Choice**: the windows on stibnite and pyrite attach with the person's present login key (RSA 4096, in Bitwarden), accepted on those two hosts alone; the phone attaches with the Ed25519 key its Tern app made, used for Tern alone. No key is created for the windows.
- **Why the login key adds no reach there**: sshd on both hosts accepts it for the same accounts, without options on its line, and both accounts have sudo without a password. On pyrite sshd's effective settings (`sshd -T`) hold no forced command or limit on users; on stibnite only its configuration files were read, not the effective settings. sshd listens there on every network, Tern on the mesh address only. What Tern asks the key to sign is an SSHSIG in the namespace `tern-auth@stencil.so`, bound to the connection (`lib/net/src/proof/ssh.rs`, `app/tern/src/daemon/remote/profile.rs` at commit fd4e077), which sshd does not accept as a login. Any program running as the person can use the key while the vault is unlocked, over Tern as over ssh today.
- **How the lists are kept**: `attachLinesOf` computes a host's keys file from `loginKeys.current`, where the host's record sets `acceptsLoginKey`, and from `attachKeys.phones`. So replacing the login key, or moving it to hardware, moves Tern with it. The check `tern-remote` names the two hosts where a login key may attach and fails on any other, magnetite included, and fails on a phone's attach key that is also a login key, because everything in `loginKeys` is authorized for ssh and for root. The file is in the store, so nothing running as the account can add a key and Tern's pairing cannot either.
- **What it costs**: ssh and Tern are withdrawn together, and the attach record tells the two computers apart by address, not by key. A use of the login key through Tern does not appear in sshd's record: pyrite's attach record holds it, and on stibnite only the service's own log does (D12), a gap that therefore covers the login key too.
- **Rejected for the windows**: a second key in the vault, which adds a credential with the same reach; the Ed25519 key Tern makes per computer, which any program in the login session on pyrite can read and copy; and a FIDO key on the YubiKeys, since the kinds Tern and OpenSSH accept are Ed25519 and P-256 and no new design rests on a 256-bit curve. The planned hardware-held login key reaches Tern through `loginKeys`.
- **At most 16 keys count**: Tern offers every key of the agent, and a host examines the first 16. In a trial on pyrite an RSA 4096 key was accepted as the 16th offered and refused as the 17th. Tern reads `IdentityAgent` and `IdentityFile` from the ssh configuration but not `IdentitiesOnly`, so it cannot be told to offer one agent key: the login key has to be among the vault's first 15 keys, since a computer's own Tern key is offered before them.
- **What a key reaches**: a session host's record names its account and whether a session reaches root (`reachesRoot`), and the module's assertion refuses `reachesRoot = false` for an account in wheel or the docker group, named by a sudo rule, or trusted by the Nix daemon. Each key has a rotation entry that says so.
- **The phone's key is an exception**: Ed25519 is below the strength the person's login keys were moved to, and Tern's Android app keeps the key unencrypted in its own storage (`app/tern/src/device.rs`, `lib/secrets`, `lib/platform/src/android/secrets.rs` at commit fd4e077), which Android's backup includes unless an app opts out, and its manifest does not.
- **Withdrawing a key**: Tern reads the keys file at every new sign-in and does not end a connection that is already open. So: remove the line, deploy each session host, end the sessions there (`systemctl kill tern-remote`, and Stop Sessions for a daemon the window started), and read back a refused attach. That ends every session on the host. A lost phone means withdrawing its Tern key and its ssh key together.
- **New versions**: an agent reads each `stencil-tern` bump, the release's notes and the session daemon's changed files, before the first deploy that carries it.

## Risks / Trade-offs

- [Risk] Stencil withdraws a build or its version record changes shape → Mitigation: the fleet's cache keeps what it built, and the updater's pattern fails its pull request instead of writing a wrong value.
- [Risk] A restart of the session unit ends sessions → Mitigation: `KillMode=process`, judged by a mutant, and observed on pyrite before magnetite is enabled.
- [Risk] A sandbox added to the unit later breaks sudo and home writes in every session, or a session runs outside the unit and its memory limit → Mitigation: the check `tern-remote` reports a sandbox option on the unit and a window-started daemon's scope without the unit's limits.
- [Risk] On pyrite, a session daemon that Tern's window started is outside the session unit, so one host can show both placements → Mitigation: task 8.1 observes each case.
- [Risk] The mesh address does not exist yet when a service starts → Mitigation: on Linux the unit retries without a start limit (D7), judged by a mutant; on stibnite launchd's `KeepAlive` starts it again.
- [Risk] A Tern attach by a stolen or undeclared key raises no alert, because it never passes sshd → accepted on pyrite and stibnite with the gap stated (D12); closed before magnetite is enabled.
- [Risk] A fixed session daemon is installed but the old one keeps running → Mitigation: D7's act after such a bump.
- [Risk] Homebrew's uninstall step ends every session on stibnite → Mitigation: D8's order, and no `--greedy` upgrade while sessions run.
- [Risk] stibnite's move to the mesh locks the phone out → Mitigation: D9's first precondition and its way back.
- [Risk] Tern adds a settings key that activation then drops → Mitigation: activation names it on stderr; classify it into D5's table.
- [Trade-off] The phone's paths are classical → accepted until its mesh client has a post-quantum exchange.
- [Trade-off] Until D9 is done, stibnite accepts attaches from outside the mesh and through Stencil's relay, still only with a listed key → accepted for that time, because closing it first could lock the phone out.
- [Trade-off] Fingerprints are trusted on first use unless read from the console → accepted; part 2 reads them from the host's console or a trusted SSH session only.
- [Trade-off] Tern on the Macs is not pinned → accepted; the person chooses when it changes.

## Migration Plan

Part 1 creates no credential and starts no unit.
The package commit reaches pyrite with its next deploy; afterwards the old profile link and its generations are deleted there by hand, because nothing uses them.
A Tern already running on pyrite keeps its version until its session daemon restarts.
The cask reaches stibnite at an activation the person has agreed to, after the two versions match (D8).
Rollback on Linux is the previous generation. On a Mac, Tern itself offers to go back to the build it replaced.

Part 2, on pyrite; the observations need only a test key, and enabling waits until the keys that may attach are decided:
1. Observe on pyrite, with `tern remote serve` run by hand from the package, where a session's shell runs (its control group) and whether it can write the home and run sudo; record the command and its output in a log under `logs/` as A711's evidence.
2. Show, from stibnite's Tern.app, that an attach with a key not in the authorized-keys file is refused by pyrite and that a listed key is accepted; record the commands and their output in a log as A703's evidence.
3. Write `tern-remote` and its check from step 1.
4. Set up the keys that may attach as decided, each new one with its `flake.secretRotation` entry in the same commit.
5. Import and enable `tern-remote` on pyrite; first start makes the host key; read its fingerprint on pyrite's console, record it in `modules/lib/tern.nix`, and add the host key's `flake.secretRotation` entry (class `host-identity`, store outside, procedure `unrecorded` until run once, `tern` added to the class description in `modules/lib/secret-rotation/classes.nix`) in the same commit; each entry is brought to the person with what it reaches.
6. Deploy pyrite and read every alert posted since.
7. Attach from stibnite and from the phone, and restart the unit under a running session.
8. Record in the verify step what steps 6 and 7 showed, a stop at the memory limit, and one revocation.

Part 2, on stibnite, independent of pyrite: on the person's go, the declared agent, with a declared read-only keys file, replaces the hand-made one (D9), and the phone attaches over the mesh at that step. Until then the service reads `~/.ssh/authorized_keys`, to which anything running as the person can add a key that attaches through the relay.

Part 3 enables magnetite after pyrite's steps 6 to 8 have been observed.
The numbers are those of the first version of this plan, kept so that reviews can refer to them.
Its conditions 1 and 3 kept a closed-beta binary out of the public cache and out of magnetite's closure; the licence and D2 ended that reason, and they are removed.
What stands in their place is a fact, not a condition: magnetite will run the vendor's binary, and nothing shows that it corresponds to the published source (D1).

- Condition 2: what the daemon calls out to with `--relay none`, and what it accepts before authenticating, are established. Its self-update no longer needs establishing: a Tern in the Nix store takes no update (A736).
- Condition 4: a hard `MemoryMax` on the slice where sessions run, killed on exceeding it; evaluations in sessions only through the lock-wrapped `nix-eval-jobs`, builds through `nix-build-locked`.
- Condition 5: the session account is decided and recorded. If it is the separate account proposed below, what each service listening locally on magnetite lets it do is listed first, and that it is not in wheel, is not in the daemon's trusted users and reads no sops secret is asserted, with a mutant.
- Condition 6: the unit binds the tincr interface only and the firewall opens the port on no other interface, asserted, and checked once from outside the mesh.
- Condition 7: deployed by hand with the previous generation kept; removable by a direct deploy from a workstation without a working Tern session or queue.
- Condition 8, before enabling if magnetite's sessions run as an account that reaches root, and as its own later step if they do not, since such an account cannot alter the host's own journal: every attach magnetite accepts is recorded off the host and judged against the declared attach keys, as sshd's logins are (D12).

Part 3 also adds magnetite's record to `flake.lib.tern.hosts` with `viewer = false`, delivers its session account its `shell` key, places no attach key on magnetite, and shows an attach from the phone.

## Open Questions

- Whether Tern's window can use the vault key as the vault stands. Tern offers at most 16 keys (`MAX_KEYS`, `lib/net/src/proof/join.rs`), in the order the agent lists them, and does not choose among agent keys by `IdentityFile`; the person's vault offers 26. Items archived in Bitwarden are not offered.
- Which account magnetite's sessions run as, and whether it lingers, which decides whether its runtime directory is certain to outlive its last login (D6). Proposed: a separate account, not in wheel, not a Nix trusted user and reading no sops secret. Enabling magnetite waits on it.
- Whether magnetite's Tern settings and state need a home there, which depends on the account.
- Whether each host's Tern state directory (`stateDir`, holding the host key) is backed up.
- What the daemon contacts with the relay off, and what it accepts before authenticating.
