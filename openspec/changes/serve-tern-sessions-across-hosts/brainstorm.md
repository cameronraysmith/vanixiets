<!--
Raw capture. This change was not explored in an interactive brainstorming session.
Its design was settled beforehand from first-hand observation of Tern 0.9.44 on stibnite,
reads of the repository, and two reviews; the decisions below record that design as it stands.
Decisions the person took are stated as facts of the design; questions still open are marked open
and repeated in design.md's Open Questions.
-->

# Tern sessions across hosts: decision log

## Background

Tern is Stencil's terminal, in closed beta, version 0.9.44 at the time of writing.
It has a window (the viewer) and a daemon that keeps terminal sessions alive; `tern remote serve` lets one host keep sessions that a viewer on another host attaches to, over QUIC, after checking an SSH key.
The person uses Tern on stibnite today, installed by hand, with settings changed in its UI.
The person wants sessions that outlive a laptop's lid: sessions kept on pyrite and on magnetite, attached from stibnite's and pyrite's windows.

## Observed facts

- The 0.9.44 archives were downloaded through a signed-in Stencil account and checked against the release page: `Tern-0.9.44-linux-x86_64.tar.gz` sha256 `e1cc5e2f7de679df25d1c4155d9c64141281c3a7a02708d0fb9cc187c9e82847` (SRI `sha256-4cxeL33med8l0cQVXZxkFBKBw6egJwjQ+5zBh8noKEc=`), `Tern-0.9.44-macos-arm64.zip` sha256 `40b1f19bcc99c85bcf8cdc8508529ce6e2e1742a10c71405af6dda5944e005b9`, `Tern-0.9.44-macos-arm64.dmg` sha256 `b70b05a3904db5cb28b952656f7f83f92e51b0cdbec610ac7a54107d3b5b1d72`.
- A signed-in build URL redirects to an unauthenticated download address that names a build id; a build id or download address is never committed.
- A Tern pane cannot read `~/Downloads` on macOS: privacy refused `tar` there.
- macOS paths: configuration and state in `~/Library/Application Support/Tern/` (`settings.json`, `plugins/`, `host_key`, `host_cert.der`, `carly/`); cache in `~/Library/Caches/Tern/` (Carly transcripts under `carly/main/sessions/`).
- Linux paths: `$XDG_CONFIG_HOME/tern` and `$XDG_STATE_HOME/tern`; where `carly/` and the cache live on Linux is unobserved.
- Tern rewrites `settings.json` itself and saves files by rename.
- `tern remote serve` falls back to Stencil's relay (`my.omp.sh`) unless given `--relay none`.
- Tern checks the attaching SSH key itself against the file `--authorized-keys` names (default `~/.ssh/authorized_keys`); PAM only opens the session.
- Viewer-side settings keys include `prompt_style`, `prompt_parts.*`, `notifications`, `notification_filters`; the host-side key that matters here is `shell`.
- `tern new` takes no host argument; choosing the host is a window action ("New session on host…").
- tincr uses its post-quantum key exchange on a link only where both ends are `meshCrypto = "pq"`; pyrite is, stibnite is not yet, so stibnite-to-pyrite Tern traffic is classical QUIC inside a classical tincr tunnel, weaker against record-now-decrypt-later than OpenSSH's default post-quantum hybrid exchange.
- The fleet's binary cache is publicly readable, and the build service builds every host and home closure and every package not on the `modules/checks/packages.nix` exclusion list, so anything in those closures reaches the public cache.
- stibnite's live `settings.json` holds, with no secret or token in it: `theme`, `tabs`, `prompt_style`, `prompt_parts` (`palette`, `layout.left`, `layout.right`), `git.diff_wrap`, `git.path_tree`, `git.inspector_width`, `file_tree.width`, `carly.model`, `agents.notify_turn_finished`, `font_size`.

## Decision chain

Q1. How is the Tern binary obtained, given it is closed beta?
Decision: a `requireFile` package pinned to version 0.9.44 and the archives' hashes; the archive is added to a host's store by hand.
Rejected: fetching from a URL (needs a build id and sign-in, never committed); vendoring the binary (redistribution).

Q2. How does the binary stay out of the public cache?
Decision: no Tern store path in any closure the build service builds.
The package is on the `packages.nix` exclusion list with its reason.
Superseded (see "Revision after review"): the session unit names the package's output path as a string with its context discarded, guarded by `ConditionPathExists`, and an assertion with a mutant shows the unit's text carries no string context and no package list holds Tern.
Superseded: an install recipe realises the pinned path on one host, with no remote builder, and registers a GC root; it now sets the profile link below and refuses a Mac.
Now: the unit runs the root-owned profile link `/nix/var/nix/profiles/tern` that the install recipe sets, checks the installed version at start, and takes nothing from the package but its version string; a fleet obligation keeps the package out of every declared package list.
Rejected: building it in CI behind a private cache (no private cache exists; the closure would still name it).

Q3. Under which account does the session host run?
Decision: pyrite's session host is a NixOS unit under the person's own account running `tern remote serve --user`, not Tern's root system service.
Open: the account sessions run as on magnetite, either a separate account not in wheel, not a Nix trusted user and reading no sops secret (recommended), or the admin account; enabling magnetite waits on it.

Q4. Which hosts take part?
Decision: pyrite as viewer and session host, magnetite as session host only (headless, no window, no Carly), stibnite as viewer; magnetite's record is added with part 3, not in this change.
The host data must also hold a host with no NixOS configuration here, reached over an SSH forward, so a later burst node can join without a reshaped schema; burst nodes themselves are out of scope.

Q5. How are settings held, given Tern rewrites the file?
Decision: through `managedConfigs` (a real file rewritten at each activation from the declared settings plus the `appOwned` paths), never a store symlink.
Per-key choices:
viewer, every viewer: `theme` "System", `tabs` "Vertical", `prompt_style` "starship", `prompt_parts` { `palette` "catppuccin", `layout.left` [dir, vcs, go_version, node_version, virtualenv, rust_version, command_execution_time, background_jobs, direnv, vi_mode, context, kubecontext], `layout.right` [] }, `git.diff_wrap` true, `git.path_tree` true, `carly.model` "@default", `agents.notify_turn_finished` true (the macOS notification grant stays manual);
viewer default with a per-host override: `font_size` 15;
host side, session hosts only: `shell` "fish" (login shell stays zsh);
left to Tern as `appOwned`: `file_tree.width`, `git.inspector_width`;
not declared: `notifications`, `notification_filters` (absent from the live file).
Consequence: every activation drops and names on stderr any key Tern added since; a key changed only in Tern's UI reverts at the next activation unless declared or `appOwned`, and the stderr report is how a new key is noticed and classified.

Q6. Network reach?
Decision: the session host listens on the mesh only; the firewall opens its port on the mesh interfaces only, after `modules/system/mosh.nix`; `--relay none` always.
Accepted limit: Mac-to-pyrite is classical until stibnite's mesh link is post-quantum.

Q7. Credentials?
Decision: none in the first part.
A Tern-only SSH attach key (in Bitwarden, approved per signature, the only key in the `--authorized-keys` file) and each session host's Tern host key are new standing credentials, held until the fleet secrets frame is decided; each then goes to the person as a `flake.secretRotation` entry naming what it reaches.
Fingerprints are trusted on first use unless read on the host's console or a trusted SSH session; a fingerprint is never taken from the first Tern connection.

Q8. Verification?
Decision: targeted evaluations of pyrite's and stibnite's toplevel and home drvPaths before and after, the module's assertion check and its mutant, and a query that pyrite's toplevel closure holds no Tern path; no whole-fleet drv-diff, because the diff would name every importer and the module is imported by none.

Q9. Slicing?
Decision: part 1 here creates no credential and enables nothing; part 2 enables pyrite and adds host-key and attach-key entries, held; magnetite is enabled by a separate later change after pyrite has run for a stated period, under seven conditions.

## Open

- The magnetite session account (Q3).
- Whether each host's Tern state directory, which holds its host key, is backed up.
- Where Tern on Linux keeps its cache and Carly's data.
- What the daemon's self-update does, what `--relay none` still calls out to, and what it accepts before authenticating (a magnetite condition).
- Where a viewer reads pinned host keys from.

## Revision after review

A review of the first draft found the unit's sandbox and the promise of a usable session incompatible until it is known where Tern places a session's shell; that is now an open assumption settled by observation on pyrite, and the session module and its check moved from part 1 to part 2, behind that observation.
The unit no longer names the package's output path with its context discarded, which would go stale silently when nixpkgs moved the path; it runs a root-owned profile link the install recipe sets, `/nix/var/nix/profiles/tern`, and checks the installed version at start, failing loudly.
The guard against Tern in a closure is split: in part 1 a fleet obligation that no host's declared package list holds Tern, judged in every machine check; in part 2 an assertion that the module names no Tern package; the `requireFile` source failing any build on nixbot is the end-to-end backstop.
The viewer reaches session hosts over tincr, by their `*.vanixiets.internal` names, because macOS Local Network privacy refuses ZeroTier's `feth` interface to Nix-built clients; the port defaults to Tern's 8376.
Part 3 waits on 14 days of pyrite serving sessions with no failed unit and no missed attach, recorded in the verify step.
