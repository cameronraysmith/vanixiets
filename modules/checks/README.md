---
title: Flake checks
created: 2026-11-27
---

## Flake checks

Every file here defines outputs under `checks.<system>`, which nixbot builds on every pull request for `x86_64-linux` and `aarch64-darwin`, the systems of `flake.lib.gatedSystems` (`systems.nix`); the flake publishes no `checks` for any other system, so a check a module defines for another system is never seen.
A check costs time even when nothing it reads has changed: nixbot evaluates every check on both systems for every pull request, cached or not.
Evaluating, not building, is what limits CI here.
So a fact is checked on the cheapest rung that can observe its failure, and a check that a cheaper rung could replace without losing a failure mode is moved there.

The skill `preferences-nix-checks-architecture` has two files that anyone changing a check needs.
`references/check-vacuity.md` shows how to tell whether a check can fail at all.
`references/evaluation-cost.md` says how to measure an evaluation, and how to compare derivation paths before and after; a change to how checks are evaluated must pass that comparison.

## Choosing the type of check

1. **A fact about one configuration's values** is a module `assertions` entry, or a fleet obligation judged in the existing machine checks.
   The machine checks (`checks/machines.nix`, `nixos-<host>` and `darwin-<host>`) evaluate every NixOS and darwin host anyway, so the fact is judged against real values at almost no extra cost; a host whose registry record sets `machineCheck = "evaluate"` (`lib/hosts.nix`; scheelite) is evaluated without its toplevel being built.
   An obligation is registered beside the judge it runs, as `fleetObligations.<key> = { classes; failures = name: hostConfig: [ message ]; }` (`lib/fleet-obligations.nix`; example `darwin/resolver-reload.nix`), and its key enters the literal `registeredObligations` list in `checks/machines.nix`.
   Its fixtures and mutants are one `flake.lib.mkJudgeCheck` check (`lib/judge-check.nix`; example `checks/mesh-hosts-obligations.nix`).
2. **A fact across configurations, or a fact about the flake's structure** is a check in this directory.
   Example: `sshd-no-keyboard-interactive.nix` compares one sshd setting on every NixOS machine of the inventory, with a mutant that must differ.
3. **Runtime behaviour**, what a built system does when it runs, is a runtime test under `modules/vm-tests/`, outside pull-request gating.

Pure logic of our own is tested in-process beside the function, as `home/users/lib.test.nix` tests `home/users/lib.nix`.

Before adding a setting and a check for "every host", read the option's default: a setting nixpkgs or nix-darwin already turns on needs neither.

## Conventions

- **A literal attribute name.** Names come from static data (the registry, the inventory's names), never from an evaluated configuration, so listing `checks` evaluates no host; configurations are read only in a check's value.
- **A size class** in `testSizes.checks`, beside the check's definition; `checks/test-size-classes.nix` fails on a check without one. An unmeasured check is `class = "medium"; measured = false;`.
- **A negative control in the same comparison.** A structural check built with `flake.lib.mkStructuralCheck` carries a phantom entry whose `expected` value is the one a correct comparison gives it, so the equality passes only if the comparison really tells the phantom apart (`checks/validation.nix`, `home-module-exports`). A judge over fixtures carries a case that must fail, with its expected count of failures. A check that compares a value with itself, both sides drawn from one source, judges nothing and is deleted.
- **A source no wider than it reads**, so an unrelated change does not rebuild it.
- **A description, where one exists.** Many, particularly those built through `mkStructuralCheck` in `validation.nix`, carry a `passthru.meta.description` naming what they validate, but this is not universal. Files such as `package-tests.nix`, `aeneas-toolchain.nix`, and `home.nix` define checks without that field, so consult the file directly rather than assuming the annotation is present.

`checks.gitleaks` (`security.nix`) scans the whole flake source tree with gitleaks through `secret_scan.py` of the publish package, so it covers any newly committed file, not only staged diffs.
gitleaks alone skips a file with `.xz`, `.br` or the like in its name, `x.browser.ts` included, and misses a secret that lies across the point where it splits a long file.
The check first scans three planted tokens, one in a plain file and one for each of these two cases, and fails unless each is found.

## Commands

A command's logic is a package, never a recipe body, as the placement rule for a command in `modules/README.md` ("Where to add something new") says; `justfile-entry-points.nix` fails on a recipe that holds logic.
Where the package can go wrong in argument mapping, parsing, or the path a secret takes, a check here runs it against fixtures or stubs, with a case that must fail.

## Checks run on every pull request

`checks.x86_64-linux.structure-fleet` and `structure-home-configurations` (`checks/structure/flake-shape.nix`) pin the inventory's machines with their classes, and the names of `homeConfigurations`, to literals, because the asserts in `checks/machines.nix` only make the machine sources agree with each other and miss a machine or user dropped from all of them.
Adding or retiring a machine or user means updating those literals.
`checks.x86_64-linux.home-module-exports` (`checks/validation.nix`) requires every primary user's `contentPrivate` slot to resolve to a non-empty configuration, and `secrets-encryption-integrity` beside it requires every file under `secrets/` (dotfiles aside) and every clan vars `secret` file to be sops-encrypted in its format.

nixbot requires every check of `checks.x86_64-linux` and `checks.aarch64-darwin`, the darwin ones included, and `checks.x86_64-linux.nixbot-wiring` fails when the checks carry hercules-ci's `ignoreFailure`, which nixbot reads per job to keep a failure out of the build status.
Such a modifier is applied set-wide, so the check inspects one representative check on each of the two gated systems.

### Fleet alerting and ntfy

`checks.x86_64-linux.fleet-alert`:
- runs `promtool` over the PromQL rules rendered by `nixos/fleet-alert/rules.nix`;
- replays canned PromQL and SQL answers per rule database through a loopback fixture server against the evaluator in `nixos/fleet-alert.nix`, with a recording `ntfy-send`;
- compares `nixos/fleet-alert/transition.jq` with a Python reference model under a derandomized Hypothesis test;
- runs the dead-man against a loopback ntfy stand-in, configured from the module's option defaults.

It keeps only the relations between the two hosts: the dead-man polls the heartbeat topic the evaluator posts to, both post to the same alert topic, and the dead-man watches magnetite's evaluator.
Relations within one host are module and host assertions, so evaluating that host fails when one breaks.
On the host that enables the dead-man:
- its URL is ntfy's listener;
- `ntfy-sh.service` has `Restart=always`;
- ntfy's access entries refuse anonymous writes to the heartbeat and alert topics, let `alerter` write both and decide no host-named topic;
- the dead-man is ordered after `ntfy-sh`, `caddy` and `tincr-vanixiets` without wanting them.

With a token set, `nixos/observability-notify.nix` requires every notified unit's resolve hooks to run under the token file.
It refuses `PrivateNetwork` on a notified unit, because those hooks could not reach ntfy then.

`checks.x86_64-linux.ntfy-provisioning` runs the `ntfy-alerter` generator from `system/ntfy-alerter.nix` and cinnabar's `ntfy-alerter-env` generator in the sandbox.
It checks the rendered token, password hash and cinnabar's access entries before ntfy could refuse them at start.
ntfy's enforcement of the access entries, its rate limiting and the rules against real series are verified at deployment, not by these checks.

`checks.x86_64-linux.ntfy-tls-verification` scans `modules/` and `pkgs/` for an `ntfy.sciexp.internal` client passing `-k` or `--insecure` or undeclared, and runs `flake.lib.caddyRootCheck` over roots made in the sandbox.
It does not observe the chain caddy serves; cinnabar's weekly `caddy-root-check` verifies that.

Its clause D reads at evaluation the `NTFY_URL` exported by each darwin sender's `ntfy-send`: each Mac's launchd notify jobs and each home-manager user's tools and hooks.
It fails naming any sender whose host is not `ntfy.sciexp.internal`.
That name leads through tincr's tunnel interface, which macOS Local Network privacy does not cover; into a local network it refuses a store binary whose responsible program holds no grant, such as an agent session under herdr (`pkgs/by-name/ntfy-send/package.nix`).

`caddy-root-from-vars`, built with cinnabar's toplevel, adapts caddy's configuration and compares the configured root with the vars and the recorded fingerprint.

### Dev loop

`checks.x86_64-linux.devloop-queries` applies the nixbot input's migrations to a sandboxed PostgreSQL and creates the two reader roles with the column grants `nixos/devloop-collection.nix` renders.
It loads fixture rows and runs the two export queries as `opentelemetry-collector` and the reconcile's queries as `devloop-reconcile`.
It requires:
- `abandoned` to be true only for the row carrying `flake.lib.devloopCollection.abandonMarker`, the error nixbot wrote until 2026-11-25, so the marker now matters only for rows stored before then;
- no result cell to contain a fixture error string;
- `outputs_out` to be empty for a null `outputs`;
- `built` to be true for the shortest log that announces the attribute's build, and false for one a byte shorter and for the upload's line alone;
- the length that `built` compares with to be what the fleet's Nix prints for a build;
- `built` to be false for a build stored without a log size, and empty, never false, for a row without a derivation to compare;
- the build query to carry each build's `commit_sha` and `merged_pr_number`, the number nixbot keeps when a push to `main` or a merge-queue batch takes over a pull request's build and clears its `pr_number`;
- the five-minute overlap and tied rows to be read.

It rejects the mutants `renameCached`, `selectError`, `grantWithoutError`, `errorUnderAlias`, `builtIgnoresPath`, `builtExcludesShortest`, `builtNullReadsFalse`, `reconcileGrantWithoutFinishedAt` and `currentFinishIgnoresDuplicates`.
`checks.x86_64-linux.devloop-reconcile` runs `flake.lib.devloopReconcile`'s own script over one fixed day against stubs of psql, journalctl and the store, and judges its exit status and its C10 line, alert transitions with and without labels.
It requires the day to pass with every transition stored and to fail with one unlabelled transition missing from the store, and it rejects the mutant `emptyInstanceKept`.
After a change to the reconcile job, run it first: it takes seconds, while `devloop-ingest` and `devloop-ingest-reconcile` (`vm-tests/README.md`) take minutes.
`checks.x86_64-linux.fleet-alert` also replays `PullRequestQueueWaitBurn` against `devloop` through the fixture server's `/v1/sql` and requires each rule's query to reach its own database.
The receivers, the store's pipelines and `devloop-reconcile` against the real store are verified by `devloop-ingest` and at deployment, not by these checks.

The delivery view classifies a build's lane from `ci_build` alone: `pr_number` or `merged_pr_number` on any of the build's rows, or `commit_sha` equal to an `enqueued PR` head in `mq_event`, joined when the panel runs, so a queue entry stored after the build still counts.
No query of that view reads `ci_attribute` except `failing-checks`, within the panel's range; `perses-greptimedb` asserts that bound over the view file.
`devloop-classify-builds` is run by hand on magnetite, once after each deploy that changes the `ci_build` export query, with the view closed.
From a build's attribute rows it writes the repository and the commit onto `ci_build` rows stored without them, and the pull-request number into `merged_pr_number` on rows with neither number, leaving `pr_number` nixbot's.

### Releases

`checks.x86_64-linux.release-record-rehearsal` runs `release-record` against a local repository. That program records the releases on `deploy` and the branch's head for the telemetry store. The first cases are no `deploy` branch, and two releases under an unsigned head. Three more are a head signed by a key that is not a steering key, a signed commit that names no `main` commit, and a branch on which nothing verifies. The last are a head that holds all of `main`, two runs within 15 minutes between which nothing or only `main` moved, and an outage shorter and longer than an hour.
Each mutant must fail exactly the cases listed for it.
Its output, that repository with throwaway keys, is what `devloop-ingest`'s `releaseRecord` case collects.

The rules that read the two tables are bounded for the store's 512 MiB per query. `release` gains one row per release and is read whole. `deploy_head` gains 96 rows a day and is read for 30 days by `DeployHeadUnverified` and for one day by `ReleaseAwaited`.

### Exports

`checks.x86_64-linux.export-record` tests `export-record`, which records in the telemetry store which public commit each push to `main` became.
It runs the program against a PostgreSQL with nixbot's schema, a repository made in the check, and compressed logs like nixbot's.
The tests cover:

- a push that changed the published directory, and one that did not;
- two pushes published together;
- a commit without a `Change-Id`;
- a step that held a commit back;
- a push that was removed from `main` again.

Each mutant of the program must fail the test named for it.
`vmTests.x86_64-linux.record-files` shows that the unit can read what it needs and that a row reaches the store.

### Login record

`checks.x86_64-linux.login-record-parser` runs `flake.lib.sshLoginRecord`'s operators, the ones `journald/sshd-login` runs on every collecting NixOS host, in a sandboxed collector over recorded journal entries of sshd's `Accepted ` lines: RSA, Ed25519, an Ed25519 security key, an IPv6 source, a certificate, a password login and a garbled line.
It runs `flake.lib.ternAttachRecord`'s operators over Tern's login lines the same way.
It requires the records to equal a literal, the garbled line among them as `method = "unparsed"`, and rejects the mutant `fingerprintUncaptured`, whose records must equal the literal without the fingerprint.
A real sshd's lines, the store's `received_at` and the route through both collectors are verified by `fleet-ingress`'s `loginRecord` case, not by this check.

`checks.x86_64-linux.fleet-alert` replays `SshLoginWithUndeclaredKey`'s answer for one login, which must post one `[FIRING] SshLoginWithUndeclaredKey <host>` at priority high carrying the account, key type, fingerprint and method and nothing on the next run, and `SshLoginRecordSilent`'s, which must post once at priority default after its hour.
The login rule sets `storedEvents`, so `transition.jq` does not freeze it while its host reports no host memory: a login answered for a host that reports none must post at once, and the mutant `storedEventsFrozen`, the freeze applied to it, must post nothing.
The check's `declaredLoginsClause` runs `flake.lib.fleetAlertDeclaredLogins`, which writes the declared set into the evaluator's configuration at build time.
The clause requires:
- over fixture rows, the login rule's expression to equal the rule rendered with those rows, and every other rule to pass through byte for byte;
- the program to refuse an empty set, a table with no placeholder and one with two;
- magnetite's configuration to hold the real set, and Gitea's account as the one exemption.

`checks.x86_64-linux.login-envelope` requires the real set to hold root's keys on every collecting NixOS host and none for Gitea's account on magnetite.
The rules' SQL is run on a real store by `alert-rule-sql` and, against a real sshd's logins, by `fleet-ingress`'s `loginRecord` case.

### Collector envelope

`checks.x86_64-linux.otel-envelope` needs no running collector.
It runs the script of `flake.lib.otelEnvelope`, which `otel-envelope.service` runs on every agent host, against recorded collector telemetry from a loopback stub, one case per sequence of runs on a fresh state directory.
It establishes each envelope clause, `C1` to `C4`, against the recorded counters, queues and targets, and the darwin `C5` against recorded `top` text.
It requires each marked mutant of the script to fail its case, and holds the hourly budget clauses to minute `00` and to a host given a `budget`.
The real collector's telemetry and the budget's queries against a real store are verified by `fleet-ingress` and at deployment, not by this check.

### Darwin collection

`checks.x86_64-linux.otel-collector-darwin` needs no darwin host.
It renders stibnite's agent and `otelcol-process` configurations from `flake.lib.otelCollectorDarwin` with `flake.lib` data only.
It validates each with the root pin's Linux `otelcol-contrib`, the same version the darwin jobs run.
It establishes, each with a mutant that must fail its own case:
- the darwin clauses of ADR-003's collector-configuration regulator over those configurations: loopback listeners, the six disabled process attributes, no listener or credential in `otelcol-process`, the strict disk and filesystem include lists;
- the probe's label selection and its parser over `launchctl print` and `smartctl` output recorded on stibnite;
- the notifier wrapper's `FAILED` and `RESOLVED` episodes over a recording `ntfy-send`;
- the process filter keeping the fleet's own executables below the darwin floor.

It establishes nothing about a darwin process starting: launchd loading the jobs, and the collector running on macOS and reaching the ingress over the mesh, are observed at stibnite's activation.
Relations within stibnite are assertions in `darwin/otel-collector-agent.nix`, which stibnite's evaluation and nixbot's `checks.aarch64-darwin` evaluate.

## Per-host checks (`fleetObligations`)

Every judge a machine check asserts is one `fleetObligations.<key> = { classes; failures; }` entry (`lib/fleet-obligations.nix`, a flake-parts option, not a flake output), registered as "Choosing the type of check" above describes.
`checks/machines.nix` folds every entry whose `classes` (default both) contain a configuration's class into that configuration's check.
It fails with `Fleet obligations unmet on <host>:` and one `<key>: <message>` line per unmet message, then the host's own failing assertions.
Every machine check asserts that the literal `registeredObligations` list equals the registry's keys.
`flake.lib.mkJudgeCheck` and `flake.lib.judgeCases` (`lib/judge-check.nix`) name each wrong fixture case with its expected and actual count and the judge's messages.

### Opened ports

`topologyPorts` (`lib/topology-ports.nix`; fixtures in `checks.x86_64-linux.topology-ports`) judges each NixOS host that `flake.lib.topologyFacts` declares, and fails a rented server (a host with a cloud record) it does not declare; one that serves nothing has `services = [ ]`.
It fails when the ports the record gives the host on every interface, from its declared services and from `flake.lib.topologyRolePorts` for the clan service roles it holds, differ from the evaluated `networking.firewall.allInterfaces.default` in either direction, TCP, UDP and ranges alike.
It also fails when the host enables a unit that `flake.lib.topologyNotStarted` lists for it.
pyrite is declared too, though it is not rented, so its firewall is judged as well.
A port opened on one interface by its name is outside the comparison; today those are mesh and container interfaces only, never an uplink.
It reads the configuration only: what a deployed host listens on is read on the host.

### Deploy record

Through `flake.lib.deployRecordObligations`, the six x86_64-linux NixOS machine checks (cinnabar, electrum, galena, magnetite, pyrite, scheelite) and the darwin machine checks require the deploy-record snippet in the activation; scheelite's check evaluates its toplevel without building it.

The judge also requires the activation to read the previous system before anything relinks `/run/current-system`; on NixOS the record runs before the relink.
On darwin `preActivation` reads it before launchd reloads nix-darwin's `activate-system`, which links `/run/current-system` to the already updated profile, so a later read would record the new closure as the previous one.
On darwin the record must also be the last `postActivation` snippet, with only blank or comment lines between it and the relink.
`checks.x86_64-linux.deploy-record-order` runs that judge over fixtures and its mutants, and runs the record script with and without the earlier read and with a system profile link that does or does not resolve to the activated system (the line's `generation`).

Every line reaches the file through `deploy-record-append` (`pkgs/by-name/deploy-record-append`), which is installed on every host.
It holds `/var/log/deploy-record.jsonl.lock`, takes a `kind` and stamps `ts` at millisecond precision.
When the clock is not later than the last line's `ts`, it stamps 1 ms after that, because `devloop.deploy_record` keeps one row per host and timestamp.
The same check runs it under a frozen clock, and while another process holds the lock, which it waits for, saying so once on stderr.

It refuses (exit 2) a host name NixOS would not admit, a hold id that is not 12 hexadecimal digits, and in a hold or release line any quote, control character or other character a shell reads. `deploy-record.nix` refuses such a host name at evaluation, since a refused line would fail the activation.

A line written before `kind` existed is an activation. Readers take the newest line carrying a `closure` (`flake.lib.deployRecordNewestClosure`), not the last line.

### Who may reach a web service

Every virtual host that nginx serves with a certificate has an entry in `flake.fleet.webServices` (`lib/web-services.nix`), whose `reach` has no default.
The word covers what nginx serves with a certificate and nothing else: a virtual host without one, or another program's port, is outside it.
`everyone` changes nothing in the service's virtual host.

`base-web-reach` also makes every nginx of the fleet answer with `Content-Security-Policy: frame-ancestors 'self'`, so that no page of another origin can show a service in a frame and have a signed-in person click there unseen.
A service that sends `frame-ancestors` or `X-Frame-Options: DENY` itself keeps its own answer.
With `X-Frame-Options: ALLOWALL` a service lets one response be framed by anybody, which a frame inside a sandboxed page needs; it is for files on which nobody is signed in.
`mesh` makes `flake.modules.nixos.base-web-reach` (`nixos/web-reach.nix`), which every NixOS host imports, write the refusal into the virtual host, ahead of every location; the service's module writes only its locations.

`publicRequests` in the entry lists the requests a `mesh` service answers from everywhere, each a method and a path that must match exactly as the client wrote them, because nginx forwards the client's own spelling of the path.
The service has to authenticate these requests itself.
The merge queue at `mq.scientistexperience.net` has one, `POST /webhook/github`, whose signature gitea-mq checks.

Changing `mesh` to `everyone` publishes the service to the internet; review its sign-in, rate limits and backup first.
`mesh` says which machine connects, not which person: agents, and every process on the server itself, count as inside, so the service keeps its own sign-in.
Only the tincr mesh's prefix is inside; `flake.lib.nginxMetricsLocation` also admits loopback, on purpose, because it guards scrapes.

The certificate comes by HTTP-01, so the public record exists from the start and port 80 answers the challenge to anyone.
The rest of port 80 sends to `https://`, by nixpkgs' redirect, which gives back only the path that was asked for, unless the service brings a server of its own there, as Rauthy does.
The public record stays unproxied, because behind Cloudflare the server would judge Cloudflare's address instead of the client's.

A `mesh` name resolves to the host's mesh address for members: from the hosts file on NixOS and the Macs, and from the mesh resolvers on a phone.
A dnscrypt-proxy cloaking rule keeps a Mac from also asking for the public IPv4 address.
With the private network off, a phone gets the public address and so the refusal page, and a Mac or NixOS host gets a connection error.
A Mac or NixOS host that has not been activated since the entry was added still resolves the public address, so it meets the refusal although its private network is on; the refusal text says so.
A reload soon after turning the private network on can still be refused, because the browser reuses its connection to the public address until that closes.

The `webReach` obligation (fixtures in `checks.x86_64-linux.web-reach-obligations`) fails a host's machine check when any of these is true:
- a virtual host with a certificate has no entry;
- a mesh service's virtual host lacks the refusal, or nginx the list of who is outside;
- nginx lacks the frame policy;
- another virtual host that does not refuse strangers proxies to a mesh service's backend.

Each entry's `visit` names a page and a text on it.
cinnabar's `web-reach-probe` asks for that page every minute as a visitor would: it takes the address from a public resolver, or from a mesh resolver for a `mesh` service, checks the certificate, and expects status 200 and the text.
It asks for the front page's two names as well (`nixos/homepage.nix`), whose certificates must come from the fleet's own root.
`WebSiteUnreachable` posts when that has failed for 5 min, and `WebCertificateEnding` when the certificate has 14 days left or fewer.
`visit` has no default, so an entry without one fails cinnabar's machine check; together with the obligation above, nginx serves no name with a certificate that nobody watches.

The probe also asks each `mesh` service by its server's public IPv4 and IPv6 addresses, as a stranger, and compares its public record with the server's addresses.
`MeshServiceOpen` posts when a stranger is served or the record names another address, such as a proxy's, and `MeshServiceUnproven` when no answer shows either way; both are rendered only while a `mesh` service exists.
`checks.x86_64-linux.web-reach-rules` replays all four.

### Resolver reload, mesh hosts, network targets, the nixpkgs cache and omnigraph access

Each of these judges also runs over fixtures and its mutants in its own check on every pull request.
- `flake.lib.resolverReloadObligations` (`darwin/resolver-reload.nix`; check `checks.x86_64-linux.darwin-resolver-reload`): the darwin machine checks require a `touch -h` of each managed `/etc/resolver` file after the `/etc` link loop in the rendered activation script, so that configd rereads the files.
- `flake.lib.meshHostsObligations` (`system/mesh-hosts.nix`; check `checks.x86_64-linux.mesh-hosts-obligations`): every NixOS and darwin machine's hosts entries map every member's and service's names (`flake.lib.fleet.namesOf`), and every web service's name, to exactly the registry's addresses, and no other name under `sciexp.internal` or `vanixiets.internal`. The Macs' entries also hold the names of `flake.lib.exactRecords`, and a NixOS host's must not, because systemd-resolved would then hide the domain's mail records.
- `flake.lib.networkTargetObligations` (`lib/network-targets.nix`; check `checks.x86_64-linux.network-target-obligations`), on every NixOS and darwin machine check:
  - every network export clan may reach the machine through logs in as its `flake.lib.hosts.<name>.deployUser`, because clan targeting a darwin host as root over the mesh fails;
  - the machine's `clan.core.networking.targetHost` is `flake.lib.hosts.<name>.targetHost`, the single deploy address the fleet deployer probes first, so a sleeping host fails in seconds;
  - no darwin machine sets an inventory `deploy.targetHost`, which would bypass the network peers.
- `flake.lib.cacheNixosOrgObligations` (`lib/cache-nixos-org.nix`; check `checks.x86_64-linux.cache-nixos-org-obligations`): every NixOS and darwin machine's `nix.settings` lists `https://cache.nixos.org` and `lib/caches.nix`'s `cache.nixos.org-1` key, so the host keeps that cache whether or not nixpkgs or nix-darwin also appends it.
- `flake.lib.omnigraphAccess` (`lib/omnigraph-access.nix`; check `checks.x86_64-linux.omnigraph-access-obligations`): on every NixOS and darwin machine declaring an `omnigraph-access` person's token, an attachment of the person owns it and that home reads it as its server target's `file` source; on the instance's server, the person's `extraBearerTokenFiles` entry is that same file.
- `flake.lib.totumKey` (`system/totum-key.nix`; check `checks.x86_64-linux.totum-key`): see [Totum key](#totum-key).
- `flake.lib.hermesAgentObligations` (`clan/inventory/services/hermes-agent.nix`; check `checks.x86_64-linux.hermes-agent-obligations`): on cinnabar, the units, activation steps, caddy sites and mesh names of hermes-agent all exist when its role sets `enable` to true and none does when it is false; its vars generators are declared either way.
- `flake.lib.loginEnvelope` (`lib/login-envelope.nix`; check `checks.x86_64-linux.login-envelope`): on every NixOS machine, each account's `users.users.<account>.openssh.authorizedKeys.keys` equal, as a set, the lines the registries declare for it, and no key source is configured that the judge cannot read at evaluation (`authorizedKeys.keyFiles`, an `AuthorizedKeysCommand`, an unlisted `AuthorizedKeysFile`).
  On crs58 and on each attached account whose clan user service sets them, the declared lines are the people's login keys.
  For root they are the union of the wheel accounts' lines plus the fleet deployer's target lines, and on cinnabar's `fleet-deployer` the requesters' lines.
  Initrd SSH keys are outside the envelope.
  A key change edits the registry, never this judge.
  The envelope's fingerprints, built with magnetite's system, are the set `SshLoginWithUndeclaredKey` reads.

  sshd on every host reads only the authorized-keys files the repository writes, never an account's `~/.ssh/authorized_keys` (`system/sshd-declared-keys.nix` on NixOS, srvos' darwin profile on the Macs).
  The exception is Gitea's account on magnetite, for which sshd reads only the file Gitea writes (`nixos/gitea.nix`).
  `loginSources` (`lib/commit-signing.nix`), through `commitSigningObligations`, fails a host's machine check on any other key source.
  With these rules the envelope equals what sshd accepts on every NixOS host but Gitea's account.
- `flake.lib.loginKeyFloor` (`lib/login-key-floor.nix`; check `checks.x86_64-linux.login-envelope`): on every fleet deployer target, the evaluated configuration accepts crs58's current login key (`loginKeys.current`), without options, on the account that reaches root (root on NixOS, where `services.openssh.enable` must be true; the primary user with its passwordless sudo rule on a Mac).
  The envelope cannot see a key removed from the registry, because both sides it compares change alike; this rule fails when `current` is null or a host lacks it, and neither a phone key nor `previous` stands in for it.
  To withdraw a compromised `current`, name another key he holds as `current` in the same change, since hosts authorize only declared keys.
  It does not see `current` replaced by a key he does not hold, nor an sshd `Match` block, `AllowUsers` or firewall rule that refuses him.

### Snapshots of the Nix store

A ZFS snapshot of the Nix store keeps every path that garbage collection deletes, so automatic snapshots of it fill the pool.
`flake.lib.zfsStoreSnapshots` (`lib/zfs-boot-invariants.nix`; fixtures in `checks.x86_64-linux.zfs-store-snapshots`) fails a NixOS host's machine check when either is true:
- disko does not declare `com.sun:auto-snapshot = "false"` on the dataset mounted at `/nix`;
- the host's `flake.lib.zfsBootInvariants` has an entry for this property of that dataset, and no unit sets it to `false`.

Disko sets a dataset's options only when it creates the dataset, so a host whose pool is older than the declaration also needs the entry.
The judge does not know a pool's age and does not ask for one.
Setting the property to `false` stops new snapshots and also the expiry of the old ones, which stay until someone deletes them.

### Totum key

`flake.lib.totumKey` judges every NixOS and darwin machine.
A machine must declare the secret `totum-key` exactly when one of its accounts is marked `totumKey`.
On a marked machine, the judge requires:
- the key belongs to that account, with mode 0400;
- only the machine and the sops group `custodians` read it;
- the key and its fingerprint are in the repository;
- the home's `totum/config.json` names the key's file and contains no key.

`checks.x86_64-linux.totum-key` runs the judge over fixtures and runs the generator.
It computes the fingerprint a second time, with another program.
Its literal `holders` lists the marked accounts, so a change of the marks updates it too.

### Fleet deployer

The fleet deployer's evaluation-time regulators are in the PR lane:
- every NixOS and darwin machine check asserts `flake.lib.fleetDeployer.failures`:
  - an account on the host for its primary user, where it has one;
  - exactly the deployer's declared keys (`keys.ssh.current`, and `keys.ssh.previous` while one is declared) only on targets' deploy accounts;
  - the deployer account and key modes only on cinnabar;
  - on darwin targets, a rollback watcher job declared in launchd's system domain, run as root and not kept alive, since one in the deploy user's domain can neither confirm nor roll back;
- the machine checks module asserts `flake.lib.fleetDeployer.problems` (no disabled or excluded target, no reach outside the role policy);
- `checks.x86_64-linux.fleet-deployer-obligations` runs both judges over fixtures and mutants;
- `checks.x86_64-linux.fleet-deploy-request` runs the forced command's parser and deploys to a fixture target, as a NixOS host and as a Mac, whose commands run against files.
  Its failed confirmation is `unconfirmed` (9) while the target keeps the deployed closure, and `rolled-back` (8) only once it runs its previous closure.
  Each rule on holds, on the watcher and on the start-up system has a program that breaks it, which must fail its case;
- `checks.x86_64-linux.fleet-deploy-watch` runs the rollback watcher against a fixture root, as on NixOS and as the darwin job.
  A confirmed deploy of the running closure ends it promptly, without a rollback or waiting out the activation wait, as does a confirmed change.
  An unconfirmed change rolls back; an unchanged, unconfirmed system ends after the activation wait.
  A rollback returns two things, what the host ran and what it started from, each to what the watcher was armed with, and never makes the first the second;
- `checks.x86_64-linux.sops-correspondence` fails on any secret that names the deployer's user, its sops group or its age key: a deploy uploads nothing, so the deployer reads no secret.

## Size classes

### Declaring and measuring a class

The test size classes map onto this repository's runners as follows.
A class says what a test may touch or wait on and how long one run may take, after the feature table of Google's test sizes ([Test Sizes](https://testing.googleblog.com/2010/12/test-sizes.html)), adapted here:

| | small | medium | large | enormous |
|---|---|---|---|---|
| one run at most: a check's build, a runtime test's script | 1 minute | 5 minutes | 15 minutes | 60 minutes |
| may wait on the passage of time (a sleep, a scrape, export, flush or retry interval) | no; a tool's own timeout of a few seconds that shows something does not happen (a resolver that does not answer) is not such a wait | yes, within its limit | yes, within its limit | yes, within its limit |
| reaches anything outside the Nix sandbox or the test's own VMs and containers | no | no | no | no |

Behaviour whose point is the passage of time (an outage window, a queue filling at its real rate, a crash loop, the next UTC day) runs only in `fleet-ingress-outage` and `devloop-ingest-reconcile`, held there by the exact case lists of the `declare-test-size-classes` interface.
Each runtime test's timeout is its class limit, which Bazel's advice to set a timeout "as tight as you can without incurring any flakiness" ([test encyclopedia](https://bazel.build/reference/test-encyclopedia)) asks of it.
Where a case's time varies with its own timers, fix that in the test, and do not give the case a looser timeout or a larger class.
nixbot's pull-request gate builds `checks.x86_64-linux` on Magnetite's store and `checks.aarch64-darwin` on Stibnite, both required; small and medium checks belong there, and a large check belongs there only with its reason recorded beside its definition.
nixbot records each attribute's build in the `build_attributes` table of its PostgreSQL database on Magnetite, from builder-slot acquisition to completion, and the dev-loop collection copies those rows into the telemetry store's `devloop` database.
An uncached run in those rows is the measurement a check's class rests on.
VM and container tests run on Pyrite, a container test with `--builders ''`; their class is their test script's time, the driver's `test script finished in`, and the driver and node builds a cold run adds are build cost outside the class.

Each test declares its size class in `testSizes.vmTests` beside its definition (`checks/test-sizes.nix` declares the option and `flake.lib.testSizeLimits`).
`vm-tests/default.nix` passes every test through the test framework's `extend` with `globalTimeout` set to its class limit, and a test with no entry fails evaluation:

| class | limit |
|---|---|
| small | 60 s |
| medium | 300 s |
| large | 900 s |
| enormous | 3,600 s, the driver's default |

It also fails the evaluation of a test that turns off its script's lint or type check, or turns on the debug hook or the SSH backdoor (`flake.lib.vmTestForbiddenOptions`; `checks/vm-test-forbidden-options.nix` shows each option named).

A test script that outlasts its class fails with `timeout reached; test terminating...`, after which the driver releases every VM and container.
The timer covers the test script only; a test with no measured run is declared medium with `measured = false`, so its first run is its measurement.
The `preferences-nix-checks-architecture` skill's `references/test-sizes.md` covers assigning a class, measuring one run, and what to do when a check outgrows its class.
The three `vmTests.aarch64-linux` tests are declared medium with `measured = false`, because the fleet has no aarch64-linux builder.
`flake.lib.enormousTests` lists the enormous x86_64-linux tests, `devloop-ingest-reconcile` and `fleet-ingress-outage`.

Every check on the gated systems declares its class in `testSizes.checks` beside its definition, and a module that generates check names (`packages.nix`, `package-tests.nix`, `home.nix`, `machines.nix`, `devshells.nix`, `containers.nix`, `vm-test-evaluates.nix`) declares a literal set keyed by the generated names.
The class is the median of the nixbot runs that built the check, over 30 days when there are three, otherwise over all its runs.
A check with fewer than three runs is medium with `measured = false`.

The telemetry store's `devloop.ci_attribute` holds nixbot's attribute records with a `project` column, and a query there filters on `project`, because another project's checks share names such as `treefmt` and `gitleaks`.
The builds that count for this flake are those of these repositories:
- the one the servers follow (`flake.lib.fleetConvergence.source`);
- the one nixbot builds (`flake.lib.fleetConvergence.built`, with the prefix its flake puts before the check names);
- those `flake.lib.fleetConvergence.builtBefore` lists, the repositories nixbot built this flake in earlier.

`flake.lib.nixbotBuilds` renders the condition for the alert rules, the Perses views and `just nix classify-ready`.
That condition covers the checks of `sciexp/orbifold` whose names begin with `vanixiets-`, and the builds of `cameronraysmith/vanixiets`.

For one check, the median is taken over its rows with `status = 'succeeded'`, `NOT cached` and `built`, in the 30 days before the query when there are at least three, otherwise over all its rows when there are at least three.
A check with fewer than three such rows in all is declared `measured = false`.
`built` leaves out the runs in which Nix fetched the check's output from the cache, which nixbot records as uncached successes of a few seconds.
`built` is true when nixbot's log of the attribute (`build_attributes.log_size`) is long enough to hold Nix's announcement of the build.
`cached` leaves out the fetches Nix announces, whose logs are as long.
A fetch that Nix announces and nixbot does not mark `cached` still counts as a build.
The measurement behind a class goes in the commit message that sets it, not in a comment beside the entry.
GreptimeDB's `median` over those rows is exact, so a class computed there equals the one from nixbot's database.

### Enforcement in CI

`checks.x86_64-linux.test-size-classes` and `checks.aarch64-darwin.test-size-classes` (`checks/test-size-classes.nix`) fail the gate on a check with no entry, an entry naming no attribute, an enormous check, or a large check with no `reason`.
A new check is therefore not mergeable until its class is declared.
The x86_64-linux `test-size-classes` also fails the gate on a `vmTests` attribute of x86_64-linux or aarch64-linux with no entry, or an entry naming none.
The aarch64-darwin one does the same for `vmTests.aarch64-darwin` and `darwinVmTests.aarch64-darwin`.
The flake publishes `checks` only for the gated systems, `flake.lib.gatedSystems` (`modules/systems.nix`), which nixbot's `evalSystems` and `buildSystems` also read, so there is no `checks.aarch64-linux`.
A new x86_64-linux runtime test therefore needs two entries: its own in `testSizes.vmTests` and one for its `vm-test-evaluates-<name>` check in the literal set of `modules/checks/vm-test-evaluates.nix`.
`test-size-classes` compares attribute names with the literal entries only, so evaluating it forces no check's or test's derivation.
Because it also compares the `vmTests` names of x86_64-linux and aarch64-linux with their entries, `omnigent-worker-isolation.nix` keys its test on `system` rather than on `pkgs`.

### The alert rules

Two fleet-alert rules of severity `info` judge each check's builds against its declared class, from the `devloop` copy of nixbot's records, over the runs that built it in the 30 whole UTC days before the day they run.
`flake.lib.checkSizes` lists every gated check's class and `measured` by its full attribute path.
The two rules (`nixos/fleet-alert/rules.nix`) render their per-check lists from it:
- `CheckOutgrewItsClass` renders its per-check limits and the IN list its scan filters on, which `checks.x86_64-linux.fleet-alert` pins to one tuple and one IN-list entry per gated check with its class limit;
- `ChecksReadyToClassify` renders an IN list of the checks declared `measured = false` only, `false` when there is none.

Both post at low priority (`info`) to the evaluator's topic; the evaluator sends a windowed rule's query only inside its window, and deletes its instance outside it.

`CheckOutgrewItsClass` evaluates once a day: its daily window opens at 08:30 America/New_York for 5 minutes.
It posts one post per check, naming the conditions the check met: a median over its class limit with at least three runs, or a run over an hour.
The post's value gives the median, slowest run, run count and the class the median gives.
The window's five evaluations post a check once, and a check that stays outgrown is posted again each morning.

`ChecksReadyToClassify` evaluates once a week: its window opens on Mondays at 08:30 America/New_York for 5 minutes.
It returns one row with no labels when any check declared `measured = false` has three runs, so its instance is one fleet-wide post.
The value lists those checks one line each, ordered by attribute, with the declared class, median, run count and the class the median gives.
The list has at most 25 lines and then `and N more`, and an empty list returns no row.
So a Monday whose list is not empty posts once, with one `fired` and one `resolved` row in `devloop.alert_event`, and a list that changes inside the window does not post again.
The next Monday posts again, the same list or a changed one, while a Monday with nothing ready posts nothing and records nothing.
A Monday window the evaluator misses, because it was held or down, posts nothing and records nothing; the list, which the rule computes afresh each time, simply carries to the next Monday.

A third rule, `CheckHoldsUpTheRound`, opens with the first and is a warning, in one post.
It names the other checks of the repository that nixbot builds, which declare no class: each once when its median goes over 5 minutes and once when it goes over 15.
It also names every build of the day before that took 45 minutes or longer, cut-off ones included.

A post of the first two is a reminder to classify, not a fault.
`just nix classify-ready` (`apps/classify-ready.nix`), which reads the store as `obs-query` does, prints a row for every check declared `measured = false` in the working copy.
The row gives the check's run count, its 30-day median, the median of its newest five runs, its slowest run, the class the median gives and the file and line of its `testSizes.checks` entry (`flake.lib.checkSizeDeclarations`).
To apply a row marked ready, set the check's class to the one its median gives and remove `measured = false`.

Because the two rules judge only days before the one they run on, their scans read only flushed rows.
That matters because GreptimeDB applies field filters only to flushed rows; the scan returns every memtable row.
On magnetite on 2026-12-05 `CheckOutgrewItsClass`'s query scanned 438,652 rows (the repository's rows in those 30 days were 513,877, of which 31,244 were runs) in about 0.1 s, and it returned 223 checks.
The scan's output counted 28.9 MiB against the scan memory limit, and the largest operator's `peak_mem_used` was 785.9 KiB.
The scan's count grows with the table, about 66 bytes a row.
On 2026-12-19, over the 10 checks then declared `measured = false`, `ChecksReadyToClassify`'s scan output 121 rows and 64.1 KiB, its largest operator's `peak_mem_used` was 200.5 KiB, and it listed one check.

`fleetAlertRules`'s `withdrawn` keeps a rule rendered and tested but out of the evaluator's and promtool's rules; while `flake.lib.sendToLangfuse` is off that is `LangfuseSendFailing`, and otherwise none (`checks/fleet-alert.nix`'s `withdrawnClause`).

### Weekly test run

An enormous test never gates a pull request.
The two enormous tests run weekly on Pyrite, and any other run of them is on demand and announced first:
- `fleet-ingress-outage` takes about 28 minutes of script on Pyrite.
  It holds the outage, queue, crash-loop, long-run and Langfuse-timer cases split out of `fleet-ingress`.
- `devloop-ingest-reconcile` took 1,549.93 s of script on Pyrite on 2026-12-02 with the C9 and C10 leg, and 1,490.54 s of script and 1,506 s for the whole build on 2026-11-24 before it had that leg.
  It holds `devloop-reconcile` and its mutant legs, split out of `devloop-ingest`.

Pyrite's `enormous-tests.timer` starts `enormous-tests.service` on Sundays at 03:00 America/New_York (at boot after a missed Sunday).
The service fetches `main` once, and tries again for two to four hours while it cannot, as on a laptop without a network.
It then evaluates every `vmTests.x86_64-linux` test under the host evaluation lock, builds each with `--builders ''`, the enormous ones first, and writes one result per test into the telemetry store's `devloop.runtime_test_result`.
A failed, timed-out, unevaluated or not run test fails the unit, which posts a failure notice.
Each test's result is one of these:
- `passed`, with the driver's script time;
- `timed_out`, with the class limit;
- `failed`;
- `present`, when the test's output was already built and nothing ran, which is not a run;
- `not_run`.

Every build of the run goes through `nix-build-locked`.
A test whose `testSizes.vmTests` entry has `guestMemoryMiB` starts only when the host has that much memory usable and 3.75 GiB more, which the service checks while it holds the lock.
Usable memory is `MemAvailable` plus the ZFS cache above its minimum.
The figure in `guestMemoryMiB` is the sum the test's VMs are configured with, or a measured peak recorded beside it.
A test without the figure starts unasked.

A test that waited in vain gives `not_run`, with the reason in the column `reason`: too little memory, the lock never free, or memory pressure that did not fall. Each record of a test that was looked at holds what was usable (`available_mib`, `zfs_cache_mib`), and of a test with the figure what it needed (`needed_mib`).
A test looks for memory for about 10 minutes, and each look may wait 10 for the lock or the pressure.
A run that has waited 2 hours in all starts no further test and records the rest as `not_run`, with that wait as their `reason`, so its waits come to 2 hours and 10 minutes at most.
A run still going on Sunday morning may therefore be waiting, and its journal names the test.
The unit's limit of 8 h covers every class limit and these waits.

The failure notice says only that the unit failed; the journal's last line counts the failed and the not run tests.
While the unit keeps failing, each weekly run repeats the notice as `STILL FAILING`, with the time of the first failure and the number of failed runs. Which test is not run week after week shows in `EnormousTestStale`.
What each test last did, and when it last passed: `SELECT test, max(finished_at) AS last_seen, max(CASE WHEN outcome IN ('passed', 'present') THEN finished_at END) AS last_good FROM runtime_test_result GROUP BY test`, in `devloop`.

Deploy magnetite before pyrite when the table gains a column, because an older store keeps a record but drops the columns its ingest pipeline does not name.
A `not_run` from a pyrite that is ahead is then stored without its reason, which only the journal has.

`flake.lib.runtimeTestSizes` gives every x86_64-linux runtime test's class, limit and `guestMemoryMiB`; Pyrite's weekly `enormous-tests.service` (`nixos/enormous-tests.nix`) records it with each result in `devloop.runtime_test_result`.
`checks/enormous-tests.nix` runs the service's script against a stub `nix` and `nix-eval-jobs`.

A runtime test's cost drift and an enormous test's staleness are judged on the weekly run's records, never on one run, by two deployed rules.
`RuntimeTestCostDrift` (severity `info`) posts a test whose script time grows against its own recorded runs or spreads wider than its margin under its class limit.
`RuntimeTestCostDrift` reads a test's `passed` and `timed_out` records, a timed-out one counting as its class limit, and takes the newest 8 within 180 days, judged by the class and limit of the newest.
It posts a test when one of these is true:
- the test has at least 6 such runs, and its newest 3 runs' median exceeds the older runs' by more than a tenth of the limit;
- the test has at least 2 such runs, and its margin under the limit (limit minus median) is smaller than its range.

`EnormousTestStale` (warning) posts an enormous test with no `passed` or `present` record in 8 days, or none at all.
It also posts any other test that the run recorded within 8 days but that has no such record in 15, once its first record is 7 days old.
A darwin clone test's run would be recorded from stibnite (none has run).
Neither rule sees an on-demand `vmTests` run, and a lost record of a non-enormous test goes undetected.
So in a week in which the weekly run does not happen or its records do not reach the store, as when Pyrite is off or off the mesh, only `EnormousTestStale` shows it.
It does so only for the enormous tests, never for all the others at once.
