# Omnigent clan service

The `server` role enables the plain Omnigent NixOS module; the `host` role connects a foreground runner to that server's HTTPS domain.
Magnetite is the only server and the always-on co-located host; stibnite is the Darwin host, and pyrite is the third host, an intermittently available NixOS laptop.
Each host requires exactly one server in its instance.
On NixOS, `perMachine` imports both plain modules once even when a machine holds both roles.
On Darwin, the host role imports `flake.modules.darwin.omnigent-host`; its legacy agent selects the existing primary user by default.
The legacy host retains its fixed name; dedicated workers use one platform supervisor per worker key within the same clan instance.

The server interface exposes `domain` and `port`.
It uses the confidential Kanidm client `omnigent`, the `kanidm-oauth2-omnigent` environment file, and an instance-scoped cookie generator.
The host interface exposes a nullable `user`, non-secret `environment` values and `extraPackages`, a list of nixpkgs attribute names that defaults to `[ ]`.
Use names such as `"hello"` or dotted paths such as `"python3Packages.requests"`; each platform resolves them against the host's `pkgs` and appends them to the required host and runner PATH.
Names keep the clan role interface JSON-serializable; the plain `services.omnigent-host.extraPackages` option accepts package values directly.

Set `roles.host.machines.<machine>.settings.user` to select an existing account on that machine; the default `null` leaves account selection to the platform.
NixOS selects the unique normal `wheel` user with a Home Manager configuration and requires an explicit user when there are zero or multiple candidates.
Darwin retains `system.primaryUser` as its default.

Pinned Clan treats each machine's inventory `settings` as one non-mergeable value: add `user` inside its existing settings block, or replace the complete block.
An independent module cannot add only `settings.user` beside an existing machine settings definition.
The inventory declares no host environment: Atomic's state selectors belong to its ACP command (below), not to the host.

The NixOS host supplies the same environment through both `systemd.services.omnigent-host.environment` and `serviceConfig.Environment`.
The S3 contract inspects the latter, but pinned nixpkgs renders the former directly into unit text rather than populating that key (`nixos/lib/systemd-lib.nix:779-793`).
Both carriers derive from one attribute set and use nixpkgs' JSON quoting, so the repeated assignments have identical values.

## Runner state

The NixOS runner reads the selected existing account's credentials; both magnetite and pyrite currently select `cameron`, while stibnite selects `crs58`.
Both platforms derive HOME and working directory from `config.users.users.${cfg.user}.home`; the Atomic ACP command resolves Atomic state from that HOME, and Darwin also uses it for logs.
The aliases map reuses `crs58`'s Home Manager content under `cameron`; it does not rename Unix accounts.

Home Manager enables `programs.omnigent` with the same package and renders `host.name`, the shared ACP definitions and `tui.theme: dark` into writable `~/.omnigent/config.yaml` through `managedConfigs`.
Each activation rewrites the file from the declaration, keeping only `host.host_id` and `server` from the existing file; it must not become a Nix-store symlink, because omnigent rewrites the file in place through a temporary file and rename.
The theme is declared because activation drops undeclared keys: a theme chosen through omnigent's picker or `/theme` would not survive the next deploy, and a file without `tui.theme` makes every session terminal block on the theme picker.

All three hosts use the exact shared `Atomic` / `<atomic-acp store path>/bin/atomic-acp` and `Oh My Pi` / `omp acp` rows from `modules/home/ai/omnigent/acp.nix`.
`atomic-acp` exports `PI_ACP_PI_COMMAND=atomic` and `PI_CODING_AGENT_DIR=$HOME/.atomic/agent` and executes `pi-acp` (`pkgs/by-name/pi-acp`, so no session start fetches from npm).
Both rows disable `omnigent_mcp` and `inject_system_prompt`.
Both rows allow only `DOCKER_HOST` and `CONTAINER_HOST`, which carry no state; see "Container access".

Neither the host environment nor `OMNIGENT_RUNNER_ENV_PASSTHROUGH` carries `PI_ACP_PI_COMMAND` or `PI_CODING_AGENT_DIR`.
Since omnigent 0.23.0 every generic ACP child inherits each name in `OMNIGENT_RUNNER_ENV_PASSTHROUGH`, so a selector placed there would reach omp and point it at Atomic's state.
The `supervision` fleet obligation keeps both out of each worker unit.
`checks.omnigent-acp-spawn-env` runs the packaged omnigent's runner and ACP spawn environment on each NixOS worker's rendered unit environment and settings, then traces the execve of each agent program.
In that trace Atomic's `pi-acp` receives both selectors, while omp and an undeclared generic ACP agent receive neither.
Do not set a conflicting `ATOMIC_CODING_AGENT_DIR`.
Credentials, sessions and host IDs remain local to each runner; never copy state between hosts or publish tokens.

The NixOS module supplies memory limits and `NoNewPrivileges`.
Do not add namespace or mount restrictions that prevent unprivileged bubblewrap from running.
Native sessions are initially unsandboxed; Linux sandboxed sessions need `/nix/store` in `read_paths`, which exposes unrelated store contents and still requires a runtime test.

## NixOS lifecycle

Systemd owns the foreground `omnigent host --server <server-url>` system unit, enabled through `multi-user.target` with `After` and `Wants` on `network-online.target`.
Do not also run `omnigent host enable`, a manual host, or a background daemon.
The required store PATH always contains repository Claude Code and Atomic; llm-agents Codex, Pi and omp; and nixpkgs Bun, Node.js 22, Python 3, tmux, Git, uv and bubblewrap, even with `extraPackages = [ ]`.
It never depends on the user's profile or shell initialization.

Pyrite goes offline on suspend/hibernate and must reconnect automatically on resume or network return without manual restart.
`network-online.target` orders initial boot only; it does not trigger reconnection on resume.
The foreground host's remote reconnect loop repairs outages while the process survives suspend; `Restart=on-failure` and `RestartSec=5` retry nonzero exits.
Five-second retries do not exhaust systemd's default start limit of five starts in ten seconds.
There are no sleep conflicts, suspend hooks or inhibitors, and no network `Requires` or `BindsTo` coupling.
The separate `pyrite-never-sleep` change owns machine sleep policy; this runner neither depends on nor changes that policy and must work whether or not pyrite sleeps.
Authentication expiry is separate from network loss and requires renewed `omnigent login` as the selected user.

## Legacy Darwin lifecycle

Home Manager alone owns `launchd.agents.omnigent-host`, label `org.nix-community.home.omnigent-host`, in the selected user's `user/<uid>` domain.
It waits for `/nix/store` and executes the foreground argv `[ omnigent host --server <server-url> ]` using the configured package's absolute executable.
Do not run `omnigent host enable`, use `--background`, invoke upstream `service_entry`, or install a second plist.
The agent sets `RunAtLoad=true`, `KeepAlive.SuccessfulExit=false`, `ThrottleInterval=5`, and `ProcessType=Standard`.
Launchd's throttle limits respawning; it is not identical to systemd's post-exit `RestartSec` delay.
The user-domain session type may be `Background`, but process QoS must not be `ProcessType=Background`, which can starve runner deadlines.

The explicit store PATH always contains repository Claude Code and Atomic; llm-agents Codex, Pi and omp; and nixpkgs Bun, Node.js 22, Python 3, tmux, Git and uv.
Extra packages follow those requirements, then `/usr/bin:/bin:/usr/sbin:/sbin` supplies native macOS utilities.
Darwin gets no bubblewrap and relies on neither a profile PATH, shell initialization nor `launchctl setenv`.
Both output streams go to `<selected-home>/.omnigent/logs/host/service.log`.
Home Manager creates the private log directory with mode `0700` after `writeBoundary` and `managedConfigs`, before `setupLaunchAgents`.

A sleeping laptop shows offline and reconnects automatically on wake or network return; offline is expected, not a fault.
There is no network-state load restriction or disabled restart.
An expired login after the server's refresh-grant lifetime can cause throttled foreground restart loops, unlike upstream `service_entry`'s permanent-failure exit mapping.
Inspect the declared log and run `omnigent login https://omni.scientistexperience.net` again as the selected user to renew credentials.

`NoNewPrivileges` has no launchd analogue.
`MemoryHigh` and `MemoryMax` have no aggregate process-tree equivalent on launchd; per-process RSS is not a cgroup limit.
Neither changing plist owner nor setting `ResidentSetSize` restores those Linux guarantees.
Availability before first login, after logout/reboot, Keychain access and macOS Background Items approval remain runtime checks, not evaluation guarantees.

## Human activation and acceptance

Follow this order on stibnite after selecting the configured `services.omnigent-host.user`:

1. Inspect any existing `ai.omnigent.host` agent or manually launched host and deliberately retire competing lifecycle ownership without overwriting state.
2. Log in locally with `omnigent login https://omni.scientistexperience.net`, using the same Omnigent identity as magnetite.
3. Preserve and verify vendor logins, Pi's `~/.pi/agent`, Atomic's `~/.atomic/agent` and omp's `~/.omp/agent`; approve credential replacement explicitly.
4. Only after controller gates and independent review, activate the pinned stibnite configuration through the existing workstation process.
   This workflow's deploy phase still targets magnetite; it does not activate stibnite.
5. Inspect `launchctl print user/$(id -u)/org.nix-community.home.omnigent-host`, its argv/environment and the declared log without publishing tokens.
   Verify the writable configuration has name `stibnite` and a distinct persistent `host_id`, and that magnetite and stibnite appear in the authenticated UI.
6. Explicitly select stibnite and test native Claude/Codex/Pi and ACP Atomic/omp turns, Files after Resume, approvals, independent state roots, sleep/network recovery and logout/reboot recovery.
   Record each outcome as human attestation; evaluations and builds do not prove runtime success.

The controller first builds `checks.aarch64-darwin.package-omnigent`, then `checks.aarch64-darwin.darwin-stibnite` locally after the evaluation gates pass.
The Darwin package and magnetite server configuration are unchanged by this extension.

For pyrite, the controller evaluates S8's account, unit, PATH and shared-settings gates, inspects the actual HM activation's declared `omnigent-config` content, and rehearses its render while preserving a seeded runtime `host.host_id`.
It builds `checks.x86_64-linux.nixos-pyrite` once on magnetite, not pyrite; inspecting the rendered YAML must not require another machine build.
Implementation and these gates do not activate pyrite or establish live acceptance.
The current contract's whole-settings G5 override evaluates successfully; the deployment plan records the earlier partial-override failure and its reconciliation.
Controller artifact/build gates and human acceptance remain separate obligations.

Before later human-controlled activation, select pyrite's configured `services.omnigent-host.user` and follow this order:

1. Retire competing manual, user-unit or background host lifecycles deliberately without overwriting local state.
2. Preserve and verify Omnigent login under the same identity as magnetite, and local vendor, Pi, Atomic and omp credentials in that selected user's home.
   Renew login locally if needed; never copy another host's tokens, configuration or host ID.
3. After controller gates and independent review, use the existing pinned `clan machines update pyrite` process targeting `root@pyrite.vanixiets.internal` as a separate human-controlled operation.
   This workflow's deploy phase activates only magnetite, never either laptop.
4. Inspect `systemctl status omnigent-host` and `journalctl -u omnigent-host`, and verify writable configuration name `pyrite` with a distinct persistent `host_id`, without publishing tokens.
5. Record whether pyrite appears online in the UI host list, an explicitly selected pyrite session completes a turn, and pyrite returns online automatically after suspend/resume without manual restart.
   Only human attestation establishes these live outcomes; also test ordinary network loss and return, keeping expired-login failures separate.

## Dedicated-worker inventory

The inventory prepares Cameron and Janette on magnetite and pyrite, and Cameron alone on stibnite.
All five workers are currently enabled; disabled preparation remains covered by platform fixtures rather than the live inventory.
Linux account declarations live in `inventory/services/users/omnigent-workers.nix` and use private-group allocation with locked passwords and `0700` homes.
Their UIDs are pinned per host to each host's existing `/var/lib/nixos/uid-map` allocation, because rootless container access names the worker's user manager and runtime directory by UID; a new host pins a free UID before the worker is first created.
Stibnite declares `omnigent-cameron` with UID/GID `551` and a private `/Users/omnigent-cameron` home, without changing `system.primaryUser`.

On a host that shares one ghq tree (`services.shared-reference-tree`), a participating worker is also a member of the tree's writer group (`ghq`, or `_ghq` on darwin), which grants read access to that tree and nothing else.
A worker with `containers.incus = "restricted"` is also a member of `incus`.
The fleet obligations admit exactly those groups beside the worker's private group and reject any other.

The deployment plan records the operator's allocation approval and separate declared/live collision evidence.
No provider identity, model grant, SSH key or signing credential is inherited or enrolled by these declarations.

Janette's canonical profile and worker owner are `janettesmith`; her Linux account is `omnigent-janettesmith`, with host names `magnetite-janettesmith` and `pyrite-janettesmith`.
Her primary/SSO mail is `janette.a.smith@gmail.com`, her GitHub username is `janetteasmith`, and her Git/jj author mail is `125711642+janetteasmith@users.noreply.github.com`.
The existing `github-email` helper verified that author address during read-only B1 research on 2026-09-12.
Evaluation and activation use the recorded constant, never a GitHub lookup.

`meta.gitEmail` defaults to `meta.email` for other profiles; Janette's human author mail and `allowed_signers` principal use her explicit Git address without changing signing authority.
Her Git configuration also derives `[github] user = "janetteasmith"` from `meta.githubUser`, following the existing human-profile convention.
Every worker's author, hers included, is the pair `flake.lib.vcsAuthor` derives from its owner's profile.
The NixOS and Darwin adapters set that pair as `vcs.author` in the worker home; only that non-secret name and Git address reach worker HM, and neither her human modules nor `contentPrivate` are imported.

Both Janette's and Raquel's human profiles remain, as do Cameron's three workers.
The historical Raquel preparation matrix and activation candidate are superseded, not Janette activation evidence or a current activation target.

`flake.lib.omnigentFleetObligations` in `modules/lib/omnigent-fleet-obligations.nix` states what Omnigent requires of each host's own evaluated configuration, and `modules/checks/machines.nix` asserts those obligations on the configuration its per-machine toplevel check already forces.
The obligations therefore ride on `checks.x86_64-linux.nixos-magnetite`, `checks.x86_64-linux.nixos-pyrite` and `checks.aarch64-darwin.darwin-stibnite`, each host on its own system, and no host is evaluated a second time to read them.
They project independent literal expectations over the five declared workers:

- exact worker keys and account names, owner, host name, workspace root, empty environment and enablement;
- private distinct homes with locked passwords, private group membership and absent SSH keys;
- Darwin UID/GID `551` with its retained generation;
- the presence of each worker's supervision unit.

The obligations also own the real-host credential facts:

- rendered Linear templates outside every worker home;
- Keychain scope and its machine-local generator;
- each selected source's generator ownership, mode, `neededFor` and secrecy;
- the Linear generator's files and script;
- every Linux worker's git and jj author against its owner's profile (`authorBinding`);
- the server domain.

The obligations' `credentialDelivery` case owns the real-host delivery ordering.
On Linux, that is each credentialed worker's SOPS installation, its unit ordering, and its readiness check, which requires the rendered Linear template rather than the Home Manager link to that template.
On Darwin, the fail-closed SOPS installer line in `system.activationScripts.launchd.text` runs after the worker accounts are created and before the launchd services load.
The case compares whole lines of that script, split on newlines, rather than splitting the activation script on the installer command.

A failing obligation names its case in the machine check's assertion message, which also reproduces that host's own failing assertion messages.
For a mutation that breaks both an obligation and a module guard, that message therefore shows both failures; the machine check reports no separate case report.

`checks.x86_64-linux.omnigent-worker-inventory` retains only what needs no machine evaluation:

- the clan host/server role matrices;
- clan settings serialization without `extraHomeModules`;
- Janette's canonical metadata and public recipient entry;
- the `meta.gitEmail` fixtures;
- the `vcsAuthor` literal;
- the refusal of an owner that is not a profile key;
- the `authorBound` control with its wrong-name, empty-name, git-jj-mismatch, missing-git-name and expected-drift mutants.

Full validity of the real machine configurations is owned by those same per-machine checks, and the Linux and Darwin adapter checks own module guards, disabled preparation and enabled supervision on fixture hosts.
This slice no longer evaluates synthetic-delivery copies of the real machines, so the following are not covered by any check:

- inventory mutation fixtures (denied Nix access, undeclared signer);
- the fleet cache-download fold;
- the server-unit independence comparison with workers absent;
- the retained human profile and human author projections;
- the convention that no module other than `vcs-author` sets a human home's git or jj `user` (worker homes are regulated by `authorBinding`);
- per-real-host Home Manager projections of worker home, Omnigent enablement and credential-helper wiring.

The obligations also no longer compare a host's failing assertions with the expected missing-source diagnostics for its unenrolled workers, so no check now asserts the exact text of those diagnostics.
The comparison is gone because, while a worker is unenrolled, the machine check forces the toplevel and throws those same assertions anyway, and after enrollment the case reduces to the empty-failure condition the toplevel already enforces.

Controller gates compare complete protected projections against fixed, same-role chain and integrated baselines, allowing only Janette's asserted Git/jj mail, signer principal, GitHub username and their generated artifacts.
Live Linux collisions, allocated IDs, effective sudo/trust and actual home permissions must still be checked before authorized activation or enablement as specified in the deployment plan.

### Stibnite obligations are outside CI

`nixbot.toml` scopes evaluation to `checks.x86_64-linux`, so nixbot never evaluates `checks.aarch64-darwin.darwin-stibnite`, and stibnite's fleet obligations — which now assert solely on that Darwin machine check — are no longer enforced by CI.
They are verified locally, or by anyone who evaluates that system, and by nothing else.
That covers stibnite's Keychain scope and its machine-local keychain secret; the Darwin branch of the account obligations, including UID/GID `551`, `knownUsers` and `knownGroups` membership, the `omnigent-host-cameron` launchd daemon, the absent `home-manager.users` entry and the `/etc/omnigent/workers/cameron` generation; and stibnite's roster, enablement and credential declarations with each selected source's generator ownership, mode, `neededFor` and secrecy.

This is accepted rather than repaired.
The fleet has x86_64-linux cloud workers available to nixbot and no aarch64-darwin server, so enforcing stibnite in CI would mean dispatching to a Darwin workstation.
Making stibnite, rosegold or argentum opportunistically available as transient Darwin workers over the ZeroTier network — dispatched when reachable, never failing a run when none is available — is deferred until flake evaluation and the ensuing builds are healthy, and may not be expressible in nixbot's current feature set.
None of that is implemented or configured here.

## Dedicated Linux workers

The plain `services.omnigent-host.workers` interface prepares integrated Home Manager configurations for explicitly declared accounts even when each worker's `enable` remains false.
It requires `owner` and `user`; derives home, UID, group and state from the account; and defaults `hostName` to `<machine>-<key>` and `workspaceRoot` to `<home>/projects`.
`owner` records intended association, not application authorization.
No worker inherits the legacy privileged-user selector, human secrets, signing agent, cache-upload credentials, or Nix trusted-user authority.
Accounts require separate private homes, no administrative groups or sudo grants, and ordinary Nix daemon access.
Group membership is resolved by numeric gid as well as by name, matching the Darwin adapter, so a group aliasing a privileged group's gid counts as that privileged group for both the administrative-group and `@group` trusted-user guards.
The host checks actual home ownership and mode before starting.

`checks.<system>.omnigent-worker-capabilities` enforces four of those exclusions on both platforms, rejecting personal sops secrets and templates, Git or Jujutsu signing authority, an inherited SSH agent or signing socket, and any foreign human home reference in declared paths, settings or activation.
All four are now checked by one composite invalid home whose failing-assertion messages must equal a sorted literal message set, so a guard that stops firing, changes its text, or fires unexpectedly fails the check.
The ten paired fixtures it replaces each evaluated the home twice, once to observe the rejection and once with that guard filtered out.
Their per-input attribution is no longer evaluated: the four signing inputs and the four foreign-reference inputs are retained inside the composite but no longer named individually on failure.
The signing inputs are a declared signing key, effective `user.signingKey` with `commit.gpgSign`, `tag.gpgSign`, and a case-varied list-form settings fragment.
The foreign-reference inputs are a home file source, `configDir`, Atomic settings packages, and an activation script.
The single positive home carries the unsigned-author and benign-documentation controls.
The check no longer evaluates CLI Home Manager or system adapters and runs no runtime or artifact probes; its build only confirms the harness executables in the generated profile and the packaged `playwright-cli` version.

Clan exposes serializable `workers` settings and `legacyEnable`, which defaults to true.
Worker `extraPackages` are nixpkgs attribute names in clan settings and package values in the plain module.
`extraHomeModules` is available only in the plain module.
Keep each machine's clan settings in one complete value, preserving legacy environment additions.
Do not set `legacyEnable = false` until an explicit migration; adding a disabled worker does not retire the old host.

Each enabled worker runs `omnigent-host-<key>.service` as its dedicated account with `UMask=0077`, `NoNewPrivileges`, and the existing restart and memory policy.
Its `Requires` and `After` dependencies on that account's Home Manager system activation prevent startup after failed activation.
Home Manager activation also receives a private umask and `NoNewPrivileges`.
Network-online remains a soft boot dependency, with no sleep or network-lifetime coupling.
The worker PATH orders required runtime packages, its actual Home Manager profile, then extras; neither shell initialization nor a global user profile supplies it.
Atomic retains its ACP-only directory routing, and omp retains independent state.
`autoApproveDirenv` defaults to false; opting in trusts project code under `workspaceRoot` as that worker.

Where the host's row in `flake.lib.observabilityHosts` sets `agentTelemetry`, each worker's unit is ordered `After` and `Wants`, never `Requires`, `otel-agent-session.service`.
Such a unit's `ExecStartPre` also waits at most 10 s for that collector's receiver on `127.0.0.1:4318` (`flake.lib.agentSessionReceiverWait`), and the worker then starts either way.
So the host's startup telemetry reaches a listening receiver, and a failed collector delays the worker by the wait alone (`darwin-agent-session-telemetry` design D16).
The `collectorOrdering` fleet obligation holds both the ordering and the wait.

For the first rollout, the user explicitly accepted upstream `sandbox: none` on Linux and Darwin on 2026-09-10.
The dedicated Unix account is the whole-worker boundary, including auxiliaries, terminals and project hooks; this is not child, namespace, or filesystem confinement.
There are no child-sandbox path grants to configure in this mode: normal account permissions govern access, including visibility of approved project inputs in the shared `/nix/store` and the worker profile.
Additional child sandboxing is deferred and must use a supported upstream policy mechanism, not an unused host setting or an inference from bubblewrap's presence.
Credential grants and application-admin permissions remain external authority.

`checks.x86_64-linux.omnigent-worker-linux` covers module composition and configured boundaries; actual selected-harness identity, protected-canary, devshell and lifecycle checks remain required after authorized activation.
Its account guards are checked by one container configuration.
In it the enabled Cameron worker violates the private-home, administrative-group, trusted-user and environment guards and the disabled Raquel worker aliases the wheel gid; the failing assertion messages must equal a literal set.
The same configuration checks disabled-worker preparation and the absence of the legacy host unit, and the build runs Cameron's emitted `ExecStartPre` against private, public, wrong-owner and symlinked homes.
No longer evaluated are per-guard negative attribution, the root, duplicate-account, duplicate-home and public-home fixtures, the numeric/alias sudo matrix and the assertion-filter regression.

### Container access

`workers.<name>.containers` selects container access for a worker's sessions on both plain host modules and the serializable Clan role.
`engine` is `none` or `rootless-podman`, and `incus` is `none` or `restricted`; both default to `none` on every platform.
`rootless-podman` is Linux-only and requires `virtualisation.podman.enable` and a pinned account UID; `restricted` requires `virtualisation.incus.enable`.
Darwin accepts only `none` for now.
Pyrite's workers select `rootless-podman` and `restricted`, magnetite's select `rootless-podman` alone, and stibnite selects nothing.

Sessions are not logins: the runner zygote has no PAM or logind session, so nothing else creates `/run/user/<uid>` or a user manager.
`rootless-podman` therefore lingers the account, and `omnigent-host-<key>.service` wants and orders after `user@<uid>.service`.
The user manager socket-activates the account's own `podman.socket`; nothing runs until a client connects.
The unit sets `XDG_RUNTIME_DIR=/run/user/<uid>`, both `DOCKER_HOST` and `CONTAINER_HOST` to `unix:///run/user/<uid>/podman/podman.sock`, and `OMNIGENT_RUNNER_ENV_PASSTHROUGH=DOCKER_HOST,CONTAINER_HOST`, since omnigent's runner allowlist carries `XDG_RUNTIME_DIR` but neither of them; a worker without container access has no `OMNIGENT_RUNNER_ENV_PASSTHROUGH`.
Sessions inherit the unit's `NoNewPrivileges`, under which the setuid `newuidmap`/`newgidmap` cannot raise privileges, so a local `podman` CLI cannot create the rootless user namespace; `CONTAINER_HOST` makes it a remote client of the socket-activated service, which runs under the user manager instead.
Those variables reach native sessions such as Claude Code directly.
ACP harnesses receive omnigent's base allowlist, their row's `env_passthrough` and, since omnigent 0.23.0, the names in `OMNIGENT_RUNNER_ENV_PASSTHROUGH`; both shared ACP rows still declare `DOCKER_HOST` and `CONTAINER_HOST`, so they keep the locators under omnigent 0.22.0.
The rows do not declare `XDG_RUNTIME_DIR`, which omnigent handles as a desktop-session variable (`omnigent/inner/agent_env.py`); with `CONTAINER_HOST` podman runs remote and the Docker CLI follows `DOCKER_HOST`, so neither client needs it.
On any Linux host with a `rootless-podman` worker, the `acpContainerLocators` fleet obligation requires every ACP row in each worker's rendered settings to declare both names, and Oh My Pi never to declare `PI_CODING_AGENT_DIR`.
Remote mode rejects local-only operations such as `podman unshare`, `podman mount`, `podman system migrate`, `podman system reset` and `run --env-host`; bind mounts of the worker's own paths and `--userns=keep-id` still work, because the service runs as the same user on the same host.
Its PATH starts with `/run/wrappers/bin` and ends with the host's podman package, the real Docker CLI (`docker-client`, not podman's docker shim), and `docker-compose`.
`restricted` adds the worker to the `incus` group served by `incus-user`, which confines it to its own restricted project, and appends the host's incus client to the PATH.
No worker joins `podman`, `docker` or `incus-admin`: the workers have no access to the rootful sockets, and the adapter's administrative-group guard rejects all three.

## Dedicated Darwin workers

Each enabled worker runs as `system/org.nixos.omnigent-host-<key>`, with the dedicated account in the plist's `UserName`.
The native `/bin/sh` entry waits for `/nix/store`, then invokes an executable launcher that checks private HOME/log directories, activates standalone Home Manager as the worker, and executes the foreground host only on success.
An activation failure exits nonzero even if a previous activation succeeded.
Where the host's row sets `agentTelemetry`, the launcher runs the same bounded wait for `127.0.0.1:4318` after activation and before the host, since launchd orders nothing.
The daemon retains `ProcessType=Standard`, five-second throttling, failure restart and normal sleep behavior.
It requires no worker graphical login, sleep inhibitor, or network-state load condition.

Account declarations remain separate.
They must provide a managed non-root UID, home and group without administrative or Nix-trusted membership.
Before loading launchd jobs, system activation runs preparation as the worker, verifies the allocated UID/GID and creates owner-only HOME, `.omnigent`, `logs`, and `host` parents.
It refuses mismatched ownership and symlink directories rather than taking them over.
The generation is retained at `/etc/omnigent/workers/<key>` even while execution is disabled; authorized onboarding can activate that generation as the worker before enrollment.
The same generation supplies the daemon's activation and profile PATH.
Do not also register the worker in integrated `home-manager.users` or add worker Home Manager launch agents.
The adapter suppresses HM's otherwise unconditional Darwin LaunchAgent reconciliation and disables desktop application copying/linking for these standalone homes.

`checks.aarch64-darwin.omnigent-worker-darwin` evaluates one Darwin fixture whose enabled Cameron worker is an administrative-group member and a Nix trusted user; the failing assertion messages must equal a literal set.
Its build runs the home preparation emitted in the realized launchd activation text with disposable state, requiring that it runs as the worker before launchd services load and rejects a wrong UID and a symlinked log parent.
It sources the daemon's emitted launcher with account lookup and Home Manager activation stubbed, requiring refusal after failed activation and for a wrong UID, public home or log directories and a symlinked home; an activation-failure mutant must change the outcome.
These are controlled test boundaries, not live account tests.
Copied-plist mutants and the other whole-system Darwin rejection fixtures are no longer evaluated.
Those other fixtures covered root account, missing daemon access, duplicate activation owner, worker launch agent, desktop activation and environment selectors.
`checks.x86_64-linux.omnigent-worker-environment` owns the reserved-selector policy table and the Linux composite configuration owns its wiring.
The upstream native Pi and configured ACP generation checks retain the accepted `sandbox: none` policy, with no child path grants or namespace-confinement claim.

Keep the human HM agent unchanged until explicit inventory migration retires it.
Before enablement, audit actual UID/GID and effective sudo authority, including numeric grants, aliases and unmanaged macOS memberships that declarations do not resolve.
Static group/trust guards do not prove runtime privilege exclusion; this adapter does not parse arbitrary sudoers text.
Daemon-context authentication, offline activation, actual logout/reboot/wake behavior and selected-harness canaries remain post-deploy acceptance checks.

### Worker Keychain

Darwin workers may opt into `services.omnigent-host.workers.<name>.keychainEnable`; only Stibnite's Cameron worker enables it.
The machine-local Clan generator `<worker-user>-keychain` creates a random `password`, delivered through SOPS with worker ownership and mode `0400`.
Generate it once with `CLAN_NO_COMMIT=1 clan vars generate stibnite --generator omnigent-cameron-keychain --no-regenerate` before deploying the enabled configuration.
Do not regenerate this password to repair an unlock failure: the existing Keychain and its OAuth entries still require the original password.

The worker's Home Manager activation prepares `~/Library/Keychains/omnigent.keychain-db` after credential-delivery readiness and before starting Omnigent.
Keychain-enabled worker daemons set launchd's `SessionCreate = true` so Keychain operations run in a dedicated security audit session; changing the Unix UID alone is insufficient.
The login helper invokes the same `omnigent-worker-keychain` executable before opening the selected tool.
Initialization preserves an existing Keychain, rejects wrong ownership and symlinks, and fails on unlock errors without resetting credentials.
It selects the worker-private default Keychain while preserving other entries in that worker's search list.
Password-bearing commands use one `security -i` stdin invocation each, never process arguments or environment variables; output is suppressed.
Secrets and OAuth entries remain outside the Nix store.

Automatic sleep and idle locking are disabled for this unattended worker Keychain; startup and explicit login preparation unlock it using the delivered password.
This does not grant access to the human account's Keychain or require a graphical worker login.
The password is readable by the worker, so this arrangement preserves the Unix-account boundary, not secrecy against that worker's code or administrators.
Native daemon-context access and preservation of a non-secret test entry across preparation/restart must be verified at deployment; synthetic checks do not establish macOS Security session behavior.

See the [deployment plan](../../../../docs/notes/development/omnigent/deployment-plan.md) for the exact gates and platform acceptance limits.

## Selected static credentials

`workers.<name>.credentials` is a typed interface on both plain host modules and the serializable Clan role.
`signingKey`, `deployRequestKey` and `claudeSetupToken` have independent default-off `enable` flags and explicit `generator`/`file` names.
`githubTokens` is keyed by lowercase resource-owner login; each default-off entry selects `<worker-user>-github-token-<owner>`, fixed file `token`, and the authenticated person's `expectedLogin`.
Every enabled GitHub entry must expect the same person; resource owners are not authenticated user identities.
`linearApiKeys` is keyed only by the masked labels `personal` and `work`; each default-off entry names a generator `<worker-user>-linear-<label>` with fixed files `key`, `workspace`, `workspace-id` and `viewer-email`.
All four files are secret services files: the workspace slug and verifier identities must never be Nix literals.
Enabled sources other than the signing and deploy request keys declare per-person shared hidden-prompt Clan generators (`share = true`), with secret services files owned by the worker and mode `0400` on each host.
They do not enroll values automatically.
The adapters check the declared ciphertext source and consume `files.<name>.path`; personal bundles, age identities and `hm-sops-bridge` enrollment remain prohibited.
All five inventory workers now declare signing-key and GitHub-token sources while execution remains disabled.
Signing generators use `<worker-user>-signing-key` (file `key`); GitHub generators use `<worker-user>-github-token-<owner>` (file `token`), with canonical expected identities derived from person metadata.
A signing generator has no prompt: it declares `dependencies = [ "<person>-commit-signing-key" ]` and copies that generator's `key`, where `<person>` is the owner's profile after `flake.userAliases`, so the worker holds its owner's commit signing key, which no host authorizes for login and no secret is encrypted to.
Its `expected.signingPublicKey` is the owner's `meta.signingKey`, and `flake.lib.commitSigningObligations.workerSigningKey` fails a host whose worker declares anything else or whose signing generator takes a prompt again.
Rotating the owner's key with `clan vars generate --regenerate --generator <person>-commit-signing-key` regenerates the worker copies in the same run.
Cameron's workers select GitHub owners `sciexp` and `cameronraysmith`, with `defaultOwner = "cameronraysmith"`; Janette's select only `sciexp`, also her `defaultOwner`.
Cameron's workers select `personal` and `work`; Janette's select only `personal`.
Claude setup-token delivery remains disabled.
A deploy request generator, named `<worker-user>-deploy-request` with file `key`, has no prompt: it runs `ssh-keygen -t ed25519` into a shared secret services `key` (worker-owned, mode `0400`) and a public `key.pub`, which the fleet deployer on cinnabar authorizes for that worker.
When the key is selected, the worker's Home Manager declares the `fleet-deployer` SSH alias (the deployer endpoint, `IdentitiesOnly`, `ForwardAgent no`) and a `fleet-deploy` command running `ssh fleet-deployer deploy "$@"`.
Every inventory worker's deploy request key is enabled in `modules/clan/inventory/services/omnigent.nix`, with each worker user's key enrolled under `vars/shared/<worker-user>-deploy-request`.
These declarations do not enroll ciphertext: the real machine configuration must fail its credential source assertions until the operator enrolls every selected source under `vars/shared`.
Worker `enable = false` does not bypass that prerequisite for building or deploying the machine.
The fleet obligations read the five declarations and their generator files directly from each real machine configuration, without synthetic delivery copies.
They do not assert the missing-source diagnostics themselves: an unenrolled worker's assertions fail its machine check through the toplevel that check already forces, and the obligation message reproduces them.
See the deployment plan's enrollment sequence for the exact generator commands; its signing-key pipelines are retired by the commit signing key amendment there.

Git and jj sign with the selected private-key file, using the declared public key and canonical Git email for `allowed_signers`.
Git's absolute HTTPS helper uses the token-reading `programs.gh.package` wrapper.
The worker sets `credential."https://github.com".useHttpPath = true`; its helper chooses only the token whose owner exactly matches the request path's first segment.
Unknown owners, absent repository paths and non-GitHub/non-HTTPS requests return no credential, with no default-owner or ambient-token fallback.
The helper does not persist or erase credentials.

For other `gh` commands, token selection uses `OMNIGENT_GH_OWNER`, then the owner in `git remote get-url origin` when it names github.com, then `defaultOwner`.
An unknown selected owner or no selection fails closed; worker Home Manager sets no `OMNIGENT_GH_OWNER` default.
Use `OMNIGENT_GH_OWNER=sciexp gh pr create` to select the organization grant explicitly.
Any `GH_REPO` or `-R`/`--repo` owner must match the selection, or the wrapper fails with an `OMNIGENT_GH_OWNER` diagnostic.
The wrapper passes arguments and repository selection through unchanged; the origin shortcut is not gh's upstream/base-repository resolution.
Positional targets and API paths can still address other owners; the selected fine-grained token has no access there and GitHub returns 404/403.
This boundary depends on issuing genuinely owner-scoped fine-grained tokens, not classic PATs; the identity verifier checks login, not grant scope.

Linear's system-SOPS template substitutes both workspace names and API keys from the selected secret files, matching the human personal/work masking pattern without importing human credentials.
It renders only under `/run/secrets/rendered/omnigent-<worker-user>-linear`, owned by the worker with mode `0400`; SOPS must not create paths inside worker homes.
Home Manager owns `~/.config/linear/credentials.toml` through an out-of-store symlink, so credentials are read at runtime rather than copied into the Nix store.
Pinned `schpet/linear-cli` v3.1.0 has no credentials-file override: `crates/linear-cli/src/auth/path.rs:6-25` resolves the file through `XDG_CONFIG_HOME` or `HOME` and reads it at runtime (see local: `/Users/crs58/ghq/github.com/schpet/linear-cli`).
Readiness checks the rendered file before Home Manager creates its link; Linux's SOPS dependencies and Darwin's delivery receipt remain unchanged.

The Linear wrapper accepts exactly one explicit `--workspace` slug from the delivered workspace files, not a label; it disables `.env` loading, strips endpoint overrides and rejects competing `api_key` sources, including the effective Git root.
Optional native Claude token injection replaces the required runtime executable, not merely a shadowed profile entry.
Competing Claude credentials fail closed.
Process-scoped injection limits incidental inheritance; it does not hide grants from code running as the worker or from host administrators.

Credential-dependent Linux Home Manager activation and host startup check required files and depend on the SOPS service when it owns delivery.
Darwin serializes activation and boot invocations of the maintained privileged installer, then publishes a root-owned manifest/boot receipt only after successful delivery.
The worker requires that receipt and readable files before standalone Home Manager and host execution, including after reboot.
No network verification runs at startup, and workers never invoke privileged decryption.

The separately invoked `omnigent-worker-verify` queries `gh api user` with each selected owner token and compares its login with that entry's `expectedLogin`.
It compares other authenticated provider responses with `credentials.expected` and reads each Linear grant's expected slug, viewer email and workspace ID from its delivered files at runtime.
Linear prompts persist to their secret files, so `--no-regenerate` reuses pre-enrolled metadata and prompts only for missing values.
Invoke it only during authorized enrollment; local `owner` labels are not identity evidence.
Grant issuance, Kanidm person provisioning, recipient/scope approval, real enrollment, renewal and provider-side revocation remain human/deploy-gated.

Static grants are shared across the person's referencing hosts, never across people; GitHub grants remain separate for each resource owner and Linear grants for each masked label.
Rotate a static file with one authorized `CLAN_NO_COMMIT=1 clan vars set magnetite <generator>/<file>`, route the ciphertext, then redeploy every referencing host.
Clan resolves the shared generator's complete machine recipient list; adding a referencing machine requires the authorized Clan generation/fix step to re-encrypt existing shared secrets before deployment.
See the deployment plan's shared-credential migration section for pinned Clan source citations and the old-ciphertext migration procedure.

Atomic, native Pi, independent omp, Codex and Omnigent retain their tool-owned mutable OAuth directories and existing selectors.
There is no seed import or restoration after logout, deletion, redeploy, restart or rollback.
The accepted execution mode remains `sandbox:none`, with same-UID/admin access and shared-store visibility for approved projects.

Credential checking is split so each fact is verified once, at the cheapest layer that can observe it, and fails as a build-time result attributable to one check.
`checks.x86_64-linux.omnigent-credential-policy` holds the pure, system-independent policy facts, evaluated once and compared at build time: masked Linear labels, default-off selection, omission of disabled sources, readiness requiring the rendered Linear template, and no template without Linear grants.
`checks.x86_64-linux.omnigent-credentials-unit` runs `modules/home/ai/omnigent/credentials-test.py`, an in-process `unittest` suite over `credentials.py`, `delivery.py` and `keychain.py` and their fixture modules.
It patches every subprocess, exec and network effect, so it exercises token selection, request routing, Linear and Claude source checks, identity verification, delivery receipts and failure handling without provider tools or a synthetic host; live acceptance remains separate.

The real-host delivery ordering facts are fleet obligations asserted on each machine's own check.
They moved because the former real-host case re-evaluated stibnite and split its whole activation script with the installer command as a regex separator, which overflowed the evaluator stack on Linux.
Declared generator ownership, mode, `neededFor` and secrecy are read from the real machine configurations by the fleet obligations; no check evaluates a synthetic delivery host.
No check evaluates the nine former paired rejection fixtures either: adapter allow-list, generator owner, generator mode, private bundle, `defaultOwner`, expected login, Linear metadata mode, host-local generator and age-bridge enrollment.
Delivery failure modes remain deployment-time observations.
No check scans generated worker artifacts for disclosed secrets; the unit suite only requires that consumer failures exit without disclosing secret values, so evaluation-time reads of delivered secret files are not detected by a check.

The designated follow-up is systemd `LoadCredential`, optionally `LoadCredentialEncrypted` after hardware verification, not an implementation in this slice.

## Worker model login and renewal

Run `nix run .#omnigent-worker-login -- HOST OWNER TOOL` from an administrative workstation.
The helper selects the dedicated account and its installed profile, clears inherited credentials and agents, and runs the tool from the worker's home.
It does not change the human account's authentication or synchronize OAuth files.
The current matrix, declared once in `flake.fleet.workers` (`modules/lib/fleet-workers.nix`), from which the inventory's `roles.host.machines` and the fleet deployer's requesters are generated, is Cameron on magnetite, pyrite and stibnite, and Janette on magnetite and pyrite.
Use `cameron` or `janettesmith` as `OWNER`.

```sh
nix run .#omnigent-worker-login -- pyrite cameron claude
nix run .#omnigent-worker-login -- pyrite janettesmith atomic
nix run .#omnigent-worker-login -- stibnite cameron codex
```

`claude` starts subscription login; `codex` starts device login.
`omnigent` renews the worker's own Omnigent login: it runs `omnigent login` against the server role's domain and prints a `/auth/login` URL to open within five minutes, signing in through Kanidm as the worker's owner.
The login's refresh grant expires `OMNIGENT_GRANT_MAX_LIFETIME_DAYS` after that login, 90 days once the server role deploys it (omnigent's default is 30).
Once the grant has expired, the host fails with "stored login session … has EXPIRED", exits 78, and needs this renewal again.
Renew ahead of the expiry date, or when the unit's failure notice arrives.
`atomic`, `omp` and `pi` open their interactive interfaces, where `/login` selects the intended provider.
`agy` (or `antigravity`) opens the Antigravity CLI for the `antigravity-native` harness, which starts Google sign-in; `agy models` lists models once the worker is signed in.
Each login receives its own refresh state even when the underlying subscription is shared.
`verify` runs the GitHub, Linear, signing-key and Omnigent identity verifier; it does not attest model login or a model turn.
Remote access uses SSH without agent forwarding; local Stibnite access uses sudo.
The operator must already have the required administrative access.

Do not rsync, merge or bidirectionally synchronize rotating OAuth records between active workers.
Codex can reject a reused refresh token, so filesystem synchronization is not an authentication-renewal protocol.
Selected static credentials continue to use shared Clan vars.
Omnigent's first-party non-rotating grants may be distributed to the same person's workers with explicit approval, coupling revocation and expiry; never copy host IDs or whole configuration directories.
