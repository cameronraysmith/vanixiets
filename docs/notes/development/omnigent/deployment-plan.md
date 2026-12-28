---
title: Omnigent server deployment plan
status: working-note
date: 2026-09-06
amended: 2026-09-09
---

# Omnigent server deployment plan

This plan follows `charter.md` v2 and synthesizes the ten research artifacts under `research/`: the five reference-repository axes (`omnigent-upstream`, `qubasa-infra`, `lassulus-superconfig`, `buzz-flake`, `vanixiets-inventory`) and the five follow-up axes (`kanidm-oidc-claims`, `kanidm-source`, `nixpkgs-modules`, `omnigent-runner-topology`, `clan-service-shape`).
Every design claim below cites a pinned revision of one of those artifacts' sources; sentences that are inferences say so.
The plan is a working note for a later implementation session and executes nothing.

## Resolved references

| Reference | Revision | How it was read |
|---|---|---|
| `github:omnigent-ai/omnigent` (release target) | `eebef804e1fe4beddc61ea232b951cddddd7f890` (`v0.13.0`) | Tagged source and PyPI wheel metadata checked on 2026-09-09 in `/Users/crs58/ghq/github.com/omnigent-ai/omnigent` (see local); D2 packages this release |
| `github:omnigent-ai/omnigent` (historical research) | `381bf638fb31e6a51990d9dab54ea9ef4b933711` (`main`, `pyproject.toml` version `0.13.0.dev0`) | Original source pin; `v0.12.0` resolves to `f04b0354fb5344c1ea8b92795ceb6760a9ad7595`, 285 commits behind this historical pin (`github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:pyproject.toml:8`); neither is the package target |
| `github:Qubasa/infra` | `439ded26a84965b6c782b6277626b0d40a90f26d` | Full, unshallowed clone |
| `github:Lassulus/superconfig` | `afb34bfd269290c395d3cedd8a234a66e7d9ad62` | Full clone |
| `github:fosskar/buzz-flake` | `6811fbd9bce5a4ec4889d2e6eb48fa75d1a7f4c7` | Whole repository, read only as a module-shape reference (D8) |
| `local-kanidm`, `/Users/crs58/ghq/github.com/kanidm/kanidm` | `ed10baa494adc1549c2e9e3d750465cc1052a7d1`, upstream tag `v1.11.0` | Local checkout with the personal fork as `origin` and canonical Kanidm as `upstream`; read the pinned git object, not checkout HEAD. This matches the version selected by `modules/nixos/kanidm.nix:124` through `kanidmWithSecretProvisioning_1_11`; it does not imply a patched package. |
| `github:NixOS/nixpkgs` | `85f62611fa3f3eacbcfe3bc7a6d6518b443ca442` | The vanixiets root `nixpkgs` lock node (`nixos-unstable-small`, `.version` `26.11`); read for the PostgreSQL, nginx, Kanidm, `security.allowUserNamespaces`, systemd, and bubblewrap surfaces |
| `github:cameronraysmith/vanixiets` | `590f75195cc7acbb3926d39397bf860c2c6efc65` (`main`) | Working tree on the plan branch; `modules/`, `flake.nix`, and `flake.lock` are byte-identical to this revision |

Supporting sources cited at their exact revisions are `github:kanidm/compact-jwt@95a3eb9cbc9e9c3272a18ed243ee75d08c291f4e` (the `OidcClaims` type Kanidm serialises), `github:oddlama/kanidm-provision@139c2762e77e10cb2327d76f2f8d99e91e4cb07b` (the provisioner the NixOS module runs), `github:clan-lol/clan-core@1c21a2388ffbf9a957a60f58d18757420666cc43` (the pinned clan service-module contract), `github:numtide/llm-agents.nix@10e3dca999e12a0d07f1e9e470707f4386dc3178` (Codex and Pi packages), `github:nix-community/srvos@a00436b148ec1c2f54f60e3973af197d7c7d8009` (the nginx mixin), and `github:nix-community/buildbot-nix@d193d375fe5c4be29f13dc34552903cae6813b07` (the module that enables PostgreSQL on `magnetite`).
Published documentation is cited by URL with `(fetched 2026-09-06)` where no pinned repository holds the text.
The deployed Kanidm discovery document for the `synapse` client and its JWKS were fetched on 2026-09-06 and are cited as such.
Kanidm citations use `local-kanidm@<revision>:<file>:<lines>` below, resolved against `/Users/crs58/ghq/github.com/kanidm/kanidm` with `git show <revision>:<file>`.
The local fork's `v1.11.0` tag resolves to `ed10baa494adc1549c2e9e3d750465cc1052a7d1`; checkout HEAD is the different development revision `8d4465fa28a30833e730a8ffb7c25dce5e44f544`.
Publishing a fork is not a deployment prerequisite, and this amendment neither contacted the fork nor changed the checkout.
The S0 ACP and mobile findings were first gathered against local Omnigent revision `ea89e38cb2488c003cec06ae123640be0c97eb5d` at `/Users/crs58/ghq/github.com/omnigent-ai/omnigent`.
Release checks on `v0.13.0` confirm the ACP configuration fields, runner environment forwarding, CLI-ticket store, and mobile login endpoints used below; the older citations elsewhere retain their original pins.

## Comparison table

| Dimension | `omnigent-ai/omnigent` (upstream) | `Qubasa/infra` | `Lassulus/superconfig` | `fosskar/buzz-flake` |
|---|---|---|---|---|
| 1 Packaging | PyPI wheel with bundled SPA and GHCR images; no native binary (`github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:.github/workflows/release-omnigent.yml:127-144`) | `uv2nix` source build of `v0.3.0` with a separate `buildNpmPackage` SPA bound to the removed `ap-web/` layout and a malformed writable-config patch (`github:Qubasa/infra@439ded26a84965b6c782b6277626b0d40a90f26d:pkgs/omnigent/package.nix:22-29`; `github:Qubasa/infra@439ded26a84965b6c782b6277626b0d40a90f26d:pkgs/omnigent/web-ui.nix:21-23`) | `buildPythonApplication` from the pinned `0.9.0` wheel with `pythonRelaxDeps` and a `PYTHONPATH` fix for the respawned daemon (`github:Lassulus/superconfig@afb34bfd269290c395d3cedd8a234a66e7d9ad62:5pkgs/omnigent/package.nix:78-164`) | Not compared; module-shape reference only (D8) |
| 2 Module surface | CLI only; no NixOS unit (`github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:omnigent/cli.py:3835-3872`) | None; workstation package binding that no machine installs (`github:Qubasa/infra@439ded26a84965b6c782b6277626b0d40a90f26d:machines/wintux/llm.nix:11-31`) | Direct `systemd.services.omnigent` with `DynamicUser`, SQLite in the state directory, hardening, no reusable module (`github:Lassulus/superconfig@afb34bfd269290c395d3cedd8a234a66e7d9ad62:2configs/omnigent.nix:106-171`) | Plain `nixosModules.buzz-server` wrapped by a thin clan service whose `server` role imports it and whose `client` role derives `relayUrl` from `roles.server.machines` with an exactly-one-server assertion (`github:fosskar/buzz-flake@6811fbd9bce5a4ec4889d2e6eb48fa75d1a7f4c7:flake.nix:57-64`; `github:fosskar/buzz-flake@6811fbd9bce5a4ec4889d2e6eb48fa75d1a7f4c7:modules/buzz-clan.nix:154-172`; `github:fosskar/buzz-flake@6811fbd9bce5a4ec4889d2e6eb48fa75d1a7f4c7:modules/buzz-clan.nix:264-299`) |
| 3 Proxy and TLS | Requires HTTP/2 TLS termination, WebSocket upgrades on `/v1`, unbuffered SSE (`github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:deploy/README.md:186-217`) | None for Omnigent; repository convention is nginx `forceSSL` plus ACME (`github:Qubasa/infra@439ded26a84965b6c782b6277626b0d40a90f26d:machines/gchq-local/gitea.nix:99-108`) | nginx ACME vhost, `proxyWebsockets`, one-day read and send timeouts (`github:Lassulus/superconfig@afb34bfd269290c395d3cedd8a234a66e7d9ad62:2configs/omnigent.nix:175-190`) | Not compared (D8) |
| 4 Secrets | Environment variables only; `_require` strips whitespace (`github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:omnigent/server/oidc.py:243-250`) | None for Omnigent; clan vars with `restartUnits` elsewhere (`github:Qubasa/infra@439ded26a84965b6c782b6277626b0d40a90f26d:machines/gchq-local/gitea.nix:6-10`) | One clan vars `EnvironmentFile` with cookie secret and prompted client credentials (`github:Lassulus/superconfig@afb34bfd269290c395d3cedd8a234a66e7d9ad62:2configs/omnigent.nix:83-104`) | Instance-scoped generator name `buzz-server-${instanceName}` (shape only; `github:fosskar/buzz-flake@6811fbd9bce5a4ec4889d2e6eb48fa75d1a7f4c7:modules/buzz-clan.nix:168-174`) |
| 5 OIDC and SSO | Native OIDC with issuer discovery, PKCE, domain allowlist, file-backed admin roster, no group claims (`github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:omnigent/server/oidc_access.py:1-30`; `github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:omnigent/server/admin_list.py:1-23`) | None; no identity provider deployed | pocket-id OIDC, `OMNIGENT_OIDC_SKIP_EMAIL_VERIFICATION`, email admin list (`github:Lassulus/superconfig@afb34bfd269290c395d3cedd8a234a66e7d9ad62:2configs/omnigent.nix:116-143`) | Not compared (D8) |
| 6 Runner and sandbox | Runner is a separate outbound WebSocket process; native harness specs run unsandboxed while the Linux default for other agents is bubblewrap binding `/usr`, `/lib*`, `/bin`, `/sbin` plus declared `read_paths` (`github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:deploy/README.md:219-259`; `github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:omnigent/inner/bwrap_sandbox.py:105-116`; `github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:omnigent/claude_native.py:3189-3193`; `github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:omnigent/codex_native.py:610-614`; `github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:omnigent/pi_native.py:260-264`) | Workstation CLI; wrapper `PATH` omits `bubblewrap` (`github:Qubasa/infra@439ded26a84965b6c782b6277626b0d40a90f26d:pkgs/omnigent/package.nix:81-87`) | No server-side runner; hosts are registered ad hoc from client shells and the only catalogued ACP agent declares `sandbox.type: none` (`github:Lassulus/superconfig@afb34bfd269290c395d3cedd8a234a66e7d9ad62:tools/covibe/flake-module.nix:92-114`; `github:Lassulus/superconfig@afb34bfd269290c395d3cedd8a234a66e7d9ad62:2configs/omnigent.nix:43-47`) | Not compared (D8) |
| 7 Buzz analogues | No Buzz, Redis, or relay; ACP is the shared protocol (`github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:omnigent/acp_cli_harnesses.py:1-20`) | None | covibe is a relay-style proxy, not Buzz (`github:Lassulus/superconfig@afb34bfd269290c395d3cedd8a234a66e7d9ad62:2configs/covibe.nix:61-80`) | The comparison system itself; only its module shape is used (D8) |
| 8 Maintenance intent | Fast-moving `main`; daily deployment changes; release cadence about weekly (`github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:CHANGELOG.md:8`) | Added once 2026-07-27, never revised, orphaned by 2026-09-04 (`github:Qubasa/infra@439ded26a84965b6c782b6277626b0d40a90f26d:machines/wintux/llm.nix:11`) | One-week personal deployment at `0.9.0`, patched for one machine (`github:Lassulus/superconfig@afb34bfd269290c395d3cedd8a234a66e7d9ad62:5pkgs/omnigent/package.nix:80`) | Not compared (D8) |

## Recommended architecture

### D1 Host placement

Run the Omnigent server, its PostgreSQL database, and the always-on co-located runner on `magnetite` under explicit systemd memory limits; S7 adds `stibnite` and S8 adds `pyrite` as hosts in the same clan instance.
The laptop implementations do not imply activation or runtime acceptance; this workflow's deploy phase still activates only magnetite.

`magnetite` is a Hetzner `cx53` with 16 vCPU and 32 GB RAM that already hosts Kanidm, synapse, Gitea, buildbot, and nginx (`github:cameronraysmith/vanixiets@590f75195cc7acbb3926d39397bf860c2c6efc65:modules/terranix/hetzner.nix:24-30`; `github:cameronraysmith/vanixiets@590f75195cc7acbb3926d39397bf860c2c6efc65:modules/machines/nixos/magnetite/default.nix:39-57`), and the 2026-09-02 audit measured 20 GiB available of 30.6 GiB with idle CPU and zero IO wait (`github:cameronraysmith/vanixiets@590f75195cc7acbb3926d39397bf860c2c6efc65:docs/notes/development/incidents/2026-09-02-nixbot-eval-throughput-magnetite-storage-audit.md:192-199`), while the buildbot sizing comment reserves about 24 GiB for everything other than eval workers and does not count Omnigent (`github:cameronraysmith/vanixiets@590f75195cc7acbb3926d39397bf860c2c6efc65:modules/nixos/buildbot.nix:161-165`).
Upstream documents the server working set as about 512 MB to 1 GB and its compose template provisions `postgres:16-alpine` beside the server (`github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:deploy/README.md:181-184`; `github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:deploy/docker/docker-compose.yaml:26-27`), so the proposed budget is `MemoryHigh=2G` and `MemoryMax=3G` on the server unit and `MemoryHigh=6G` and `MemoryMax=8G` on the runner unit, leaving the buildbot reservation intact (`https://www.freedesktop.org/software/systemd/man/261/systemd.resource-control.html` fetched 2026-09-06).
The runner is co-located because a runner needs only an outbound HTTPS connection to the server (`github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:deploy/README.md:219-235`) and because `magnetite` is the only always-on machine in the fleet: `pyrite` is an `x86_64-linux` ZeroTier-only laptop that suspends and hibernates (`github:cameronraysmith/vanixiets@590f75195cc7acbb3926d39397bf860c2c6efc65:modules/clan/inventory/machines.nix:77-86`; `github:cameronraysmith/vanixiets@590f75195cc7acbb3926d39397bf860c2c6efc65:modules/machines/nixos/pyrite/default.nix:218-224`) and `stibnite` is an `aarch64-darwin` controller (`github:cameronraysmith/vanixiets@590f75195cc7acbb3926d39397bf860c2c6efc65:modules/clan/inventory/machines.nix:99-108`).
Placing both roles on `magnetite` first exercises the whole path with one machine; all runners use the same outbound transport and server URL, while S8 generalizes the host role's account selection (D7).
Run a single-worker server process, not multiple workers or replicas.
CLI-login tickets live in the process-local `_cli_tickets` dictionary, so minting, callback fulfilment, and polling must reach that same process; PostgreSQL does not share these tickets (`/Users/crs58/ghq/github.com/omnigent-ai/omnigent@f04b0354fb5344c1ea8b92795ceb6760a9ad7595:omnigent/server/routes/auth.py:148-150,528-591`).
We deliberately defer a PostgreSQL backup system, monitoring, and observability; real backups belong in a separate clan-native change alongside the existing ZFS snapshot work.
The mandatory pre-deploy `pg_dump` in D3 is a stopgap rollback artifact, not that backup system.

Reversing evidence: measured resident memory of server plus runner plus agent sessions that cannot fit under the limits without starving Kanidm or synapse, or a fleet machine that becomes always-on and is better placed for the runner than the shared VPS.

### D2 Packaging

Package the released `v0.13.0` wheel from PyPI with `buildPythonPackage` at `pkgs/by-name/omnigent/package.nix`, and expose `omni` and `omnigent` with shebangs pointing to a `python3.withPackages` interpreter containing that library and its dependencies.
Pin the sibling `omnigent-client` and `omnigent-ui-sdk` wheels to the same `0.13.0` version.
Use the tagged release as the current source of truth; older research citations remain evidence only where the release comparison confirms unchanged behaviour.

Superconfig demonstrates the wheel recipe the plan adapts: `buildPythonApplication` on the PyPI wheel with `pythonRelaxDeps` for pins that lag nixpkgs and a `PYTHONPATH` prefix so the CLI's `sys.executable -m omnigent.host._daemon_entry` respawn can import the package (`github:Lassulus/superconfig@afb34bfd269290c395d3cedd8a234a66e7d9ad62:5pkgs/omnigent/package.nix:78-164`; `github:Lassulus/superconfig@afb34bfd269290c395d3cedd8a234a66e7d9ad62:5pkgs/omnigent/package.nix:152-160`); Qubasa's `uv2nix` source build targets `v0.3.0` and a removed web layout and is not reused (`github:Qubasa/infra@439ded26a84965b6c782b6277626b0d40a90f26d:pkgs/omnigent/package.nix:22-29`).
The PYTHONPATH-only wrapper is superseded by the S4 deployment evidence reported on 2026-09-08: Claude Code Stop hooks on magnetite fail with `No module named 'omnigent'` from the bare `/nix/store/...-python3-3.14.6/bin/python3.14`, leaving responses visible in the terminal but absent from the web view.
In `v0.13.0`, the Claude bridge still selects `python_executable or sys.executable` and registers the isolated hook as `<python> -I -m omnigent.harnesses.claude_native.hook` (`/Users/crs58/ghq/github.com/omnigent-ai/omnigent@eebef804e1fe4beddc61ea232b951cddddd7f890:omnigent/harnesses/claude_native/bridge.py:1585,1678,1714,1742,1868`).
The removed `omnigent.claude_native_hook` module must not appear in package imports or executable probes.
Foreign subprocesses cannot rely on the CLI's inherited environment, and `-I` ignores `PYTHONPATH` even when it is inherited.
The replacement interpreter must import Omnigent under `env -i` and isolated mode; keep the existing version, package-build, and CLI `--help` gates.
The vanixiets `pkgs/by-name` tree is flat with `pkgsNameSeparator = "-"`, so the file is `pkgs/by-name/omnigent/package.nix` and the attribute is `flake.packages.<system>.omnigent` (`github:cameronraysmith/vanixiets@590f75195cc7acbb3926d39397bf860c2c6efc65:modules/nixpkgs/per-system.nix:51-52`).
The `v0.12.0` → `v0.13.0` comparison leaves `omnigent/server/oidc.py` byte-identical; the auth route extracts token validation and adds optional `reauth=1` without changing ordinary OIDC login (`github:omnigent-ai/omnigent@eebef804e1fe4beddc61ea232b951cddddd7f890:omnigent/server/routes/auth.py:177-222,340-371,844-911`).
The tunnel URL, protocol major 1, config-home precedence, host identity and ACP schema retain the deployed contract; this release needs no NixOS, Darwin, Clan, OIDC or ACP configuration change.
The new tmux floor is 3.3; pinned nixpkgs and the observed fleet provide 3.7b.
`omnigent host reset-id` is shipped in 0.13.0 but remains a recovery operation, not an upgrade action.
Runtime tools for sessions (`tmux`, `git`, `uv`, `nodejs_22`, bare `python3`, `bubblewrap`, and the harness CLIs) are supplied by the runner unit's `path` in D7 rather than baked into the package wrapper, so the package stays harness-agnostic and the server unit carries no agent toolchain.
`psycopg` remains optional upstream: `v0.13.0` moves `psycopg[binary]<4,>=3.1` into the `postgres` extra, which `databricks` now includes; D3 still needs the driver explicitly.
The release metadata adds no mandatory dependency beyond the sibling version pins, so retain all existing dependencies and the five `pythonRelaxDeps` entries; do not enable KMS, Vault or sandbox-provider extras.
The Nix derivation substitutes `python3Packages.psycopg` for upstream's `psycopg[binary]`; pinned nixpkgs propagates `psycopg-c` linked against Nix `libpq` (`/nix/store/0r5rmqimlyq2qf8vjv9xk035shvfmrsm-source/pkgs/development/python-modules/psycopg/default.nix:61-88,165-168`).
The Python line is the pinned nixpkgs default `python3Packages`, and any dependency the wheel pins tighter than nixpkgs ships is relaxed with `pythonRelaxDeps`.

Reversing evidence: a `v0.13.0` wheel that fails Alembic migration against PostgreSQL 16, a dependency absent from the pinned `python3Packages` set, or a required behaviour contradicted by the tagged source.

### D3 Database

Use the shared `services.postgresql` instance on `magnetite` with an `omnigent` database owned by an `omnigent` role over Unix-socket peer authentication at `/run/postgresql`, and order the server unit after `postgresql.target`.

`services.postgresql.ensureDatabases` is `listOf str` and creates a database only when absent (`github:NixOS/nixpkgs@85f62611fa3f3eacbcfe3bc7a6d6518b443ca442:nixos/modules/services/databases/postgresql.nix:421-435`; `github:NixOS/nixpkgs@85f62611fa3f3eacbcfe3bc7a6d6518b443ca442:nixos/modules/services/databases/postgresql.nix:915-917`), and `ensureUsers` is a list of submodules with `name`, `ensureDBOwnership`, and `ensureClauses`, where `ensureDBOwnership = true` emits `ALTER DATABASE ... OWNER TO` and asserts the name also appears in `ensureDatabases` (`github:NixOS/nixpkgs@85f62611fa3f3eacbcfe3bc7a6d6518b443ca442:nixos/modules/services/databases/postgresql.nix:436-490`; `github:NixOS/nixpkgs@85f62611fa3f3eacbcfe3bc7a6d6518b443ca442:nixos/modules/services/databases/postgresql.nix:99-116`).
Both are list options, so an Omnigent module that appends `ensureDatabases = [ "omnigent" ]` and one owner entry merges additively with the buildbot-nix master module that enables the instance and with the synapse module's entries, and does not disable, replace, or re-initialise the shared cluster (`github:nix-community/buildbot-nix@d193d375fe5c4be29f13dc34552903cae6813b07:nixosModules/master.nix:1081-1090`; `github:cameronraysmith/vanixiets@590f75195cc7acbb3926d39397bf860c2c6efc65:modules/nixos/matrix.nix:364-372`).
The default `pg_hba.conf` tail is `local all all peer` appended with `mkAfter`, so a static `omnigent` system user connecting over the socket as the `omnigent` role needs no password (`github:NixOS/nixpkgs@85f62611fa3f3eacbcfe3bc7a6d6518b443ca442:nixos/modules/services/databases/postgresql.nix:688-697`; `github:NixOS/nixpkgs@85f62611fa3f3eacbcfe3bc7a6d6518b443ca442:nixos/modules/services/databases/postgresql.nix:488-500`), which is why the server runs as a static user rather than `DynamicUser` and why the URL is `postgresql:///omnigent?host=/run/postgresql`, the form synapse and Gitea already use (`github:cameronraysmith/vanixiets@590f75195cc7acbb3926d39397bf860c2c6efc65:modules/nixos/matrix.nix:239-242`; `github:cameronraysmith/vanixiets@590f75195cc7acbb3926d39397bf860c2c6efc65:modules/nixos/gitea.nix:76-81`).
The socket directory is `/run/postgresql` because the pinned packages patch `DEFAULT_PGSOCKET_DIR` and the unit declares `RuntimeDirectory = "postgresql"` (`github:NixOS/nixpkgs@85f62611fa3f3eacbcfe3bc7a6d6518b443ca442:pkgs/servers/sql/postgresql/patches/socketdir-in-run-13+.patch:8`; `github:NixOS/nixpkgs@85f62611fa3f3eacbcfe3bc7a6d6518b443ca442:nixos/modules/services/databases/postgresql.nix:789`).
The cluster is PostgreSQL 16: `services.postgresql.package` defaults through `mkDefault` by `system.stateVersion`, `magnetite` declares `"25.05"`, and no module or input on the host sets `package` (`github:NixOS/nixpkgs@85f62611fa3f3eacbcfe3bc7a6d6518b443ca442:nixos/modules/services/databases/postgresql.nix:647-684`; `github:cameronraysmith/vanixiets@590f75195cc7acbb3926d39397bf860c2c6efc65:modules/machines/nixos/magnetite/default.nix:74`); the plan does not pin or override the shared package.
The cognee module, which forces `listen_addresses` and adds `scram-sha-256` rules, is not in the `magnetite` import list, so the shared instance listens on `localhost` and the peer rule above is the one in effect (`github:cameronraysmith/vanixiets@590f75195cc7acbb3926d39397bf860c2c6efc65:modules/nixos/cognee.nix:191-195`; `github:cameronraysmith/vanixiets@590f75195cc7acbb3926d39397bf860c2c6efc65:modules/machines/nixos/magnetite/default.nix:39-57`).
Ensured databases and roles are created by `postgresql-setup.service`, a oneshot that runs after `postgresql.service`, and `postgresql.target` requires both units (`github:NixOS/nixpkgs@85f62611fa3f3eacbcfe3bc7a6d6518b443ca442:nixos/modules/services/databases/postgresql.nix:870-881`; `github:NixOS/nixpkgs@85f62611fa3f3eacbcfe3bc7a6d6518b443ca442:nixos/modules/services/databases/postgresql.nix:744-752`), so the server unit declares `after` and `requires` on `postgresql.target`, as buildbot-nix does, rather than on `postgresql.service` alone, which could start Omnigent's Alembic migration before the `omnigent` database exists (`github:nix-community/buildbot-nix@d193d375fe5c4be29f13dc34552903cae6813b07:nixosModules/master.nix:1047`).
`CREATE DATABASE` is issued without locale or encoding arguments, so the `omnigent` database inherits the cluster defaults (`github:NixOS/nixpkgs@85f62611fa3f3eacbcfe3bc7a6d6518b443ca442:nixos/modules/services/databases/postgresql.nix:915-917`); whether Omnigent's schema cares is Q3.
Four new Alembic migrations run automatically at server start: `ga1b2c3d4e5f` → `gb1b2c3d4e5f` → `gc1b2c3d4e5f` → `gd1b2c3d4e5f` → `ge1b2c3d4e5f`.
They add nullable host termination/deletion fields, then add and remove a background-title preference (`github:omnigent-ai/omnigent@eebef804e1fe4beddc61ea232b951cddddd7f890:omnigent/db/migrations/versions/{gb1b2c3d4e5f_add_terminating_sandbox_id,gc1b2c3d4e5f_add_hosts_deleted_at,gd1b2c3d4e5f_add_background_session_titles_user_setting,ge1b2c3d4e5f_drop_background_session_titles_user_setting}.py:18-34`).
Migration failure is fatal and presents as a service restart loop, not a degraded but usable server (`github:omnigent-ai/omnigent@eebef804e1fe4beddc61ea232b951cddddd7f890:omnigent/db/utils.py:512-527,686-736`).
**0.12.0 rejects a database at a newer revision, so a binary rollback alone cannot recover** (`github:omnigent-ai/omnigent@f04b0354fb5344c1ea8b92795ceb6760a9ad7595:omnigent/db/utils.py:502-522`).

Accepted operational decision: do not build a PostgreSQL backup system now because this deployment uses the Omnigent database only for host registrations and session rows.
Take a single `pg_dump` of `omnigent` on magnetite immediately before each deploy as the rollback artifact.
The deploy phase's `updateMachine` runs it before `clan machines update`, using a timestamped private file under `/var/backups/omnigent/`; absent, zero-length or failed dumps block the update.
It persists the path and byte size in an adjacent `<dump>.receipt.json` before activation and includes both in the update receipt; the SSH capture log retains them even if activation later fails.
This same-machine artifact is a stopgap pending real clan-native backups alongside the existing ZFS snapshot work, not protection against loss of magnetite.
If migration fails, the accepted recovery is a human decision to restore the dump with the matching old generation or reset the Omnigent database; the workflow performs neither automatically.
We accept the reset cost: host re-registration with a new `host_id` per host, re-login on every host, and loss of conversation history; restoring instead recovers only what the pre-deploy dump contains.
Quiesce sessions before deployment and stop server writes before restore-or-reset; never merely switch back to 0.12.0 against the migrated database.

Reversing evidence: an Omnigent Alembic migration that requires a specific collation or encoding the cluster default does not provide, a `pg_hba.conf` rule added by another module that precedes the peer rule and rejects the socket connection, or a change to `system.stateVersion` or `services.postgresql.package` that moves the cluster off major 16.

### D4 Authentication

Provision a confidential Kanidm OAuth2 client `omnigent` whose only scope map is a new group `omnigent_users = [ "openid" "profile" "email" ]`, point Omnigent at issuer `https://accounts.scientistexperience.net/oauth2/openid/omnigent`, and leave `OMNIGENT_OIDC_SKIP_EMAIL_VERIFICATION` unset.

The client is declared with the options that exist at the pinned `services.kanidm.provision.systems.oauth2.<name>` surface, namely `displayName`, `originUrl`, `originLanding`, `basicSecretFile`, `preferShortUsername`, and `scopeMaps`, with `public`, `enableLegacyCrypto`, `allowInsecureClientDisablePkce`, `enableLocalhostRedirects`, `supplementaryScopeMaps`, and `claimMaps` left at their defaults (`github:NixOS/nixpkgs@85f62611fa3f3eacbcfe3bc7a6d6518b443ca442:nixos/modules/services/security/kanidm.nix:584-588`; `github:NixOS/nixpkgs@85f62611fa3f3eacbcfe3bc7a6d6518b443ca442:nixos/modules/services/security/kanidm.nix:590-726`), which is the shape the deployed `synapse` client already has (`github:cameronraysmith/vanixiets@590f75195cc7acbb3926d39397bf860c2c6efc65:modules/nixos/kanidm.nix:183-212`).
`originUrl` is `https://omni.scientistexperience.net/auth/callback` because Omnigent's redirect URI is `OMNIGENT_OIDC_REDIRECT_URI` or `https://<OMNIGENT_DOMAIN>/auth/callback` (`github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:omnigent/server/oidc.py:243-278`).
S6 adds the Kanidm tile's `imageFile` through `pkgs.fetchurl`, following the Matrix client precedent in `modules/nixos/kanidm.nix`.
Use `docs/images/omnigent-logo.svg` at Omnigent commit `ea89e38cb2488c003cec06ae123640be0c97eb5d`, with hash `sha256-ugW4JnZsXeq4nd/MTxbQnLg/7b7lVLUmceNcicj52fs=`.
This is the 1024x1024 square mark; the platform-assets 1734x454 wordmark fits a square tile poorly, while the favicon/vscode copies are only 32x32.
A new group is used rather than `matrix_users` because Kanidm admits a request only when every requested scope is in the union of the scope maps of groups the identity belongs to, returning `AccessDenied` otherwise (`local-kanidm@ed10baa494adc1549c2e9e3d750465cc1052a7d1:server/lib/src/idm/oauth2.rs:3487-3514`).
Membership of `omnigent_users` gates admission independently of Matrix membership; declare the group beside `matrix_users` with `members = [ ]` and `overwriteMembers = false`, and grant membership operationally with `kanidm group add-members omnigent_users <user>` (`modules/nixos/kanidm.nix:167-181`).
The issuer is the server origin with path `/oauth2/openid/{client_id}` and no trailing slash (`local-kanidm@ed10baa494adc1549c2e9e3d750465cc1052a7d1:server/lib/src/idm/oauth2.rs:961-980`).
The configured origin is `https://accounts.scientistexperience.net`, so `OMNIGENT_OIDC_ISSUER` is exactly the decision string above (`modules/nixos/kanidm.nix:46,128-130`).
Omnigent accepts `ES256` when validating the `id_token` against discovery JWKS with the client id as audience (`github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:omnigent/server/routes/auth.py:847-882`).
Kanidm signs with `ES256` unless legacy crypto is enabled, so `enableLegacyCrypto` stays `false` (`local-kanidm@ed10baa494adc1549c2e9e3d750465cc1052a7d1:server/lib/src/idm/oauth2.rs:918-941`).
Omnigent sends PKCE S256, and Kanidm requires PKCE for confidential clients by default; leave `allowInsecureClientDisablePkce` at its default (`github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:omnigent/server/routes/auth.py:206-214`; `local-kanidm@ed10baa494adc1549c2e9e3d750465cc1052a7d1:server/lib/src/idm/oauth2.rs:733-736`).
Omnigent posts `client_id` and `client_secret` in the token-exchange body, and Kanidm accepts and advertises `client_secret_post` (`github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:omnigent/server/routes/auth.py:288-306`; `local-kanidm@ed10baa494adc1549c2e9e3d750465cc1052a7d1:server/lib/src/idm/oauth2.rs:676-690,3164-3167`).
Omnigent reads only `claims.get("email")` from the `id_token`, rejects a missing or empty value, and when the claim name is the default `email` requires `email_verified` to be Boolean `true` or the string `"true"` (`github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:omnigent/server/routes/auth.py:958-968`; `github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:omnigent/server/routes/auth.py:842-844`; `github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:omnigent/server/routes/auth.py:999`); it reads no `name`, `preferred_username`, `groups`, or role claim and calls no userinfo endpoint on this path (`github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:omnigent/server/oidc.py:159-161`).
Kanidm's claim builder emits `email` as the account's primary mail and `email_verified` as `Some(true)` when the granted scopes contain `email` and the account has primary mail, and emits neither key otherwise (`local-kanidm@ed10baa494adc1549c2e9e3d750465cc1052a7d1:server/lib/src/idm/oauth2.rs:3345-3379`).
The field is `Option<bool>` with `skip_serializing_if`; this builder never emits `email_verified: false` (`github:kanidm/compact-jwt@95a3eb9cbc9e9c3272a18ed243ee75d08c291f4e:src/oidc.rs:70-72`).
The `email_verified` question is therefore closed statically: with the default scopes `openid email profile` (`github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:omnigent/server/oidc.py:359`) every `omnigent_users` member with a primary mail passes Omnigent's gate, the waiver stays unset, and the only failure mode is an account without `mail`, which yields no `email` key and the log line `'email' claim is missing`, fixed by adding a mail address to the person record rather than by the waiver.
The claim trusts mail administration, not a mailbox challenge: the default self-write rules do not grant `mail`; self-write requires the initially empty `idm_people_self_mail_write` group, while `idm_people_admins` can administer mail (`local-kanidm@ed10baa494adc1549c2e9e3d750465cc1052a7d1:server/lib/src/migration_data/dl15/access.rs:908-926,968-1031,1352-1379`; `local-kanidm@ed10baa494adc1549c2e9e3d750465cc1052a7d1:server/lib/src/migration_data/dl15/groups.rs:325-332`).
Two operational invariants follow: every person who should log in to Omnigent has a primary `mail` on the record, and `idm_people_self_mail_write` stays empty; the access-control argument is read from the domain level 15 migration data, and whether the deployed domain has reached level 15 is Q4.
`preferShortUsername = true` is retained for consistency with synapse but does not affect Omnigent, which does not read `preferred_username`.
Leave `OMNIGENT_OIDC_EMAIL_CLAIM` at its default rather than using a non-email identity claim that requires the verification waiver (`github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:omnigent/server/routes/auth.py:976-992`).
`OMNIGENT_OIDC_ALLOWED_DOMAINS` stays unset; Kanidm group membership gates admission, while the file-backed admin roster grants Omnigent operator privileges to `cameron.ray.smith@gmail.com` only.
Set `OMNIGENT_ADMIN_LIST_PATH` to the roster file containing that primary email, one address per line; the admin roster does not bypass Kanidm's scope-map gate (`github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:omnigent/server/admin_list.py:1-23,74-83`; `github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:omnigent/server/routes/auth.py:374-415`).
`OMNIGENT_OIDC_ALLOW_INVITES` remains unset.
This resolves former Q6 in place: the operator's primary address is outside `scientistexperience.net`, and admission should follow the app group rather than an email-domain restriction.
Omnigent mints its own eight-hour session cookie and does not use the IdP refresh token; retain the default session TTL (`github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:omnigent/server/routes/auth.py:418-423`; `github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:omnigent/server/oidc.py:280`).
Kanidm's 15-minute token expiry does not set the browser-session lifetime (`local-kanidm@ed10baa494adc1549c2e9e3d750465cc1052a7d1:server/lib/src/constants/mod.rs:189-191`).
`OMNIGENT_DEVICE_GRANT_ENABLED` stays unset because the runner login path in D7 uses the browser ticket flow, not the device grant, and the `/oauth/token` refresh endpoint the runner needs is mounted in OIDC mode without that flag (`github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:omnigent/server/app.py:3236-3298`; `github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:omnigent/server/routes/device_auth.py:1-30`).
The read-only decoded-`id_token` probe from `research/kanidm-source.md` remains available as an optional diagnostic in the verification plan and is no longer an open question.

The shipped iOS and Android apps are WebView shells that hand login off to the system browser through Omnigent's `/auth/cli-login` ticket flow.
The shell posts for a ticket, opens the returned same-origin login URL in the system browser, polls `/auth/cli-poll`, and installs the returned session token in the WebView cookie store (`/Users/crs58/ghq/github.com/omnigent-ai/omnigent@f04b0354fb5344c1ea8b92795ceb6760a9ad7595:web/ios/Omnigent/OidcLoginManager.swift:13-120`; `web/android/app/src/main/java/ai/omnigent/android/OidcLoginManager.kt:60-193` at the same release).
Only the Omnigent server exchanges the authorization code with Kanidm, so one confidential client suffices for laptop browsers and these mobile shells.
Do not add a public mobile client, custom-scheme OAuth redirect, or device-grant requirement for this path.
Phone passkey and laptop cross-device usability still require operator testing; the server's single-worker restriction is necessary for the shared ticket flow, not evidence of a successful mobile login.
Electron system-browser OIDC handoff [#4650](https://github.com/omnigent-ai/omnigent/pull/4650) and [#4649](https://github.com/omnigent-ai/omnigent/issues/4649) remain OPEN at 0.13.0 (checked 2026-09-09).
The browser-login workaround for Electron passkeys therefore stands; this release does not enable Electron's platform authenticator.

Reversing evidence: a decoded `id_token` from the deployed server for an `omnigent_users` member with a primary mail that lacks `email_verified: true`, a Kanidm upgrade whose claim builder changes the `mail_primary` rule, or an Omnigent revision that starts reading a claim other than `email` on the generic OIDC path.

### D5 Secrets

Generate the Kanidm client secret with a `kanidm-oauth2-omnigent` clan vars generator in `modules/nixos/kanidm.nix`, generate the cookie secret with an instance-scoped generator named `omnigent-cookie-secret-${instanceName}` declared by the plain server module, and pass both to the server through systemd `EnvironmentFile` entries; the runner's login token is manual local state and not a clan var.

The `kanidm-oauth2-synapse` generator is the precedent: it emits one secret file named `secret`, owned by `kanidm` with mode `0400`, whose `restartUnits` lists `kanidm.service` and `matrix-synapse.service` so a regenerated secret restarts both sides (`github:cameronraysmith/vanixiets@590f75195cc7acbb3926d39397bf860c2c6efc65:modules/nixos/kanidm.nix:106-121`); `basicSecretFile` reads `files."secret".path` (`github:cameronraysmith/vanixiets@590f75195cc7acbb3926d39397bf860c2c6efc65:modules/nixos/kanidm.nix:210`), and the synapse consumer loads the same file through systemd `LoadCredential` and points `client_secret_path` at `/run/credentials/matrix-synapse.service/oidc-secret` (`github:cameronraysmith/vanixiets@590f75195cc7acbb3926d39397bf860c2c6efc65:modules/nixos/matrix.nix:345`; `github:cameronraysmith/vanixiets@590f75195cc7acbb3926d39397bf860c2c6efc65:modules/nixos/matrix.nix:304`).
The `kanidm-oauth2-omnigent` generator copies that shape for its `secret` file, owned by `kanidm` and read by `basicSecretFile`, and adds a second file `env`, owned by `omnigent`, holding the line `OMNIGENT_OIDC_CLIENT_SECRET=<value>` for the server's `EnvironmentFile`, because Omnigent reads the client secret from the environment rather than from a credential path; this second file is the one deviation from the synapse carrier, and the two files share one `restartUnits` list of `kanidm.service` and `omnigent.service`.
The Kanidm generator keeps a fixed name because the Kanidm client `systems.oauth2.omnigent` is a single plain-module declaration, not part of the clan service, and the client id is the fixed string `omnigent` (D4).
The cookie secret is Omnigent-only, so its generator lives with the server: the plain module `flake.modules.nixos.omnigent` declares the generator under a name taken from an option `services.omnigent.cookieSecretGenerator` with default `omnigent-cookie-secret`, and the clan `server` role sets that option to `omnigent-cookie-secret-${instanceName}` so two instances on one machine cannot collide, following the `buzz-server-${instanceName}` shape (`github:fosskar/buzz-flake@6811fbd9bce5a4ec4889d2e6eb48fa75d1a7f4c7:modules/buzz-clan.nix:168-174`) and the pinned `perInstance` contract that supplies `instanceName` and recommends instance-scoped unit and generator names (`github:clan-lol/clan-core@1c21a2388ffbf9a957a60f58d18757420666cc43:lib/inventory/distributed-service/service-module.nix:670-705`; `github:clan-lol/clan-core@1c21a2388ffbf9a957a60f58d18757420666cc43:lib/inventory/distributed-service/service-module.nix:615-630`); for the instance named `omnigent` the generator is `omnigent-cookie-secret-omnigent`.
`OMNIGENT_OIDC_COOKIE_SECRET` is required by `OIDCConfig.from_env` and has no default (`github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:omnigent/server/oidc.py:243-278`), so it is generated rather than prompted.
The server unit lists both generated env files in `EnvironmentFile`, which is a plain `serviceConfig` key NixOS passes through unchanged (`github:NixOS/nixpkgs@85f62611fa3f3eacbcfe3bc7a6d6518b443ca442:nixos/lib/systemd-lib.nix:353-365`); `LoadCredential` was not chosen because Omnigent reads environment variables, not credential files.
No harness credential becomes a clan var in the first deployment: Claude Code, Codex, Pi, and Atomic credentials and the runner's Omnigent login token remain under the runner OS user's home (D7).
No sops entry or `secrets/` change is required beyond the two generators.

The preceding restriction records the legacy first deployment, introduced on 2026-09-07 in `121b549ce8`.
The approved dedicated-worker credential slice below supersedes it only for explicitly selected static worker grants; the legacy runner and server remain unchanged.

Reversing evidence: a second consumer of the Kanidm client secret that needs a different owner or restart set, or an Omnigent revision that reads its secrets from files rather than environment variables, which would make `LoadCredential` the better carrier.

### D6 Ingress

Terminate TLS with nginx on `magnetite` in a `omni.scientistexperience.net` virtual host using `enableACME`, `forceSSL`, one `/` location with `proxyPass` to the loopback server port and `proxyWebsockets = true`, and location `extraConfig` setting `proxy_read_timeout 1d;`, `proxy_send_timeout 1d;`, and `proxy_buffering off;`, with the Cloudflare record an unproxied CNAME to `magnetite.scientistexperience.net`.

`enableACME`, `forceSSL`, `proxyPass`, `proxyWebsockets`, and location `extraConfig` are the pinned option names, and `forceSSL` emits the plain-HTTP redirect block beside the ACME challenge location (`github:NixOS/nixpkgs@85f62611fa3f3eacbcfe3bc7a6d6518b443ca442:nixos/modules/services/web-servers/nginx/vhost-options.nix:111-120`; `github:NixOS/nixpkgs@85f62611fa3f3eacbcfe3bc7a6d6518b443ca442:nixos/modules/services/web-servers/nginx/location-options.nix:37-45`; `github:NixOS/nixpkgs@85f62611fa3f3eacbcfe3bc7a6d6518b443ca442:nixos/modules/services/web-servers/nginx/location-options.nix:47-55`; `github:NixOS/nixpkgs@85f62611fa3f3eacbcfe3bc7a6d6518b443ca442:nixos/modules/services/web-servers/nginx/default.nix:479-490`), matching the synapse vhost on the host (`github:cameronraysmith/vanixiets@590f75195cc7acbb3926d39397bf860c2c6efc65:modules/nixos/matrix.nix:470-513`).
`proxyWebsockets = true` emits exactly `proxy_http_version 1.1;`, `proxy_set_header Upgrade $http_upgrade;`, and `proxy_set_header Connection $connection_upgrade;` and no timeout directive (`github:NixOS/nixpkgs@85f62611fa3f3eacbcfe3bc7a6d6518b443ca442:nixos/modules/services/web-servers/nginx/default.nix:545-549`), which the runner tunnel at `wss://omni.scientistexperience.net/v1/hosts/{host_id}/tunnel` needs (`github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:omnigent/host/connect.py:1329-1338`); the `/v1/runner/tunnel` path named in the upstream README is obsolete and is not used.
`magnetite` imports the srvos nginx mixin, which sets `recommendedProxySettings = mkDefault true`, so the `http` block already carries the forwarding headers and a 60-second `proxy_read_timeout` from `proxyTimeout` (`github:cameronraysmith/vanixiets@590f75195cc7acbb3926d39397bf860c2c6efc65:modules/machines/nixos/magnetite/default.nix:32`; `github:nix-community/srvos@a00436b148ec1c2f54f60e3973af197d7c7d8009:nixos/mixins/nginx.nix:9-17`; `github:NixOS/nixpkgs@85f62611fa3f3eacbcfe3bc7a6d6518b443ca442:nixos/modules/services/web-servers/nginx/default.nix:105-112`); the one-day timeouts are therefore location-level overrides in `extraConfig`, as superconfig does, rather than a change to the module-level `proxyTimeout` that would affect every vhost on the host (`github:Lassulus/superconfig@afb34bfd269290c395d3cedd8a234a66e7d9ad62:2configs/omnigent.nix:180-189`; `github:NixOS/nixpkgs@85f62611fa3f3eacbcfe3bc7a6d6518b443ca442:nixos/modules/services/web-servers/nginx/default.nix:674-681`).
Location `extraConfig` is emitted after the generated directives and before the recommended-header include, so the location still forwards `Host` and `X-Forwarded-*` (`github:NixOS/nixpkgs@85f62611fa3f3eacbcfe3bc7a6d6518b443ca442:nixos/modules/services/web-servers/nginx/location-options.nix:126-132`; `github:NixOS/nixpkgs@85f62611fa3f3eacbcfe3bc7a6d6518b443ca442:nixos/modules/services/web-servers/nginx/default.nix:566-569`).
No NixOS nginx option mentions `proxy_buffering` or `X-Accel-Buffering` at the pin, so SSE buffering is controlled either by `proxy_buffering off;` in `extraConfig` or by nginx honouring the `X-Accel-Buffering: no` response header the server sets on its SSE event stream (`github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:omnigent/server/routes/sessions/routes_events.py:2190-2199`); the plan sets the directive explicitly so that event streaming does not depend on a header the NixOS module neither configures nor guarantees, and the verification plan still observes an SSE stream end to end (Q2 records the trade-off).
The Cloudflare record stays an unproxied CNAME, as the existing `magnetite` records are, each with `ttl = 1` and `proxied = false` (`github:cameronraysmith/vanixiets@590f75195cc7acbb3926d39397bf860c2c6efc65:modules/terranix/cloudflare.nix:52-133`), because Cloudflare's proxied WebSocket and long-poll limits would otherwise interpose on the tunnel and ACME HTTP-01 must reach nginx directly.
The public firewall already opens TCP 80 and 443 (`github:cameronraysmith/vanixiets@590f75195cc7acbb3926d39397bf860c2c6efc65:modules/machines/nixos/magnetite/default.nix:444-455`), and the server binds loopback only.

Reversing evidence: a tunnel disconnect trace showing nginx closing idle WebSockets despite the one-day timeouts, or an SSE observation in verification that shows events delayed with `proxy_buffering off;` in place.

### D7 Sandbox and runner

Deploy the co-located runner as the declarative system service `omnigent-host.service`, with `User = cameron` and foreground command `omnigent host --server https://omni.scientistexperience.net`.
Enable Claude Code, Codex, Pi, Atomic over pi-acp, and omp over its own-ACP entry; accept unsandboxed sessions initially and harden later in the order dedicated user first and `enforce_sandbox` second.

Never daemonize this unit with `--background` or run `omnigent host enable` alongside it.
The CLI-to-daemon environment filter drops `PI_*` values before the host-to-runner forwarding step; naming them later in `OMNIGENT_RUNNER_ENV_PASSTHROUGH` cannot restore lost values (`/Users/crs58/ghq/github.com/omnigent-ai/omnigent@ea89e38cb2488c003cec06ae123640be0c97eb5d:omnigent/cli.py:681-727,3267-3317`).
Use the explicit `--server` option rather than relying on positional shorthand; systemd owns the foreground process and its lifecycle.
The `cameron` account receives the Home Manager `ai` aggregate, including Atomic, so the runner can use the same `~/.claude`, `~/.codex`, `~/.pi/agent`, and `~/.atomic/agent` state as the operator (`modules/home/users/aliases.nix:17-22`; `modules/home/users/crs58/meta.nix:15-32`; `modules/home/ai/atomic/default.nix:33-70,116`).
The declarative form is a system service rather than a Home Manager user service because the clan `host` role emits a `nixosModule`, because a system unit needs neither `loginctl enable-linger` nor a user session to start at boot, and because vanixiets already runs an agent under a named user this way: the hermes-agent clan service defaults `serviceUser` to `cameron`, derives the home from `config.users.users.${serviceUser}.home`, and sets `User = settings.serviceUser` on a system unit (`github:cameronraysmith/vanixiets@590f75195cc7acbb3926d39397bf860c2c6efc65:modules/clan/services/hermes-agent/flake-module.nix:22-24`; `github:cameronraysmith/vanixiets@590f75195cc7acbb3926d39397bf860c2c6efc65:modules/clan/services/hermes-agent/flake-module.nix:141`; `github:cameronraysmith/vanixiets@590f75195cc7acbb3926d39397bf860c2c6efc65:modules/clan/services/hermes-agent/flake-module.nix:449`); upstream's own `omnigent host enable` writes only a per-user unit, so a system unit is vanixiets-authored (`github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:omnigent/host/service.py:42-68`), and the Home Manager alternative is Q1.
Set `HOME` from `config.users.users.${cfg.user}.home`; both runner modules consume the shared, reviewed runtime package set `flake.lib.omnigentRuntimePackages pkgs` from `modules/home/ai/omnigent/runtime-packages.nix` before appending `cfg.extraPackages`.
The common set retains repository `claude-code` and `atomic`, `llm-agents` `codex`, `pi`, and `omp`, plus `bun`, `nodejs_22`, bare `pkgs.python3`, `tmux`, `git`, and `uv`; S10 adds `pkgs.bash`, `pkgs.which`, `pkgs.direnv`, and `pkgs.nix` unconditionally.
Only Linux adds `bubblewrap`, through `lib.optionals pkgs.stdenv.hostPlatform.isLinux`; Darwin retains its `:/usr/bin:/bin:/usr/sbin:/sbin` suffix.
This named contract closes the repeated python3, omp, sh, which omission class without copying the project devshell's package list into either runner module.
curl and openssh remain reviewed exclusions, as do other audit omissions outside this bounded runtime set.
Home Manager installation alone does not populate a system service's PATH; `bunx`, `atomic`, and the native CLIs must be resolvable from the host's inherited PATH (`/Users/crs58/ghq/github.com/omnigent-ai/omnigent@ea89e38cb2488c003cec06ae123640be0c97eb5d:omnigent/host/connect.py:431-491`; `omnigent/inner/agent_env.py:36-108` at the same pin).

Harness-visible environment is declared once at the service boundary, in the unit or a shared `flake.lib.omnigentACP`-style value, never inside an individual agent's own settings file.
An agent applies settings-file environment late to its own process; peer processes cannot see that rewrite and may disagree about shared roots.
S5 corrects two runtime configuration defects under this rule, without changing upstream Omnigent.

The S5 diagnosis reported on 2026-09-08 found that Claude hooks validated a bridge root under `/tmp/claude`, while the runner had created the bridge under `/tmp`.
Both derive their trusted root through `tempfile.gettempdir()`, but `modules/home/ai/claude-code/default.nix` set `settings.env.TMPDIR = "/tmp/claude"` and `TMPPREFIX = "/tmp/claude/zsh"` after exec.
Validation therefore failed before `hooks.jsonl` and `state.json` were written, leaving the cursor at zero; the forwarder also gates `message_deltas.jsonl` consumption on a known `transcript_path`.
The local Omnigent pin `ea89e38cb2488c003cec06ae123640be0c97eb5d` shows the root derivation and rejection in `omnigent/claude_native_bridge.py:90-92,514-519`, and the transcript gate in `omnigent/claude_native_forwarder.py:958-976`.
Delete both base settings and let `modules/home/ai/claude-code/wrappers.nix:30-38` carry that deletion into GLM and Cerebras through its existing inheritance.
Do not replace them with a shared `TMPDIR`, a tmpfiles rule, a unit `Environment=TMPDIR`, or an agent-local replacement root or filter.
Deletion lets session peers inherit the same ambient temp root; preserve ownership checks, sandbox scratch handling, service isolation, and forwarding restrictions.

The overrides came from vanixiets commit `2e71149d3` on 2026-02-12, whose message claimed temp-pollution prevention and cited `anthropics/claude-code` issues #17989 and #22667.
The S5 investigation found that both reports concern sandbox defects, not temp pollution; the suggested workaround was `TMPPREFIX`, never an ambient `TMPDIR` override, and neither remedy came from a maintainer.
Claude Code's CHANGELOG records the cwd/sandbox regression fix in 2.1.45, associated with #21654 and underlying #22667, and the sandboxed zsh heredoc fix in 2.1.47, associated with #25990 and the same defect as #17989.
Both fixes predate deployed Claude Code 2.1.263, whose sandbox child-environment construction sets `TMPDIR`, `CLAUDE_CODE_TMPDIR`, and derived `TMPPREFIX` together.
Our `sandbox.enabled = false` leaves that path inactive; deletion does not alter the sandbox configuration.
The local reference `/Users/crs58/ghq/github.com/mirkolenz/infra` added the settings in `74202d94` on February 3 and removed them in `9288d6ce` on February 14, 2026, in `home/mlenz/common/programs/claude.nix`.
Deletion returns auxiliary audio clips, Chrome screenshots, and history prefetch to the ambient temp directory instead of concentrating them under `/tmp/claude`.
Core prompt and staging storage uses `CLAUDE_CODE_TMPDIR` or literal `/tmp` and was never governed by `TMPDIR`.
The controller records this deletion justification in the S5 commit message; the scoped writer does not mutate version control.

The second S5 diagnosis found that Files becomes empty after Resume because the runner PATH lacks `python3`.
The supplied reproduction exited 127 with zero stdout under the runner PATH, then exited 0 with 32 entries when bare Python was available.
The awake listing subprocess imports only standard-library `os` and `json`, then runs through `os_env.shell`; nonzero exit status becomes an error and raises before the JSON fallback.
This is a failed listing, not successful empty JSON; the asleep producer is a different host-tunnel `WorkspaceReader`.
At the same local Omnigent pin, see `omnigent/runner/environment_filesystem.py:560-592` and `omnigent/inner/os_env.py:1496-1501`.
Add bare `pkgs.python3` to the runner module's required runtime list, not a host-only `extraPackages` entry or a `withPackages` environment.
This corrects the missing executable in D7's 2026-09-07 PATH list and is separate from D2's Omnigent-containing interpreter for isolated hooks.

S10 enables the existing direnv mechanism under ACP, superseding S5's deferral of activation while accepting the unfiltered-export hazard.
The authoritative diagnosis is `/Users/crs58/.atomic/agent/sessions/--Users-crs58-projects-vanixiets--/subagent-artifacts/omnigent-direnv-acp-divergence.md:17-30,38-43,53-69`, recorded on 2026-09-09.
Its recommendation to require protected-output filtering first is superseded by the operator's explicit S10 risk acceptance, not by evidence that the hazard disappeared.

ACP inherits a shell-free enumerated PATH with no shell/profile loader; Atomic PATH-resolves `sh` and shells out to `which`.
NixOS has `/bin/sh`, but the unit PATH omits `/bin`, so Node's absolute-shell execution can work while Atomic's bare `sh` lookup fails.
Native tmux launches are not login shells: tmux runs the supplied command through `$SHELL -c`, and `/etc/zshenv` recovers profile PATH rather than a project devshell.
The observed terminal Atomic session already inherited the project devshell from its interactive parent, before its extension could load anything.
These are three distinct environment shapes, not evidence that all native sessions load the devshell (`omnigent-direnv-acp-divergence.md:21-26,59-67` at the artifact path above).

The pi-family direnv extension needs both direnv and nix on ACP's PATH to load the flake devshell (`modules/home/ai/agent-settings.nix:67-81`; `modules/home/terminal/direnv.nix:15-22`).
Supplying those executables alone leaves fresh worktrees blocked because `direnv allow` is path-specific local state.
Home Manager therefore renders `direnv/direnv.toml` with `[whitelist].prefix` exactly `[ "<selected-home>/projects" ]`, using `programs.direnv.config.whitelist.prefix` in the shared Omnigent HM module.
Apply it only when `osConfig.services.omnigent-host.enable` is true and its selected user equals `config.home.username`; derive the prefix from `config.home.homeDirectory`, which the runner gates require to match the configured OS home.
Do not define `home-manager.users.${cfg.user}` in the NixOS runner module: its default user enumerates that same attrset, and the 2026-09-09 evaluation recorded in the S10 contract failed with infinite recursion.
There are no per-worktree approval side effects and no `DIRENV_CONFIG` carrier; Omnigent's ACP filter drops `DIRENV_*` variables, while HOME selects the existing user configuration.
Bash and which remain unconditional for workspaces without .envrc, as well as blocked or cold-loading workspaces; Bash must provide both `bin/sh` and `bin/bash`.
The extension starts export asynchronously without a readiness barrier, and pi-acp does not display its failure status; evaluation cannot prove a first tool call gets a cold devshell (`omnigent-direnv-acp-divergence.md:38-43`).
OMP uses its own direnv tool preflight, not the pi-family extension; keeping its shell functional alone does not establish project-toolchain availability (`omnigent-direnv-acp-divergence.md:56-58`).

Accepted risk: every `.envrc` under whitelisted `~/projects` executes arbitrary code as the unsandboxed runner user, with that user's filesystem and credential access.
The extension applies arbitrary exported keys directly to `process.env` with no protected-variable filter, including PATH, TMPDIR and credential variables.
Exports may replace or delete those values after Omnigent's filtering, including mandatory PATH roots; S10 does not guarantee that S5's shared-temp-root fix survives project exports.
Hardening is a named follow-up after the mechanism is proven: review project trust and protected-variable ingestion, mandatory PATH retention, startup readiness and visible ACP failures.
No filter or extension change belongs to S10; the existing dedicated-user and sandbox hardening order remains separate.

Expose `services.omnigent-host.environment` as an `attrsOf str` option, default `{ }`, and merge it into `systemd.services.omnigent-host.environment` alongside HOME.
For magnetite, configure these three values, deriving the home-dependent path from the selected user's home rather than shell expansion:

```nix
environment = {
  PI_ACP_PI_COMMAND = "atomic";
  PI_CODING_AGENT_DIR = "/home/cameron/.atomic/agent";
  OMNIGENT_RUNNER_ENV_PASSTHROUGH = "PI_ACP_PI_COMMAND,PI_CODING_AGENT_DIR";
};
```

The third variable forwards the first two through the host-to-runner allowlist; the ACP stanza below forwards them through the subsequent ACP-child allowlist (`/Users/crs58/ghq/github.com/omnigent-ai/omnigent@f04b0354fb5344c1ea8b92795ceb6760a9ad7595:omnigent/host/connect.py:657,743-772`; `omnigent/onboarding/acp_auth.py:95-124,163-182` at the same release).
`PI_CODING_AGENT_DIR` deliberately roots the adapter's settings and session discovery in Atomic state, not Pi state; do not set a conflicting `ATOMIC_CODING_AGENT_DIR`.
The package sources are the repository's own `claude-code` package, whose Linux wrapper already adds `bubblewrap` and `socat` to `PATH` (`github:cameronraysmith/vanixiets@590f75195cc7acbb3926d39397bf860c2c6efc65:modules/home/ai/claude-code/default.nix:21-25`), and the `llm-agents` Codex and Pi packages the `ai` aggregate already uses (`github:cameronraysmith/vanixiets@590f75195cc7acbb3926d39397bf860c2c6efc65:modules/home/ai/codex/default.nix:31-34`; `github:numtide/llm-agents.nix@10e3dca999e12a0d07f1e9e470707f4386dc3178:packages/pi/hashes.json:2`); the pinned nixpkgs `pi-coding-agent` `0.83.0` is not used because Omnigent's floor is Pi `0.84.2`, while `llm-agents` ships `0.84.4` (`github:NixOS/nixpkgs@85f62611fa3f3eacbcfe3bc7a6d6518b443ca442:pkgs/by-name/pi/pi-coding-agent/package.nix:16`; `github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:omnigent/onboarding/harness_install.py:121-129`).
The initial harness catalogue contains Claude Code, Codex, native Pi (`pi`), Atomic over pi-acp (`acp:atomic`), and omp over its own-ACP entry (`acp:oh-my-pi`).
There is no built-in `atomic` harness; S6 authorizes a controlled generic-ACP trial for omp, not a claim of live turn success.
Native CLI discovery depends on PATH, while both ACP entries additionally require this exact shared list in `~/.omnigent/config.yaml` before a session can launch:

```yaml
acp:
  agents:
    - name: Atomic
      command: bunx pi-acp@0.0.33
      omnigent_mcp: false
      inject_system_prompt: false
      env_passthrough: [PI_ACP_PI_COMMAND, PI_CODING_AGENT_DIR]
    - name: Oh My Pi
      command: omp acp
      omnigent_mcp: false
      inject_system_prompt: false
      env_passthrough: []
```

`Atomic` slugifies to `atomic`, yielding catalogue identifier `acp:atomic`; `command` is split and executed directly, not interpreted by a shell, and `env_passthrough` lists names only.
`Oh My Pi` slugifies to `oh-my-pi`, yielding `acp:oh-my-pi`; `omp acp` invokes omp's own ACP server without pi-acp.
The required runner package is `inputs.llm-agents.packages.${system}.omp`, the same input used by `modules/home/ai/omp/default.nix:65-74`, even when `extraPackages = [ ]`.
No unit environment or `OMNIGENT_RUNNER_ENV_PASSTHROUGH` additions are needed; retain all Atomic values above.

`PI_CODING_AGENT_DIR` would send omp to Atomic state at `/home/cameron/.atomic/agent`, because omp v18.1.13 still honors that override (`/Users/crs58/ghq/github.com/can1357/oh-my-pi@a1b254047d12e143b7c6011536e918c6c35c5906:packages/utils/src/dirs.ts:438-473`).
Omnigent's ACP child environment is deny-by-default, so omp's `env_passthrough` must stay exactly empty to exclude the Atomic override; do not add a spec-level passthrough bypass (`/Users/crs58/ghq/github.com/omnigent-ai/omnigent@f04b0354fb5344c1ea8b92795ceb6760a9ad7595:omnigent/inner/acp_executor.py:610-631`).
omp then uses its default `~/.omp/agent` state, whose credentials and selected model must be usable before a trial.

Keep omp approvals on deliberately: omp ACP requests permission for bash, and this runner executes unsandboxed as `cameron` (`/Users/crs58/ghq/github.com/can1357/oh-my-pi@a1b254047d12e143b7c6011536e918c6c35c5906:packages/coding-agent/src/session/session-tools.ts:697-719`).
The two false integration flags do not disable ACP permission requests; add neither `--auto-approve` nor a permission-mode bypass (`/Users/crs58/ghq/github.com/omnigent-ai/omnigent@f04b0354fb5344c1ea8b92795ceb6760a9ad7595:omnigent/inner/acp_executor.py:970-1033`).

The native omp RPC harness is expected to supersede this generic ACP path, but [omnigent-ai/omnigent#6714](https://github.com/omnigent-ai/omnigent/issues/6714) and [#6695](https://github.com/omnigent-ai/omnigent/pull/6695) remain OPEN at 0.13.0 (checked 2026-09-09); our generic `acp:oh-my-pi` row stands.
[#4917](https://github.com/omnigent-ai/omnigent/issues/4917) is not a reason to wait: disabling MCP avoids its `session/new` stall, and [#5234](https://github.com/omnigent-ai/omnigent/pull/5234) merged `inject_system_prompt=false` before 0.12.0.
The fix commit `583b4f0e0275982df71f29d38417bdf1ecd49bbf` is an ancestor of v0.12.0, whose executor sends no MCP servers and skips injected instructions with both flags false (`omnigent/inner/acp_executor.py:697-710,725-739,1503-1512` at `f04b0354fb5344c1ea8b92795ceb6760a9ad7595`).
This shipped configuration contradicts an interpretation of #6714's retrospective comment that generic ACP must wait for RPC; it does not establish a completed turn with current credentials or approvals.

Express the ACP block once as `flake.lib.omnigentACP` and deliver it to both serving and runner processes.
The UI's `/v1/harnesses` catalogue reads `acp_agents()` in the server process, so configuring only cameron's home leaves Atomic absent from the UI (`/Users/crs58/ghq/github.com/omnigent-ai/omnigent@ea89e38cb2488c003cec06ae123640be0c97eb5d:omnigent/harness_plugins.py:1165,1196-1209`).
Set the server unit's `OMNIGENT_CONFIG_HOME` to a store directory containing `config.yaml`, without writing into `/var/lib/omnigent`; configuration resolution uses that variable before `$HOME/.omnigent/config.yaml` (`omnigent/config.py:13-22` at the same pin).
For the runner, Home Manager's `managedConfigs` renders `programs.omnigent.settings` into a writable `~/.omnigent/config.yaml` after `writeBoundary`, carrying the shared ACP block and `host.name` from `osConfig.networking.hostName` when known.
Each activation rewrites the file from the declaration, keeping only `host.host_id`, `server`, and (when not declared) `host.name` from the existing file; every other runtime key is dropped and reported by name.
Do not symlink the runner file to the store: `load_or_create_host_identity` persists missing identity fields with `yaml.safe_dump` (`omnigent/host/identity.py:170-185` at the same pin).
The pinned adapter launches the selected `atomic` child with `--mode rpc --no-themes`; the supplied ACP research records adapter revision `d1cffc047ab37a096ee70ca39cfc1de463db8d12`, package version `0.0.33` (`69c674ea_codebase-analyzer_1_output.md:30-84`, supplied session artifact).
Vendor login remains manual and per runner: run `claude auth login` and `codex login` as `cameron`, configure Pi under `~/.pi/agent`, and provision authenticated Atomic state under `~/.atomic/agent` before non-interactive ACP use.
Credentials stay in that user's home and are not copied into clan vars; do not overwrite existing Atomic credentials without operator confirmation.
A provider entry for an API-key fallback may exist in `~/.omnigent/config.yaml` only as a documented keyless stub: the key value is absent, the stub is not used until OAuth login for each harness has been verified in a session, and the exact representation is Q5.
Native Claude Code, Codex, and Pi sessions run with `os_env.type: caller_process` and `sandbox.type: none`, which is what upstream's materialised specs declare and what the server's built-in `<harness>-ui` picker agents inherit (`github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:omnigent/claude_native.py:3189-3193`; `github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:omnigent/codex_native.py:610-614`; `github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:omnigent/pi_native.py:260-264`; `github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:omnigent/native_coding_agents.py:108-121`; `github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:omnigent/server/app.py:751-786`), and this is accepted for the first deployment because it matches the operator's current local experience with the same tools under the same user; `enforce_sandbox` is a server-side policy that forces `sandbox_type`, paths, and `env_passthrough` on agent start and can be turned on later without changing the runner unit (`github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:omnigent/policies/builtins/safety.py:519-538`).
Flag: upstream's README states that the native terminal wrappers and the `pi` harness wrap each agent terminal in `bwrap` and that on Linux that isolation is mandatory (`github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:README.md:140-145`), which contradicts the materialised native specs cited above; this plan treats the code as authoritative, records the contradiction here as required by decision B5 and by `research/omnigent-runner-topology.md` flags R1 and R2, and does not report it upstream now.
The same flag applies to charter W4 and to the charter's rejection of a KVM runner host, both of which rest on the README sentence that bubblewrap is mandatory on Linux; the isolation the first deployment actually relies on for native sessions is the `cameron` OS user, and the bubblewrap default holds only for `sys_os_*` tools and for agents whose YAML omits `sandbox.type` (`github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:omnigent/inner/sandbox.py:1170-1220`).
R9 remains an explicit caveat for sandboxed sessions: `read_paths` includes `/nix/store` so Nix executables can reach dependency store paths beyond the interpreter and target paths that bubblewrap auto-binds (`research/omnigent-runner-topology.md:127-130,303-304`).
Making the whole store readable weakens isolation by exposing unrelated store contents; it is not a narrow dependency-closure sandbox.
This is the expected NixOS compatibility setting, not a verified runtime result: a first sandboxed-session test remains necessary, and a successful unsandboxed native or ACP session does not discharge R9.
The hardening order is fixed: first migrate the runner to a dedicated `omnigent-host` user once Home Manager aspect PRs #2957, #2980, and #2982, all three open on 2026-09-06 (`https://github.com/cameronraysmith/vanixiets/pull/2957`, `https://github.com/cameronraysmith/vanixiets/pull/2980`, `https://github.com/cameronraysmith/vanixiets/pull/2982` fetched 2026-09-06), merge, so the runner's Home Manager environment can be expressed in that architecture instead of duplicating the `ai` aggregate by hand, and only then enable `enforce_sandbox`, because sandbox enforcement under a shared interactive user would constrain the operator's own sessions.
Bubblewrap stays on the runner's `PATH` from the start because the `claude-code` Linux wrapper and the `sys_os_*` agents use it, and the kernel prerequisites are already met: `security.allowUserNamespaces` defaults to `true` and is unset in `modules/`, the pinned bubblewrap is `0.11.2`, built by an ordinary `stdenv.mkDerivation` that installs no setuid wrapper and describes itself as an unprivileged sandboxing tool (`github:NixOS/nixpkgs@85f62611fa3f3eacbcfe3bc7a6d6518b443ca442:nixos/modules/security/misc.nix:15-32`; `github:NixOS/nixpkgs@85f62611fa3f3eacbcfe3bc7a6d6518b443ca442:pkgs/by-name/bu/bubblewrap/package.nix:15-23`; `github:NixOS/nixpkgs@85f62611fa3f3eacbcfe3bc7a6d6518b443ca442:pkgs/by-name/bu/bubblewrap/package.nix:50-60`), and Omnigent's sandbox code states that non-setuid bwrap installs run unprivileged user namespaces under `PR_SET_NO_NEW_PRIVS` (`github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:omnigent/inner/bwrap_sandbox.py:641-650`; `github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:omnigent/inner/bwrap_sandbox.py:248-261`).
The runner unit therefore carries no hardening directive that bubblewrap would later need removed: no `RestrictNamespaces`, no `SystemCallFilter` excluding `@mount`, no `ProtectKernelTunables`, `ProtectKernelLogs`, `ProtectHostname`, or `ProcSubset = "pid"`, following the pinned ESPHome module's comments on the same conflict (`github:NixOS/nixpkgs@85f62611fa3f3eacbcfe3bc7a6d6518b443ca442:nixos/modules/services/home-automation/esphome.nix:153-184`); `NoNewPrivileges = true` is compatible with setuid-free bubblewrap and is set, and `MemoryHigh` and `MemoryMax` bound the sessions (D1).
The server unit is separate and hardened normally as the static `omnigent` user with `StateDirectory = "omnigent"` (`https://www.freedesktop.org/software/systemd/man/261/systemd.exec.html` fetched 2026-09-06), since it runs no agent code.
The server's session TTL stays at the eight-hour default (D4).

#### Remote runners

Every runner, including the co-located one, is an outbound WebSocket client of `wss://omni.scientistexperience.net/v1/hosts/{host_id}/tunnel`; there is no SSH transport and no inbound port on any runner, and the server authenticates the handshake before accepting the upgrade (`github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:omnigent/host/connect.py:1329-1338`; `github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:omnigent/server/routes/host_tunnel.py:173-208`).
A runner authenticates with a token obtained by `omnigent login` against the server, which prints a browser URL that can be opened from any browser within 300 seconds and stores the grant in `~/.omnigent/auth_tokens.json` (`github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:omnigent/cli_auth.py:1-15`; `github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:omnigent/server/routes/auth.py:425-446`), so one Kanidm-backed Omnigent identity owns the `magnetite` runner initially and the `pyrite` and `stibnite` runners when they are added; hosts and sessions are owner-scoped, `GET /v1/hosts` lists only the caller's hosts, and a tunnel claiming a `host_id` owned by someone else is rejected (`github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:omnigent/server/routes/hosts.py:566-622`; `github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:omnigent/server/routes/host_tunnel.py:216-249`).
Host identity is `host_id` and `name` in `~/.omnigent/config.yaml`; when absent the runner generates an id from a UUID and the hostname (`github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:omnigent/host/identity.py:91-105`), and the plan pre-seeds `name` as `magnetite`, `pyrite`, and `stibnite` so the UI shows fleet names rather than generated ones.
Liveness is `HOST_LIVENESS_TTL_S = 90` seconds from the last update (`github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:omnigent/stores/host_store.py:49`; `github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:omnigent/stores/host_store.py:99-118`), so `pyrite` becomes offline during suspend or hibernation and returns when the tunnel reconnects.
The web UI remembers the last host only while it is online and otherwise falls back to the first online host unless an explicit host is chosen (`github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:web/src/shell/NewChatDialog.tsx:2855-2903`); with `magnetite` always on, a session started while the laptop is asleep lands on `magnetite`, which is the intended fallback (Q7).
Refresh grants have a 30-day absolute lifetime by default (`github:omnigent-ai/omnigent@381bf638fb31e6a51990d9dab54ea9ef4b933711:omnigent/server/routes/device_auth.py:114-128`), so each unattended runner needs a browser login refresh at least every 30 days; `OMNIGENT_GRANT_MAX_LIFETIME_DAYS` stays at its default (Q8).
`pyrite` is reached through the same `host` role, since it is an `x86_64-linux` NixOS machine already in the inventory (`github:cameronraysmith/vanixiets@590f75195cc7acbb3926d39397bf860c2c6efc65:modules/clan/inventory/machines.nix:77-86`); its ZeroTier-only reachability is irrelevant because the tunnel is outbound to the public server.
S8 attaches pyrite through the existing NixOS runner module, without machine-file changes, a new server, package changes or new credentials.
The clan host interface accepts `roles.host.machines.<machine>.settings.user`, a JSON-serializable string or `null`; null uses the platform default, and a non-null value is forwarded on either platform.
NixOS derives its default from the unique normal `wheel` user with a Home Manager configuration; zero or multiple candidates require an explicit user.
This selects `cameron` on magnetite and pyrite today; stibnite retains `crs58` through Darwin's primary-user default.
The aliases map reuses HM content under another username rather than renaming a Unix account (`modules/home/users/aliases.nix:7-21`).
The unit's `User`, HOME, working directory and shared inventory's `PI_CODING_AGENT_DIR` all follow the selected account; the shared required NixOS PATH packages remain unconditional even with empty extras.

Pyrite's surviving foreground host handles outbound tunnel reconnection itself; `network-online.target` only orders initial startup, and systemd retries nonzero exits rather than watching resume events.
The S8 research records the remote reconnect loop and suspend watcher at `/Users/crs58/ghq/github.com/omnigent-ai/omnigent@ea89e38cb2488c003cec06ae123640be0c97eb5d:omnigent/host/connect.py:3280-3461,3511-3527`.
Its systemd reference at `/Users/crs58/ghq/github.com/systemd/systemd@843bba839a751a6caa37e545301986ca522f266b:src/core/system.conf.in:56-57` gives the default ten-second start-limit interval and burst five, which five-second restarts do not exhaust.
These source observations and unit evaluations do not prove recovery on pyrite hardware; expired authentication remains a separate human login-renewal requirement.
Do not add sleep hooks, inhibit suspend, bind the unit to network availability, or change machine sleep policy.

S7 is the implemented Darwin extension: `modules/darwin/omnigent-host.nix` exports the typed bridge, and the clan host role imports it to emit a Home Manager-owned `launchd.agents.omnigent-host` for stibnite.
Implementation does not mean activation or runtime acceptance; the controller build gates and human checklist below remain required.
The Darwin selected user defaults to `config.system.primaryUser`; all home-dependent paths follow `config.users.users.${cfg.user}.home`, leaving the existing account alias split at the machine boundary.
The shared role `extraModules` entry applies to Darwin as well as NixOS, contrary to the earlier clan README's NixOS-only wording from `73ee828b5` on 2026-09-07.
Pinned Clan `1c21a2388ffbf9a957a60f58d18757420666cc43` imports both `darwinModule` and role `extraModules` at `lib/inventory/distributed-service/service-module.nix:967-977`; this corrects the wording without changing the design's HM ownership decision.
No magnetite server-side or package change is needed: registration accepts another authenticated host, and the existing Darwin package evaluates without Linux derivations, as recorded in `omnigent-darwin-host-research.md` sections 1 and 4.
The agent uses the configured package's foreground `host --server` argv in the user domain, waits for `/nix/store`, and keeps the same package in `programs.omnigent`.
It has `RunAtLoad=true`, `KeepAlive.SuccessfulExit=false`, `ThrottleInterval=5`, and `ProcessType=Standard`; it never invokes `host enable`, `--background` or `service_entry`, and no second plist owns the process.
Its environment is `cfg.environment // { HOME = userHome; PATH = explicitPath; }`.
The required store PATH comes from the same `flake.lib.omnigentRuntimePackages pkgs` as NixOS, including the S10 Bash/which/direnv/nix floor, unconditionally before extras and `/usr/bin:/bin:/usr/sbin:/sbin`.
It includes no bubblewrap and relies on no profile, login shell or `launchctl setenv`.
Both log streams use `<selected-home>/.omnigent/logs/host/service.log`; HM creates the private directory with mode `0700` after `writeBoundary` and `managedConfigs`, before `setupLaunchAgents`.
The same two shared ACP rows remain unchanged, with omp's `env_passthrough` exactly empty to exclude Atomic state.

`NoNewPrivileges` has no launchd analogue.
`MemoryHigh` and `MemoryMax` have no aggregate process-tree equivalent on launchd; per-process RSS is not a cgroup limit.
Do not substitute `ResidentSetSize` or a different plist owner and claim Linux-equivalent hardening.
A sleeping laptop becomes offline and reconnects automatically on wake or network return; offline is expected, not a fault.
No network-state load restriction, fatal offline condition or disabled restart is introduced.
An expired login after the roughly 30-day refresh grant can cause throttled foreground restart loops; inspect the declared log and run `omnigent login https://omni.scientistexperience.net` again as the selected user.
This differs from upstream `service_entry`'s permanent-failure exit mapping; the foreground retry policy remains deliberate.

On stibnite, the human procedure is ordered:

1. Inspect and deliberately retire any competing `ai.omnigent.host` agent or manual host lifecycle without overwriting state.
2. As the selected local user, run `omnigent login https://omni.scientistexperience.net` with the same Omnigent identity that owns magnetite.
3. Preserve and verify vendor credentials, Pi's `~/.pi/agent`, Atomic's `~/.atomic/agent` and omp's `~/.omp/agent`; approve any credential replacement explicitly.
4. Only after controller gates and independent review, activate the pinned stibnite configuration through the existing workstation process.
   This workflow's deploy phase still targets magnetite, not stibnite.
5. Inspect `launchctl print user/$(id -u)/org.nix-community.home.omnigent-host`, its argv/environment, the declared log, and the writable config without publishing tokens.
   Verify name `stibnite`, a distinct persistent `host_id`, and both hosts in the authenticated UI; never copy magnetite state.
6. Explicitly select stibnite and test native Claude/Codex/Pi and ACP Atomic/omp turns, Files after Resume, approvals, independent state roots, sleep/network recovery and logout/reboot recovery.
   Record success, failure or not-tested per item as human attestation, including user-domain/Keychain and Background Items behavior; Nix evaluation cannot establish these outcomes.
All runner credentials, vendor and Omnigent alike, remain per-runner local state under the runner user's home.

On pyrite, before later activation, the human first retires competing manual, user-unit or background host lifecycles without overwriting local state.
As the selected user, preserve and verify Omnigent login under the same identity as magnetite and local vendor, Pi, Atomic and omp credentials; renew login locally if needed and never copy another host's state.
After controller gates and independent review, activate through a separate human-controlled pinned `clan machines update pyrite`, using its existing `deploy.targetHost = "root@pyrite.vanixiets.internal"`.
Inspect `systemctl status omnigent-host`, `journalctl -u omnigent-host` and the writable config without publishing tokens; verify `host.name = "pyrite"` and a distinct persistent runtime-minted `host_id`.
Record three live outcomes separately as passed, failed or not tested: pyrite appears online in the UI host list, an explicitly selected pyrite session completes a turn, and pyrite returns online automatically after suspend/resume without manual restart.
Also test ordinary network loss and return; keep authentication expiry distinct from offline recovery.
Neither writer implementation nor controller builds attest these outcomes, and this workflow never activates either laptop.

Reversing evidence: a runner tunnel that cannot stay connected through nginx for a working day, an `enforce_sandbox` requirement that arrives before the dedicated-user migration, a Home Manager user service that proves necessary for vendor CLIs to find their state, or an upstream change that moves harness credentials out of the user's home.

### D8 Buzz relationship

Omnigent and Buzz coexist: Omnigent is deployed as a server-hosted harness orchestrator, Buzz remains the local ACP client driving `omp` and Atomic, and `fosskar/buzz-flake` informs only the module shape of this plan.

The buzz-flake repository demonstrates a plain NixOS module paired with a thin clan service whose client role derives the server URL from `roles.server.machines` and asserts exactly one server (`github:fosskar/buzz-flake@6811fbd9bce5a4ec4889d2e6eb48fa75d1a7f4c7:flake.nix:57-64`; `github:fosskar/buzz-flake@6811fbd9bce5a4ec4889d2e6eb48fa75d1a7f4c7:modules/buzz-clan.nix:154-172`; `github:fosskar/buzz-flake@6811fbd9bce5a4ec4889d2e6eb48fa75d1a7f4c7:modules/buzz-clan.nix:264-299`), and that shape is what D5 and the change list adopt.
There is no two-role precedent in this repository: `openclaw` and `hermes-agent` each define only `roles.default` (`modules/clan/services/openclaw/flake-module.nix:12`; `modules/clan/services/hermes-agent/flake-module.nix:15`).
Reuse their directory and manifest layout, not a nonexistent server/host-role implementation; the two-role composition comes from the pinned external buzz-flake reference and must pass the clan evaluation gates.
Buzz-flake is not an Omnigent deployment source, is not added as a flake input, and no Buzz server, relay, Redis, S3, or adapter scope is part of this plan.
The existing Buzz self-hosting note is unchanged by this plan (`github:cameronraysmith/vanixiets@590f75195cc7acbb3926d39397bf860c2c6efc65:docs/notes/development/buzz/self-hosting.md:1-7`).

Reversing evidence: a decision to route Buzz sessions through the Omnigent server, which would make Buzz a client of this deployment rather than a coexisting tool.

## Rejected alternatives

- D1 Laptop-only runners with no runner on `magnetite`: `pyrite` suspends and hibernates and `stibnite` is a Darwin controller, so no session could run while both are asleep (`github:cameronraysmith/vanixiets@590f75195cc7acbb3926d39397bf860c2c6efc65:modules/machines/nixos/pyrite/default.nix:218-224`).
- D1 A dedicated KVM or microvm sandbox host: the inventory holds only `magnetite`, `pyrite`, and `stibnite` (`github:cameronraysmith/vanixiets@590f75195cc7acbb3926d39397bf860c2c6efc65:modules/clan/inventory/machines.nix:65-75,77-86,99-108`); deferred.
- D1 A full backup system, monitoring, or observability as preconditions: deferred by decision; D3's single pre-deploy dump is mandatory pending the separate clan-native backup change.
- D2 Building from the historical `main` snapshot `0.13.0.dev0`: use the released `v0.13.0` wheels rather than an unreleased development snapshot.
- D2 The upstream Docker image under `virtualisation.oci-containers`: it bundles its own PostgreSQL client and Python and would bypass the shared instance, peer authentication, and clan vars.
- D2 A two-letter shard path `pkgs/by-name/om/omnigent/`: the vanixiets tree is flat (`github:cameronraysmith/vanixiets@590f75195cc7acbb3926d39397bf860c2c6efc65:modules/nixpkgs/per-system.nix:51-52`).
- D3 SQLite in `StateDirectory`: upstream documents it as the zero-config fallback and the shared PostgreSQL instance already exists on the host.
- D3 TCP with `scram-sha-256`: peer authentication over the socket needs no password and matches synapse and Gitea.
- D3 `DynamicUser` for the server: peer authentication needs a stable Unix user name equal to the role name.
- D3 Ordering on `postgresql.service` alone: the ensured database is created by `postgresql-setup.service`, which `postgresql.target` requires (`github:NixOS/nixpkgs@85f62611fa3f3eacbcfe3bc7a6d6518b443ca442:nixos/modules/services/databases/postgresql.nix:744-752`).
- D4 Reusing `matrix_users` as the scope-map group: it would couple Omnigent admission to Matrix membership.
- D4 Setting `OMNIGENT_OIDC_SKIP_EMAIL_VERIFICATION`: Kanidm emits `email_verified: true` whenever it emits `email`, so the waiver would only remove a check that passes.
- D4 A public client without a secret: Omnigent expects a confidential client and Kanidm's module forbids `basicSecretFile` only on public clients.
- D4 `claimMaps` or a `groups` scope for authorization: Omnigent reads no such claim on the generic OIDC path.
- D4 Reusing the `sso-gateway` oauth2-proxy in front of Omnigent: Omnigent has its own OIDC client and session cookie; a second layer would double the login.
- D5 sops-nix entries for the OIDC and cookie secrets: vanixiets uses clan vars generators for service secrets, and the synapse client is the precedent.
- D5 Storing harness or runner credentials as clan vars: vendor logins are per user and per machine and are refreshed interactively.
- D6 Caddy on `magnetite`: the host's web services use nginx (charter W5).
- D6 A proxied Cloudflare record: it would interpose on the WebSocket tunnel and on ACME HTTP-01.
- D6 Raising module-level `proxyTimeout`: it would change every vhost on `magnetite`.
- D6 Relying on `X-Accel-Buffering: no` alone: nginx honours it at runtime, but the NixOS module neither configures nor guarantees it (Q2).
- D7 A dedicated `omnigent-host` user for the first deployment: it would receive no Home Manager `ai` aggregate, would need a separate set of vendor logins, and is better done after PRs #2957, #2980, and #2982 land.
- D7 Upstream's `omnigent host enable` user unit and `--background`: both bypass the required foreground lifecycle, and their daemon environment filtering loses the Atomic forwarding values.
- D7 `DynamicUser` for the runner: vendor CLIs store credentials under a persistent home.
- D7 Enforcing the bubblewrap sandbox for native sessions now: native specs default to `sandbox.type: none`, and enforcement under the shared interactive user would constrain the operator's own sessions.
- D7 SSH-based runners: Omnigent's runner transport is an outbound WebSocket and has no SSH mode.
- D7 Harnesses beyond Claude Code, Codex, Pi, Atomic through `acp:atomic`, and omp through `acp:oh-my-pi`; the native omp RPC replacement remains deferred.
- Module shape O1, plain modules only: the server URL would be duplicated by hand on every runner machine and there would be no place for a Darwin runner role.
- Module shape O2, clan service only: option declarations inside `perInstance` collide when a machine holds both roles, and the plain modules keep every machine's configuration inspectable at `nixosConfigurations.<machine>.config.services.omnigent`.
- D8 Judging Buzz's relay, Redis, or S3 semantics, reporting Buzz defects, or correcting the Buzz self-hosting note: outside this plan's scope by decision.

## vanixiets change list

Files to add or modify, without implementation commands.

- Add `pkgs/by-name/omnigent/package.nix`: `buildPythonPackage` from the `v0.13.0` wheel with `python3Packages.psycopg` and `pythonRelaxDeps`, then expose the two commands using the interpreter of a Python environment containing that library and its dependencies (D2); retain `flake.packages.<system>.omnigent` and `checks.<system>.package-omnigent`.
- Add `modules/nixos/omnigent.nix` as `flake.modules.nixos.omnigent`: options `services.omnigent.enable`, `package` (`mkPackageOption`), `domain`, `port`, `environmentFiles`, `cookieSecretGenerator` (default `omnigent-cookie-secret`), and `oidc.{issuer,clientId,allowedDomains}` with allowed domains unset by default; effects are the static account, additive PostgreSQL database/ownership declarations, a single-worker server unit ordered after and requiring `postgresql.target`, `StateDirectory = "omnigent"`, secret environment files, the D4 admin roster and `OMNIGENT_ADMIN_LIST_PATH`, memory limits, the named cookie generator, and the D6 nginx vhost.
- Add `modules/home/ai/omnigent/{acp.nix,default.nix,merge-config.sh}` for the shared ACP value, `programs.omnigent` options, package installation, and writable runner configuration merge; the server module consumes the same value through its store-backed `OMNIGENT_CONFIG_HOME` (D7).
- Add `modules/home/ai/omnigent/runtime-packages.nix` for `flake.lib.omnigentRuntimePackages pkgs`, consumed by both runner modules; add the selected-runner-only direnv whitelist to the shared HM `default.nix` (S10, D7).
- Add `modules/nixos/omnigent-host.nix` as `flake.modules.nixos.omnigent-host`: options `services.omnigent-host.enable`, `package`, `serverUrl`, `user`, `hostName`, `extraPackages`, and `environment` (`attrsOf str`, default `{ }`); emit the D7 foreground unit, `User = cfg.user`, HOME derived from that user, required PATH including Atomic, Bun, and bare `pkgs.python3` before `cfg.extraPackages`, merged environment, `NoNewPrivileges = true`, and memory limits without namespace-restricting hardening.
- Modify `modules/home/ai/claude-code/default.nix` by deleting `settings.env.TMPDIR` and `TMPPREFIX`; GLM and Cerebras inherit the deletion through the unchanged wrapper settings merge (D7).
- Add `modules/clan/services/omnigent/flake-module.nix` and its `README.md`, following only the existing services' directory and manifest layout: `_class = "clan.service"`, `manifest.name = "omnigent"`, server interface `domain`/`port`, host interface `user`/`extraPackages`/`environment`; `perMachine.nixosModule` imports both plain modules once, and the server role enables its module and sets `cookieSecretGenerator = "omnigent-cookie-secret-${instanceName}"`.
  The host role asserts `lib.length (lib.attrNames roles.server.machines) == 1` with exact message `Omnigent requires exactly one server`, derives `serverUrl` from that server's `settings.domain`, enables its module with `hostName = machine.name`, and forwards host environment settings and a non-null selected user.
  S8 replaces the NixOS account literal with the unique normal wheel user having HM, requiring an explicit user if selection is ambiguous.
  S7 implements the Darwin role using `flake.modules.darwin.omnigent-host`, retaining its primary-user default and resolving dotted extra-package names against Darwin `pkgs`.
- Add `modules/darwin/omnigent-host.nix` with the same typed enable/package/serverUrl/user/hostName/extraPackages/environment options, selected-account/HM/primary-user assertions, and the D7 HM-owned foreground lifecycle, environment and ordered private logs.
- Add `modules/clan/inventory/services/omnigent.nix`: declare `clan.inventory.instances.omnigent` with `module = { name = "omnigent"; input = "self"; }`, `roles.server.machines.magnetite.settings.domain = "omni.scientistexperience.net"`, and magnetite, pyrite and stibnite host settings carrying the same home-independent D7 environment pair.
  Retain the shared `extraModules` derivation of `PI_CODING_AGENT_DIR` from the selected user's home.
  The inventory is already split into per-service files; the previously named `modules/clan/inventory/services.nix` does not exist.
- Modify `modules/nixos/kanidm.nix`: add group `omnigent_users` under `provision.groups`, add `provision.systems.oauth2.omnigent` with `displayName`, `originUrl = "https://omni.scientistexperience.net/auth/callback"`, `originLanding = "https://omni.scientistexperience.net"`, `preferShortUsername = true`, `scopeMaps.omnigent_users = [ "openid" "profile" "email" ]`, and `basicSecretFile`, and add the `kanidm-oauth2-omnigent` generator with files `secret` (owner `kanidm`) and `env` (owner `omnigent`) and `restartUnits = [ "kanidm.service" "omnigent.service" ]` (D4, D5).
- Modify `modules/terranix/cloudflare.nix`: add the unproxied CNAME `omni` pointing at `magnetite.scientistexperience.net` (D6).
- Modify `modules/machines/nixos/magnetite/default.nix` only if the clan instance does not already import the plain modules through `perMachine`; otherwise no change (the file's existing import list is at `github:cameronraysmith/vanixiets@590f75195cc7acbb3926d39397bf860c2c6efc65:modules/machines/nixos/magnetite/default.nix:39-57`).
- No new flake input is added; buzz-flake is a reference only (D8), and Codex and Pi come from the existing `inputs.llm-agents`.
- No sops entry is added; the two clan vars generators are the only new secrets (D5).
- Runner-side operator steps, not executed by the scoped implementation writer: grant existing `cameron` membership in `omnigent_users`, verify primary mail, log in to Omnigent as `cameron`, complete vendor logins, and prepare Atomic credentials.
  Home Manager activation declares `host.name = "magnetite"` and merges the D7 ACP stanza while preserving runtime configuration.
  The identity runbook at `packages/docs/src/content/docs/development/operations/identity/kanidm.md` covers workstation `clan vars get`, accepted `yopass.se` reset-link delivery, the existing-person grant, and the scope-mapped `/ui/apps` tile whose target is `originLanding`.
- After controller review and explicit operator confirmation, generate only `kanidm-oauth2-omnigent` and `omnigent-cookie-secret-omnigent` with separate `clan vars generate magnetite --generator <name>` commands.
  The controller owns these effects and routes only those generators' resulting `vars/per-machine/magnetite/` paths into the delivery change, as recorded in OpenSpec task 5.1.
  Do not use bare `clan vars generate magnetite` for this deployment: it would run unrelated pending generators as well.

## Local verification plan

Use the Nix ladder: evaluate affected attributes first, build the changed package or check only after evaluation passes, and leave remote package and final machine-closure builds to controller-owned gate nodes.
Scoped writers perform no remote operations or machine-closure builds; `just check-fast` is not the local gate because it includes unrelated machines and packages.
For S0, the scoped writer runs `openspec validate deploy-omnigent-magnetite`, the literal local text gates in `slice-0.json`, and targeted offline Nix evaluation.
The controller runs the unchanged full gate list, including the remote Linear readback through `.atomic/workflows/omnigent/linear-readback.py`; that API call is outside the writer's no-remote boundary.
The literal S0 readback command currently exits 1 before any API call: `slice-0.json:133-138` supplies no repository argument, while `.atomic/workflows/omnigent/linear-readback.py:64` requires `sys.argv[1]`.
This is a controller-owned gate-interface blocker, not a reason to waive readback or claim the existing CAM-57 binding freshly verified.
Successful OpenSpec validation checks delta structure, not missing planning artifacts or live deployment.
The `.#` examples below name attributes for local exploration; the current S1–S3 contracts instead use the controller-resolved `__OMNIGENT_SOURCE__` input and remain the authoritative gate commands.

- Package: first evaluate `.#packages.x86_64-linux.omnigent.version`, then have the controller build the package and inspect the built CLI's `--help` for `server` and `host`.
- Clan module registration: `nix eval .#clan.modules --apply builtins.attrNames` lists `omnigent`.
- Inventory roles after S8: `nix eval .#clan.inventory.instances.omnigent.roles.server.machines --apply builtins.attrNames` prints `[ "magnetite" ]`, and `nix eval .#clan.inventory.instances.omnigent.roles.host.machines --apply builtins.attrNames` prints `[ "magnetite" "pyrite" "stibnite" ]`.
- Server module: `nix eval .#nixosConfigurations.magnetite.config.services.omnigent.enable` is `true`, `.domain` is `omni.scientistexperience.net`, and `.cookieSecretGenerator` is `omnigent-cookie-secret-omnigent`.
- Runner module: `nix eval .#nixosConfigurations.magnetite.config.services.omnigent-host.enable` is `true`, `.serverUrl` is `https://omni.scientistexperience.net`, and `.user` is `cameron`.
- Exactly-one-server assertion: the contract's negative fixture adding a second server fails with exact message `Omnigent requires exactly one server`.
- PostgreSQL: `nix eval .#nixosConfigurations.magnetite.config.services.postgresql.ensureDatabases` contains `omnigent` beside `matrix-synapse` and `buildbot`, `.services.postgresql.package.version` starts with `16.`, and `.systemd.services.omnigent.after` contains `postgresql.target`.
- nginx: `nix eval .#nixosConfigurations.magnetite.config.services.nginx.virtualHosts."omni.scientistexperience.net".locations."/".proxyWebsockets` is `true`, and the rendered `extraConfig` contains `proxy_read_timeout 1d;`, `proxy_send_timeout 1d;`, and `proxy_buffering off;`.
- Kanidm: `nix eval .#nixosConfigurations.magnetite.config.services.kanidm.provision.systems.oauth2.omnigent.scopeMaps` is `{ omnigent_users = [ "openid" "profile" "email" ]; }`, and `.provision.groups` contains `omnigent_users`.
- Admission and worker count: evaluate the server command/environment and roster source, confirming one worker, absent `OMNIGENT_OIDC_ALLOWED_DOMAINS`, and sole admin `cameron.ray.smith@gmail.com`.
- Generators: `nix eval .#nixosConfigurations.magnetite.config.clan.core.vars.generators --apply builtins.attrNames` contains `kanidm-oauth2-omnigent` and `omnigent-cookie-secret-omnigent`.
- Runner hardening: `nix eval .#nixosConfigurations.magnetite.config.systemd.services.omnigent-host.serviceConfig` shows `User = "cameron"`, `NoNewPrivileges = true`, and no `RestrictNamespaces`, `SystemCallFilter`, `ProtectKernelTunables`, `ProtectKernelLogs`, `ProtectHostname`, or `ProcSubset` key.
- Runner environment: evaluate `.systemd.services.omnigent-host.environment` and `.serviceConfig.ExecStart` against all three D7 values and the foreground `--server` command, with neither `--background` nor `host enable`.
- S5 runtime configuration: for both `crs58@aarch64-darwin` and magnetite's `cameron`, evaluate the base Claude settings attrset and check rendered GLM and Cerebras JSON for absent `TMPDIR`, `TMPPREFIX`, and `/tmp/claude` text.
  The base `settings.json` is written by `home.activation.managedConfigs` (entry `managedConfigs.claude-code-settings`), whose generated store file pure evaluation cannot realize; verify the deployed base file separately through the deploy-phase `probe-claude-hook-env`.
  Evaluate the runner with `extraPackages = [ ]` and prove that its required PATH still contains bare `pkgs.python3`, before appending `cfg.extraPackages`.
  The controller owns the literal `slice-5.json` gates, including rendered-wrapper builds and the single remote machine build; source inspection or focused module evaluation does not replace composed Home Manager, rendered-file, or deployment verification.
- ACP configuration: compare both the server's `OMNIGENT_CONFIG_HOME/config.yaml` and the runner's merged YAML with the exact D7 list of Atomic and Oh My Pi; verify the merge preserves a seeded `host.host_id`.
  Evaluate with `extraPackages = [ ]` to prove omp remains on the required runner PATH, and resolve the pinned Kanidm image to a nonempty SVG.
  The controller owns the S6 remote magnetite closure build and executable-omp check; independent gate nodes perform the carrier and merge checks.
  The UI dropdown, a completed `acp:oh-my-pi` turn, and Kanidm icon appearance require separate human attestations, not inference from evaluation or build gates.
- S7 Darwin acceptance: stibnite is the second host, magnetite remains the only server, and both shared ACP rows match magnetite exactly with no Atomic state passed to omp.
  The typed selected-user bridge, user-domain foreground lifecycle, ordered private logs and unconditional required PATH must pass the exact evaluations below, including changed-home and empty-extra-packages fixtures.
  Preserve the unchanged magnetite runner/user/environment/PATH, single-worker server and exactly-one-server negative regression gates.
  The controller builds `checks.aarch64-darwin.package-omnigent` and then `checks.aarch64-darwin.darwin-stibnite` locally; the writer performs no closure build or activation.
  The D7 launchd security/memory gaps, expected offline recovery and expired-login remedy are acceptance constraints, not claims of Linux-equivalent isolation or observed runtime success.
- Host roster: magnetite is server + co-located runner; stibnite is Darwin with a launchd user agent; pyrite is NixOS with systemd and intermittent availability.
- D1's pyrite/stibnite next increment is discharged by S7 and S8 only after their implementation gates pass; implementation does not imply activation or runtime acceptance.
- Pyrite goes offline on suspend/hibernate and reconnects automatically on resume/network return without manual restart; `network-online.target` orders boot, not resume, and `Restart=on-failure` with `RestartSec=5` retains crash recovery.
  The host's own remote reconnection loop handles outages while its process survives suspend, and the default start limit permits five-second retries.
- The separate `pyrite-never-sleep` change owns machine sleep policy; S8 neither depends on it nor changes that policy, and the runner must work whether or not pyrite sleeps.
  A genuine conflict requires replanning, not a silent sleep-policy change.

S8's current immutable contract was `slice-8.json` of the untracked deploy-omnigent run `4af2fa57-541b-42f8-a307-24e76f99a40d` (2026-09-09), which attached pyrite as the third host.
That run ended `completed-with-caveat`: S0–S8 verified and magnetite deployment probes observed, with operator acceptance incomplete.
Its account-selection and isolated per-machine override fixtures, foreground unit/environment/PATH and intermittent lifecycle predicates, exact shared ACP settings, and magnetite/stibnite regression predicates must all pass.
The earlier run `dff899f2-8c1e-476b-85d9-134ca4df3863` was blocked by its G5 partial override fixture, not by machine sleep policy.
That 2026-09-09 evaluation failed because G5 added a second `machines.pyrite.settings` definition beside the required inventory environment binding; pinned Clan declares that option as non-mergeable `types.raw` (`/nix/store/mf3mvkbkb54prnwj46x83whirp041d7i-source/lib/inventory/distributed-service/service-module.nix:209-217`).
The historical failure remains in `logs/omnigent-s8-writer-eval-20260909-025025.log:43-69`.
The current contract replaces the complete settings block with `lib.mkForce`, preserving both environment values; its literal G5 evaluates to `true` against `ced3b65340c88f71482e277048ca15d88cbe3334` (`logs/omnigent-s8-recheck-20260909-implementation.log:38-51`).
This resolves the fixture conflict without changing the account-selection design, runner implementation or gates in this writer stage; artifact and remote-build acceptance still require controller evidence.
The independent artifact gate inspects the selected user's actual HM activation store YAML once and rehearses its merge while retaining runtime `host.host_id`, `host.name = "pyrite"` and the unchanged two ACP rows with empty omp passthrough.
The controller builds `checks.x86_64-linux.nixos-pyrite` once via `NixBuildRemote` on magnetite, never pyrite; no second machine build is needed for artifact inspection.
The D7 human checklist alone establishes pyrite UI online state, a completed turn and automatic suspend/resume return.

S10's current immutable contract was `slice-10.json` of the untracked deploy-omnigent run `8af34f82-2163-47d0-9a7a-ff10610dd0a8` (2026-09-09), which implemented the approved direnv mechanism on both runner modules.
That run recorded S0–S10 verified but ended `blocked` on the development-join S7 gate (index 9), with deployment not attempted.
It supersedes run `c047a554-2b00-4819-a626-87a74fdbc852` by binding the executable checks directly to each host's configured Bash output on its empty-extras PATH; the acceptance list and runtime implementation remain unchanged.
Evaluate all three effective runner PATHs with empty extras and compare each rendered HM `direnv.toml` whitelist against the configured home plus `/projects`, including changed-home fixtures.
The shared-source check must retain exactly the reviewed common packages, Linux-only bubblewrap and the Darwin system suffix; all S7/S8 account, foreground, PI carrier, ACP and lifecycle regressions remain required.
Controller-owned gate nodes then realize Bash and check both `bin/sh` and `bin/bash`, inspect rendered artifacts, and build the machine closures; the writer performs no deployment or remote operation.
The executable checks must cover each host's configured `pkgs.bash`; a check of `inputs.nixpkgs.legacyPackages.<system>.bash` counts only with output-path equality established at the same reviewed SHA.
Human attestations must separately establish an `acp:atomic` tool call such as `ls` on magnetite, the same on pyrite, a working `acp:oh-my-pi` turn, and a fresh-worktree session where `just --version` succeeds.
Record each as passed, failed or not tested; no package-membership or whitelist evaluation discharges live ACP/toolchain acceptance.

For reviewed S10 SHA `f5ad94172cc38ac5df3fb1ede5323d2be0e8423b`, the 2026-09-09 repair evaluation established that equality for magnetite, pyrite and stibnite, both in the base configuration and with empty extras.
The empty-extras evaluation also confirmed each configured Bash output's `bin` directory on its effective runner PATH.
Magnetite and pyrite resolve to `/nix/store/bwry105g7v5jspr41bx9x3fcfqsmfkq2-bash-interactive-5.3p15`; stibnite resolves to `/nix/store/4zsssszm1mddjgjszlc84kicvw8f775q-bash-interactive-5.3p15`.
This binds the configured outputs to the controller's historical successful `test -x` checks for both `bin/sh` and `bin/bash` in `gate-sandbox-10-1.json:110-123` under previous S10 run `c047a554-2b00-4819-a626-87a74fdbc852`.
Record output-path equality again for a later reviewed SHA before reusing those executable receipts; PATH membership alone does not prove executable presence.

- Machine: evaluate the composed toplevel `drvPath`, then the controller runs the single remote build gate for `.#checks.x86_64-linux.nixos-magnetite`; do not repeat an unchanged-input closure build in the writer.
- Post-deployment, read-only: `GET https://accounts.scientistexperience.net/oauth2/openid/omnigent/.well-known/openid-configuration` returns `issuer` equal to the D4 string; `kanidm person get <name>` on `magnetite` shows a `mail` line for the operator; one browser login reaches the Omnigent UI; one session streams events end to end with `proxy_buffering off;` in place; the `magnetite` host appears online in the UI within 90 seconds of `omnigent-host.service` starting.
- Operator acceptance: record laptop passkey login, the `/ui/apps` tile, Android app login, and one `acp:atomic` session individually as passed, failed, or not tested; keep these human attestations distinct from tool observations.
- Optional diagnostic, read-only: decode the `id_token` from one authorization-code exchange and confirm `"email_verified": true` beside `"email"`:

```sh
TOK=$(curl -sS -u "omnigent:${SECRET}" -d grant_type=authorization_code -d "code=<CODE>" \
  -d redirect_uri=https://omni.scientistexperience.net/auth/callback -d "code_verifier=${CV}" \
  https://accounts.scientistexperience.net/oauth2/token)
printf '%s' "$TOK" | python3 -c 'import sys,json,base64; t=json.load(sys.stdin); p=t["id_token"].split(".")[1]; print(json.dumps(json.loads(base64.urlsafe_b64decode(p+"="*(-len(p)%4))),indent=2))'
```

### S7 Darwin regression checks after S10

The immutable run contract was `slice-7.json` of the untracked deploy-omnigent run `80f36dda-338d-469b-ae83-dd94df58e7bc` (2026-09-09), which attached stibnite as the second host.
That run ended `completed-with-caveat`: S0–S7 verified and deployment probes observed, with operator acceptance incomplete.
Its literal acceptance list and deterministic gates remain the historical S7 contract; the inspection commands below retain its regressions with S8's three-host roster and S10's expanded required PATH.
The current S10 contract above owns those amended expectations; no historical gate artifact is edited.
Set `OMNIGENT_SOURCE` to the controller's pinned implementation source, not an unchanged branch tip or an untracked working-tree approximation.
Every positive evaluation must return `true`.

```bash
export OMNIGENT_SOURCE='git+file:///Users/crs58/projects/vanixiets?ref=omnigent-magnetite&rev=<IMPLEMENTATION_FULL_COMMIT>'
nix eval --impure --json --expr "$(cat <<'NIX'
let
  f = builtins.getFlake (builtins.getEnv "OMNIGENT_SOURCE");
  c = f.darwinConfigurations.stibnite.config;
  u = c.services.omnigent-host.user;
  home = c.users.users.${u}.home;
  h = c.home-manager.users.${u};
  agent = h.launchd.agents.omnigent-host;
  a = agent.config;
  logs = h.home.activation.omnigentHostLogDirectory;
  m = f.nixosConfigurations.magnetite.config;
  p = f.nixosConfigurations.magnetite.pkgs;
  r = f.packages.x86_64-linux;
  tools = f.inputs.llm-agents.packages.x86_64-linux;
in
assert builtins.attrNames f.clan.inventory.instances.omnigent.roles.host.machines == [ "magnetite" "pyrite" "stibnite" ];
assert builtins.attrNames f.clan.inventory.instances.omnigent.roles.server.machines == [ "magnetite" ];
assert c.services.omnigent-host.enable && u == c.system.primaryUser;
assert c.services.omnigent-host.serverUrl == "https://omni.scientistexperience.net" && c.services.omnigent-host.hostName == "stibnite";
assert agent.enable && agent.domain == "user" && agent.waitForNixStore;
assert h.programs.omnigent.enable && h.programs.omnigent.package == c.services.omnigent-host.package;
assert h.home.homeDirectory == home && a.EnvironmentVariables.HOME == home;
assert a.EnvironmentVariables.PI_CODING_AGENT_DIR == home + "/.atomic/agent";
assert a.EnvironmentVariables.PI_ACP_PI_COMMAND == "atomic";
assert a.EnvironmentVariables.OMNIGENT_RUNNER_ENV_PASSTHROUGH == "PI_ACP_PI_COMMAND,PI_CODING_AGENT_DIR";
assert a.ProgramArguments == [ (p.lib.getExe c.services.omnigent-host.package) "host" "--server" "https://omni.scientistexperience.net" ];
assert a.RunAtLoad && !a.KeepAlive.SuccessfulExit && a.ThrottleInterval == 5 && a.ProcessType == "Standard";
assert builtins.filter (k: a.KeepAlive.${k} != null) (builtins.attrNames a.KeepAlive) == [ "SuccessfulExit" ];
assert (a.Disabled or null) != true && (a.LimitLoadToHosts or null) == null && (a.LimitLoadFromHosts or null) == null;
assert a.WorkingDirectory == home && a.StandardOutPath == home + "/.omnigent/logs/host/service.log" && a.StandardErrorPath == a.StandardOutPath;
assert builtins.elem "setupLaunchAgents" logs.before && builtins.all (n: builtins.elem n logs.after) [ "writeBoundary" "managedConfigs" ];
assert h.programs.omnigent.settings.host.name == "stibnite";
assert h.programs.omnigent.settings.acp.agents == [
  { name = "Atomic"; command = "bunx pi-acp@0.0.33"; omnigent_mcp = false; inject_system_prompt = false; env_passthrough = [ "PI_ACP_PI_COMMAND" "PI_CODING_AGENT_DIR" ]; }
  { name = "Oh My Pi"; command = "omp acp"; omnigent_mcp = false; inject_system_prompt = false; env_passthrough = []; }
];
assert h.programs.omnigent.settings.acp == m.home-manager.users.cameron.programs.omnigent.settings.acp;
assert [ m.services.omnigent-host.user m.systemd.services.omnigent-host.serviceConfig.User ] == [ "cameron" "cameron" ];
assert builtins.removeAttrs m.systemd.services.omnigent-host.environment [ "PATH" ] == {
  HOME = "/home/cameron"; PI_ACP_PI_COMMAND = "atomic"; PI_CODING_AGENT_DIR = "/home/cameron/.atomic/agent";
  OMNIGENT_RUNNER_ENV_PASSTHROUGH = "PI_ACP_PI_COMMAND,PI_CODING_AGENT_DIR";
};
assert builtins.all (x: builtins.elem x m.systemd.services.omnigent-host.path) [ r.claude-code r.atomic tools.codex tools.pi tools.omp p.bun p.nodejs_22 p.python3 p.tmux p.git p.uv p.bubblewrap ];
assert m.systemd.services.omnigent.environment.WEB_CONCURRENCY == "1";
true
NIX
)"

nix eval --impure --json --expr "$(cat <<'NIX'
let
  f = builtins.getFlake (builtins.getEnv "OMNIGENT_SOURCE");
  base = f.darwinConfigurations.stibnite;
  u = base.config.services.omnigent-host.user;
  d = base.extendModules { modules = [ ({ lib, ... }: {
    users.users.${u}.home = lib.mkForce "/Users/omnigent-home-fixture";
    home-manager.users.${u}.home.homeDirectory = lib.mkForce "/Users/omnigent-home-fixture";
  }) ]; };
  home = d.config.users.users.${u}.home;
  a = d.config.home-manager.users.${u}.launchd.agents.omnigent-host.config;
in a.EnvironmentVariables.PI_CODING_AGENT_DIR == home + "/.atomic/agent" && a.EnvironmentVariables.HOME == home
  && a.StandardOutPath == home + "/.omnigent/logs/host/service.log" && a.StandardErrorPath == a.StandardOutPath && a.WorkingDirectory == home
NIX
)"

nix eval --impure --json --expr "$(cat <<'NIX'
let
  f = builtins.getFlake (builtins.getEnv "OMNIGENT_SOURCE");
  g = f.inputs.flake-parts.lib.mkFlake { inputs = f.inputs // { self = f; }; } {
    imports = [ (f.inputs.import-tree (f.outPath + "/modules")) ];
    clan.inventory.instances.omnigent.roles.host.settings.extraPackages = [];
  };
  d = g.darwinConfigurations.stibnite; c = d.config; p = d.pkgs;
  r = f.packages.aarch64-darwin; h = f.inputs.llm-agents.packages.aarch64-darwin;
  a = c.home-manager.users.${c.services.omnigent-host.user}.launchd.agents.omnigent-host.config;
  expected = p.lib.makeBinPath [ r.claude-code r.atomic h.codex h.pi h.omp p.bun p.nodejs_22 p.python3 p.tmux p.git p.uv p.bash p.which p.direnv p.nix ] + ":/usr/bin:/bin:/usr/sbin:/sbin";
in c.services.omnigent-host.extraPackages == [] && a.EnvironmentVariables.PATH == expected && builtins.head a.ProgramArguments == p.lib.getExe c.services.omnigent-host.package
NIX
)"
```

The negative fixture must exit nonzero with exactly `Omnigent requires exactly one server` in its diagnostic:

```bash
nix eval --impure --json --expr "$(cat <<'NIX'
let
  f = builtins.getFlake (builtins.getEnv "OMNIGENT_SOURCE");
  g = f.inputs.flake-parts.lib.mkFlake { inputs = f.inputs // { self = f; }; } {
    imports = [ (f.inputs.import-tree (f.outPath + "/modules")) ];
    clan.inventory.instances.omnigent.roles.server.machines.cinnabar.settings = { domain = "omni.scientistexperience.net"; port = 8080; };
  };
in g.nixosConfigurations.magnetite.config.system.build.toplevel.drvPath
NIX
)"
```

The contract's text gates also reject a literal `crs58` in the Darwin module or clan service and require the D7 platform-gap, expected-offline and expired-login documentation.
Inspect the rendered log activation and generated plist in the realized Home Manager generation using the controller procedure below; runtime checks must still confirm ownership, modes and behavior on the activated machine.
Only the controller proceeds from evaluation to these local builds, in order; set `OMNIGENT_PRIMARY` to `/Users/crs58/projects/vanixiets` and `OMNIGENT_SANDBOX` to the controller's gate sandbox.

```bash
nix eval --raw "$OMNIGENT_SOURCE#packages.aarch64-darwin.omnigent.drvPath"
nix build --no-link "$OMNIGENT_SOURCE#checks.aarch64-darwin.package-omnigent"
python3 "$OMNIGENT_PRIMARY/.atomic/workflows/omnigent/darwin-artifacts.py" --runtime-environment "$OMNIGENT_SANDBOX" "$OMNIGENT_SOURCE#checks.aarch64-darwin.darwin-stibnite"
```

The Python command is the current S10 Darwin rendered-artifact gate, with `--runtime-environment` as required by `slice-10.json`; its earlier execution is recorded in `gate-sandbox-10-1-43.log` under previous S10 run `c047a554-2b00-4819-a626-87a74fdbc852`.
It builds the stibnite closure once, selects the unique Home Manager generation containing the agent from that closure, and checks its rendered plist, user-domain file and activation order.
It emits the pinned source, built system and per-check observations, and fails if any inspection fails.
The preceding run's closure-only command is insufficient for this contract; successful evaluation or a historical generation receipt cannot replace the current gate.

#### Historical S7 post-build inspection evidence

The previous run `77f8e42c-34d6-4a94-8b0c-fa95cde81ad4` recorded successful package and stibnite closure builds at `7f33fcbc1afa6b318bc5508a7b599aadf1a5c2c8` in `gate-sandbox-7.json:182-195`.
The closure receipt names `/nix/store/kc9fmc0pdzf2zsp5avxcjkj09fzlg88f-home-manager-generation.drv`.
The previous inspection-completion claim, added in that commit on 2026-09-08, instead named `v251glqwgpfvwidqkm1vrxc51xa36cra-home-manager-generation.drv` at `6d3ae175693373f747a6854c71d405f79c10f315` without an independent receipt or artifact-equivalence evidence.
That run's review finding F1 was left open pending a rendered-artifact inspection receipt associated with the reviewed SHA; the successful deterministic gates did not discharge it.
This corrects the evidence claim, not D7's Home Manager ownership decision or any acceptance requirement.

The following read-only commands inspect that historical S7 generation without another build or activation; they do not discharge the current S10 Darwin rendered-artifact gate.
Keep any historical inspection output beside that run's reviewed SHA and `gate-sandbox-7-23.log`.
For the current reviewed SHA, use the controller command above rather than reusing this derivation or assuming a fresh evaluation produces the same generation.

```bash
HM_DRV=/nix/store/kc9fmc0pdzf2zsp5avxcjkj09fzlg88f-home-manager-generation.drv
HM_GENERATION=$(nix-store --query --outputs "$HM_DRV")
printf 'generation: %s\n' "$HM_GENERATION"
test -r "$HM_GENERATION/activate"
rg -n 'Activating.*(writeBoundary|managedConfigs|omnigentHostLogDirectory|setupLaunchAgents)|install -d -m 0700 .*\.omnigent/logs/host' "$HM_GENERATION/activate"
plutil -lint "$HM_GENERATION/LaunchAgents/org.nix-community.home.omnigent-host.plist"
plutil -p "$HM_GENERATION/LaunchAgents/org.nix-community.home.omnigent-host.plist"
cat "$HM_GENERATION/LaunchAgentDomains/org.nix-community.home.omnigent-host.domain"
```

The receipt must show `writeBoundary`, `managedConfigs`, the log directory's `install -d -m 0700`, and `setupLaunchAgents` in that order.
Inspect the plist for the selected home and both log destinations, the full declared environment and required store PATH, `RunAtLoad=true`, `KeepAlive.SuccessfulExit=false`, `ThrottleInterval=5`, and `ProcessType=Standard`.
Its foreground command must wait for `/nix/store` and `exec` the built Omnigent package with `host --server https://omni.scientistexperience.net`, without `--background`, `host enable` or `service_entry`; the domain file must read `user`.
`LimitLoadToSessionType=Background` is distinct from `ProcessType=Background`; the latter must remain absent.
These inspections establish rendered configuration only; log-directory ownership and mode after activation, credentials, host identity and laptop recovery remain human checks in D7.

## S11 runtime tooling

The v0.13.0 PATH audit (upstream revision `eebef804e1fe4beddc61ea232b951cddddd7f890`) adds `pkgs.gh` to the shared runner runtime on all three hosts.
The GitHub resource handler invokes `gh` in the runner environment, not the central server, so the selected user's existing `~/.config/gh/hosts.yml` OAuth state remains imperative and unchanged.
No token or credential file is copied or declared by this addition.
Linux runners also receive `pkgs.procps` for the Codex orphan-app-server `ps` probe and `pkgs.lsof` for the harness manager's abandoned-socket sweep.
These cleanup packages are Linux-only because the declared Darwin system-directory suffix already supplies `/bin/ps` and `/usr/sbin/lsof`.
The server independently starts the same harness manager and receives its own targeted `path = [ pkgs.lsof ];`, not the runner profile or its harness binaries.

The version-bound executable manifest is `.atomic/workflows/omnigent/tooling-manifest.json`.
S11 evaluates the unit and plist PATHs with empty extras and checks real executable resolution, including intended gh/procps/lsof identities, without invoking authenticated GitHub operations or cleanup.
Its complete ordered Darwin PATH and structural carriers replace S10's historical exact-list assertions without changing their bodies or defaults; S7/S8 replacements point directly at the active S11 carrier.
Executable omission controls reject missing gh, ps and lsof, including the separate server requirement.
Before accepting a version upgrade, re-audit subprocess/probe literals, helper callers and shell strings and update the manifest's version, revision and exclusions.
This proves only the reviewed executable set resolves: constructed names, downloaded scripts, SDK internals and later environment rewrites remain outside the audit.
In this Nix deployment, optional UI vendor installs remain unsupported; do not add curl, Kubernetes/Microsandbox CLIs, extra shells or an ambient profile PATH to make those optional installers appear supported.
Authenticated panel behavior and orphan cleanup remain live acceptance checks, not claims established by executable presence.

## Dedicated-worker rollout amendment, 2026-09-10

The user approved five real-human workers: Cameron on magnetite, pyrite and stibnite, and Raquel on magnetite and pyrite.
This supersedes the earlier single-owner and deferred dedicated-account recommendations below; it does not authorize activation, account enrollment, provisioning or credential copying in the current `deploy=false` run.
Linux uses integrated Home Manager and per-account system services; the following Darwin slice supplies a dedicated-UID system daemon with standalone Home Manager activation.
The shared server and existing human configurations remain unchanged, and legacy host execution remains enabled until deliberate per-machine migration.

The user explicitly selected “Dedicated accounts suffice initially”: retain Omnigent 0.13.0's upstream `sandbox: none` for the first rollout on both platforms.
No host-local sandbox option is invented, no server policy is modified, and installed bubblewrap does not establish confinement.
The account boundary covers the entire worker, including native and ACP children, terminals, auxiliaries and project hooks.
Its processes retain ordinary access allowed by that UID, including the worker Home Manager profile and shared `/nix/store`; private project inputs may enter that shared store only with the already-required project approval.
There are no additional child-sandbox read/write grants in this mode.
Supported child-sandbox policy delivery and grant validation remain future work, without a namespace-confinement claim for this rollout.

`services.omnigent-host.workers` requires an explicit intended owner and declared non-admin Unix account.
The adapter derives HOME and state from that account, rejects root, duplicate identity/home, administrative and Nix-trusted authority, and protects adapter-owned environment selectors.
Linux requires private homes, applies `UMask=0077` and `NoNewPrivileges` to worker and Home Manager activation units, and starts the worker only after successful integrated activation.
PATH order is required runtime providers, the worker's actual Home Manager profile, then extras.
Atomic's ACP-specific `PI_CODING_AGENT_DIR` routing and omp's independent state remain intact.
Workers default to execution disabled while their Home Manager configuration is prepared; direnv auto-approval also defaults to false.

Private worker-local credential files and personal GitHub/Linear identities are accepted for enrollment; no bot, signer, cache-upload authority or broad private-directory copy is granted.
`owner` is an intended association, not application-auth enforcement, and application-admin/provider grants retain their external authority.
Before activating each host, verify actual accounts, groups, trust, private canaries, enrollment identities and absence of competing hosts.
After activation, test selected native and ACP harnesses, HM-only tools, an approved Nix devshell, cache consumption, hook/auxiliary authority, restart persistence and platform lifecycle behavior.
Module checks and builds do not attest these live outcomes.

### Dedicated Darwin adapter

The dedicated-worker adapter is additive to the legacy S7 human HM agent described above.
Inventory migration, account allocation and activation remain separate delivery steps; the adapter alone neither retires that agent nor starts a new worker on stibnite.
It reuses the common worker options and capabilities, evaluates standalone HM for each declared worker, and retains that generation at `/etc/omnigent/workers/<key>` for authorized onboarding while execution is disabled.

Enabled workers use system-domain launchd jobs with explicit `UserName`.
System activation runs preparation as the worker to check the account's actual UID/GID and prepare private HOME/log parents before launchd opens the logs.
The native launcher waits for the Nix store; the worker launcher checks ownership and permissions, runs the selected HM activation as the worker, and starts the host only after success.
The worker is excluded from integrated HM and user-domain agents, so no second login owns activation.
PATH includes the same generation's profile between required runtimes and extras, followed by native macOS utilities.
Standard process QoS, throttled failure restart and ordinary sleep behavior remain unchanged.

The targeted Darwin check inspects the realized plist, its actual launcher and activation-selected profile/YAML, including upstream `sandbox: none` selection and ordinary Nix/profile visibility.
Disposable-directory tests cover preparation and startup failures; controlled account lookup and HM-activation return values isolate those effects without logging in or activating a host.
These tests do not attest runtime account isolation or daemon-context credential usability.
Before enablement, audit actual allocated UID/GID against effective sudo authority, including numeric grants and unmanaged group membership.
Declarative guards and UID observations are insufficient evidence for that obligation, and arbitrary sudoers parsing is not part of this slice.
Actual authentication, cached offline activation, protected canaries, logout/reboot and wake recovery remain post-deploy checks.

### Approved account allocation, 2026-09-11

The operator selected "Use proposed allocation" and delegated Darwin numeric-ID selection after read-only collision checks.
This resolves the earlier inventory prerequisite; no further numeric-ID approval is required for the allocation below.
These are dedicated accounts associated with humans, not bot identities or provider grants.

| Machine | Owner | Unix account and private group | Home | UID / GID |
|---|---|---|---|---|
| magnetite | Cameron | `omnigent-cameron` | `/home/omnigent-cameron` | Normal NixOS allocation |
| magnetite | Raquel | `omnigent-raquel` | `/home/omnigent-raquel` | Normal NixOS allocation |
| pyrite | Cameron | `omnigent-cameron` | `/home/omnigent-cameron` | Normal NixOS allocation |
| pyrite | Raquel | `omnigent-raquel` | `/home/omnigent-raquel` | Normal NixOS allocation |
| stibnite | Cameron | `omnigent-cameron` | `/Users/omnigent-cameron` | `551` / `551` |

Declaration evidence precedes these account edits.
The account projection of integrated source `a64e7cc1dc7955790ba3cad3e523ea41a4830cef` found no matching names or homes on the three targets.
Its stibnite declarations use UIDs `351–382`, `501`, `530`, `535`, and group GIDs `350`, `535`.
Evidence is captured in `logs/omnigent-account-allocation-20260910-213624.log`, whose evaluation exited zero.
Before editing, all existing inventory-owned paths matched that same integrated source byte for byte.
The separate chain baseline is `8ae8f65b2e522920a9ae475c75fb67592c16a390`; it is not the shared filesystem baseline.

Live stibnite evidence was collected at 2026-09-11 02:49:46 UTC in `logs/omnigent-stibnite-collisions-20260910-224946.log`.
`hostname`, `scutil --get LocalHostName`, and `scutil --get ComputerName` each returned `stibnite`.
`dscl . -list` enumerated user UIDs, group GIDs and user home records; none used the selected name, home or ID `551`.
Search-domain queries for UID `551`, GID `551`, and the user/group name `omnigent-cameron` returned no records.
The home path was absent, including as a symlink.
Live records also include undeclared `runner` UID `502` and `_rosettabuilder` UID `349`, so declaration absence alone was not treated as a collision check.
The chosen `551` follows the repository's Darwin account range while leaving its `testuser` UID `550` unused; no repository module declares `551` before this edit.
Neither the adapter fixture ID nor Raquel's blackphos UID was reused.
These read-only lookups neither created accounts nor inspected credentials, keychains or sudo policy.

All five new workers remain execution-disabled, with Home Manager generations prepared declaratively and legacy host settings retained.
Linux homes use mode `0700`, locked passwords and private primary groups without supplementary groups or SSH keys.
Darwin declares the known user and known private group explicitly; its existing adapter prepares owner-only directories at authorized activation.
`system.primaryUser` remains `crs58`.
No account deletion, automatic enrollment, model grant, key copy or remote Linux operation belongs to this change.

Before authorized account activation on each Linux host, check live name, group and home collisions locally through the deployment owner.
Before execution enablement on every host, read back actual UID/GID, private directory ownership, effective groups, sudo rules including numeric grants and aliases, and Nix allowed/trusted users.
Null Linux IDs represent future allocation, not proof that numeric sudo grants cannot apply.
Recheck stibnite's allocation immediately before account creation because these observations are time-bound.
Keep execution disabled if any readback fails, and do not copy personal state to repair enrollment.
The separate Pyrite desktop rollout may include only the sealed adapter commit `8ae8f65b2e522920a9ae475c75fb67592c16a390`, not this unreviewed inventory.
Obtain its deployment receipt before eventual worker migration rather than assuming the old Pyrite generation is still live.

The inventory check first failed with "requires exactly five declared human workers" before account declarations were added.
The completed check builds on `aarch64-darwin` and `x86_64-linux` with 20 passing cases, including cache-configuration removal fixtures and both enabled and disabled module variants.
Evidence is in `logs/omnigent-inventory-red-20260910-225429.log` and `logs/omnigent-inventory-final-build-20260910-230122.log`, with exits `1` and `0` respectively.
These are structural module tests; they neither enroll users nor test live worker cache consumption.
An additional build of `checks.aarch64-linux.omnigent-worker-inventory` evaluated its derivation but could not realize it because the configured `rosetta-builder` SSH connection was unavailable.
`logs/omnigent-inventory-all-systems-20260910-230335.log` records that platform/builder failure; no builder configuration or remote host was changed to work around it.

The existing-human/server projection in `logs/omnigent-inventory-preservation-20260910-225731.log` equals the fixed integrated baseline exactly.
It excludes the newly added worker homes from the human comparison, retaining every original human's projected fields.
The server unit remains `/nix/store/z7wca45hbmyv77kklzfhnbbvdkzagxz2-unit-omnigent.service.drv`.
`logs/omnigent-inventory-receipt-20260910-225915.log` also confirms unchanged legacy supervisors, Nix allowed/trusted users, cache settings and builders on all three hosts.
That receipt reports five disabled workers, five prepared Home Manager configurations, no new execution units, and unchanged stibnite primary user `crs58`.
These local checks use the integrated source plus this inventory delta; controller-owned same-role gates must still bind the final chain and integrated commits before handoff.

## Janette identity amendment, 2026-09-13

Janette replaces only Raquel's two experimental Linux workers.
The current matrix is Cameron on magnetite, pyrite and stibnite, and Janette on magnetite and pyrite; all five remain execution-disabled through credential preparation.
Both human profiles remain, and Cameron's workers, stibnite, the shared server and legacy execution remain unchanged.
The September 10–11 preparation matrix and its recorded Raquel checks above retain their historical scope.
The old Raquel activation candidate is superseded and must not be activated or relabeled as Janette evidence.

Janette's canonical profile/owner is `janettesmith`, her Unix worker account is `omnigent-janettesmith`, and the host names are `magnetite-janettesmith` and `pyrite-janettesmith`.
Her primary/SSO address is `janette.a.smith@gmail.com`; her GitHub username is `janetteasmith`.
The existing `github-email` helper returned `125711642+janetteasmith@users.noreply.github.com` during read-only research on 2026-09-12.
The implementation records that constant in typed `meta.gitEmail`, whose default remains `meta.email` for every other profile.
No GitHub lookup runs during evaluation, checks or activation.

Janette's human Git/jj author mail and `allowed_signers` principal use the Git address.
Her human Git configuration also derives `[github] user = "janetteasmith"` from `meta.githubUser`, following the same convention as Cameron's profile.
Her declared SSH public key and corresponding recipient `age1mqfqckczkulpne7265j5cxn0pspdlxd3d0kav368u2c2fwknnc4qe27dec` remain unchanged, and `sopsAgeKeyId` remains null.
Worker HM receives only her non-secret name and Git address through the existing Nix-only `extraHomeModules` hook, not her human modules, personal bundle or `contentPrivate`.
This identity correction grants no signing key, personal age identity, SSH agent or administrative authority.

The role-agnostic `omnigent-worker-inventory` check asserts canonical metadata and human author/principal; account bindings and the narrow worker-HM binding moved to `flake.lib.omnigentFleetObligations`, asserted on each real machine's own toplevel check.
Its negative fixtures reject wrong Git/jj mail, host name and unrelated binding content alongside the existing authority exclusions.
The controller separately compares C1 against fixed chain C0 `e235c5ae9bb32b54b0631fff97087c1a163a8230` and J1 against fixed integrated J0 `b7962a09eb9ec81467db8b1d4d05c552284e3a82`.
The original supplemental baselines evaluated Janette's complete human projection at the fixed C0 and J0 revisions above.
The controller-approved identity allowance covers exactly Git author mail, jj mail, the signer principal and `programs.git.settings.github.user`, plus generated artifacts whose differences follow only from those fields.
The GitHub field is required by canonical `meta.githubUser`; its absence from the original three-field allowance was a controller-contract gap, not a reason to suppress normal profile behavior.
Janette's home is not excluded from comparison.
The integrated comparison retains pre-existing Niri and other foreign behavior; neither source role is inferred from module presence or compared against the other role.

Kanidm provisioning, application membership, provider grants and actual worker enrollment remain later authorized human/deploy operations.
No credentials, accounts or hosts are activated by this slice.

## Deferred scope

- Managed sandbox providers: freestyle.sh, Modal, Daytona, Blaxel, Kubernetes, and OpenShell.
- A dedicated KVM or microvm sandbox host.
- Harnesses beyond Claude Code, Codex, Pi, Atomic through `acp:atomic`, and omp through `acp:oh-my-pi`; the native omp RPC replacement remains deferred (D7).
- A real `magnetite` PostgreSQL backup system in its own clan-native change alongside the existing ZFS snapshot work; D3's mandatory per-deploy dump is only a stopgap.
  Monitoring and observability also remain deferred.
- Migration of the runner to a dedicated `omnigent-host` user after Home Manager aspect PRs #2957, #2980, and #2982 merge.
- `enforce_sandbox` policy for native sessions after the dedicated-user migration, including the `PrivateUsers` and namespace-hardening review that enforcement requires.
- Direnv hardening after the S10 mechanism is proven: project trust, protected-variable ingestion, mandatory PATH retention, startup readiness and visible ACP failures; unfiltered execution under whitelisted `~/projects` is accepted for S10 (D7).
- Activation of any API-key fallback provider only after OAuth login for each harness is verified in a session.
- Separate Omnigent identities per runner or per person, if the single-owner model proves limiting.
- Routine use of `omnigent host reset-id`: shipped in `v0.13.0`, but reserved for deliberate identity recovery rather than normal deployment.

## Open questions

The earlier H1b questions Q1-Q9 were answered by the decisions of 2026-09-06; S0 on 2026-09-07 resolves former Q6 in D4 and adds the foreground/environment, ACP, mobile, and R9 constraints in place.
The remaining question identifiers are retained for continuity.

- Q1 Should a vendor CLI on NixOS require a Home Manager user service instead of the selected system service? Keep the NixOS system service unless runtime evidence establishes that need; Darwin already uses the S7 HM agent, and the later dedicated-user migration must move credentials and update HOME and the Atomic state path together, not just change `User`.
- Q2 Should the location set `proxy_buffering off;` explicitly (D6) or rely on Omnigent's `X-Accel-Buffering: no` header as superconfig does? Recommended: set it explicitly, because the NixOS module emits no buffering directive and the header is runtime behaviour the module does not guarantee; the cost is unbuffered proxying of the small static bundle on the same location, and the SSE end-to-end observation stays in the verification plan either way.
- Q3 Does Omnigent's Alembic schema depend on a database locale or encoding, given that `ensureDatabases` inherits the cluster defaults and synapse needed `allow_unsafe_locale = true` for the same cluster (`github:cameronraysmith/vanixiets@590f75195cc7acbb3926d39397bf860c2c6efc65:modules/nixos/matrix.nix:238`)? Recommended: proceed with the cluster default, since the schema uses ordinary text columns and no collation assertion was found, and treat a migration error on first start as the reversing evidence for D3.
- Q4 Has the deployed Kanidm domain migrated to level 15, which is the level whose access-control data the D4 trust argument reads? Recommended: confirm the domain level with the Kanidm admin tooling on `magnetite` during implementation and record it beside the two D4 invariants; if lower, the invariants still hold operationally but the citation basis moves to the deployed level.
- Q5 What is the exact representation of the keyless API-key stub in `~/.omnigent/config.yaml`? Recommended: a commented provider block in the file, with the key line omitted entirely, so that Omnigent parses no provider entry until the operator uncomments and fills it after OAuth login is verified.
- Q7 Is the web UI's fallback to the first online host acceptable when the remembered laptop runner is asleep? Recommended: yes for the first deployment, since `magnetite` is the only always-on runner and the operator can choose a host explicitly; revisit if sessions land on the wrong machine in practice.
- Q8 Should `OMNIGENT_GRANT_MAX_LIFETIME_DAYS` stay at the 30-day default, requiring a browser login refresh on every unattended runner each month? Recommended: yes, and record the refresh as an operator task until the runner count makes a longer lifetime worth the exposure.

## Dedicated-worker static credentials

The 2026-09-13 credential slice prepares file-backed delivery without enrolling real values or enabling any of the five workers.
Each worker's typed `credentials` options separately enable `signingKey`, each `githubTokens` resource owner, each masked `linearApiKeys` label, and optional `claudeSetupToken`; all default off.
Signing and Claude sources name a per-person shared Clan `generator` and `file`; each GitHub entry names `<worker-user>-github-token-<owner>`, fixed file `token`, and the person's `expectedLogin`.
Linear accepts only `personal` and `work` labels and a generator `<worker-user>-linear-<label>`, with fixed secret files `key`, `workspace`, `workspace-id` and `viewer-email`.
Hidden prompts produce only those selected files with `share = true`, `secret = true`, `neededFor = "services"`, worker ownership and mode `0400` on each host.
Consumers use the resulting `files.<name>.path`; Nix evaluation never reads the plaintext.
Missing ciphertext prevents a configuration with declared credentials from building or deploying, even when worker execution remains disabled.
Absent, empty, wrong-owner or wrong-mode runtime material also blocks credential-dependent activation or invocation.

Git and jj use the delegated private-key file directly, matching Cameron's Linux signing semantics on both platforms.
The declared public key and canonical `credentials.expected.gitEmail` produce the Git `allowed_signers` principal.
This narrowly approved delegation does not deliver the person's age identity, personal SOPS bundle, SSH agent, or `hm-sops-bridge` enrollment.
The worker's `gh` wrapper is its `programs.gh.package`, so Git's absolute HTTPS credential helper reaches the token reader.
It injects `GH_TOKEN` only into `gh` and its descendants, never the host environment.
Git HTTPS requests include their repository path through `useHttpPath = true`; the helper matches its first segment exactly to a declared token owner and returns nothing for unknown owners.
Other gh commands select by `OMNIGENT_GH_OWNER`, then a github.com origin remote, then `defaultOwner`; `GH_REPO` and `-R`/`--repo` must agree with that owner.
Use `OMNIGENT_GH_OWNER=sciexp gh pr create` for the organization grant.
This is explicit token selection, not a reproduction of gh's repository-resolution rules; positional/API targets pass through and rely on fine-grained owner scope for access denial.
Do not enroll classic PATs; verification checks each token's authenticated login, not provider-side scope.
Linear receives a system-SOPS-rendered `0400` inline credentials file whose workspace names and API keys are both secret placeholders, with explicit workspace selection, `LINEAR_IGNORE_ENV_FILE=1`, endpoint-override stripping and rejection of ambient or project `api_key` overrides, including the effective Git root.
The wrapper's `--workspace` argument remains the slug, not the masked label; its allow-list and the verifier's expected slug, workspace ID and viewer email are read from delivered files at runtime.
No actual workspace slug or Linear identity metadata belongs in Nix or Git plaintext.
The optional native Claude wrapper replaces the required runtime executable before Omnigent resolves it; competing environment, settings, file and Keychain credentials fail rather than selecting another grant.

Linux orders credential-dependent Home Manager and host units after and requiring `sops-install-secrets.service` when that installation mode is active; file-readiness checks also precede Home Manager writes and host execution.
Darwin wraps the maintained privileged installer with a process lock shared by activation and boot invocations.
Activation invokes that installer after account preparation and before launchd loading.
Only successful delivery publishes a root-owned, non-secret receipt containing the manifest, boot identity and file metadata; stale manifests, a different boot, missing files and partial replacement invalidate readiness.
Standalone Home Manager and host launch require that receipt and readable private files.
Workers never decrypt or invoke the privileged installer.
Network identity queries do not run at activation or startup, preserving offline restart.

Run the separately installed `omnigent-worker-verify` only during an authorized enrollment check under the actual worker home.
It compares authenticated GitHub login, each Linear viewer and organization, Omnigent `/v1/me`'s email-valued `user_id`, and the signing key's public identity against explicit declarations.
`owner` remains an association label, not evidence of authentication.
Failure reports omit credentials and do not dump provider responses.
Provider denial and expired access tokens require an explicit renewal or login step, not fallback to another identity.

Static grants are shared across each person's referencing hosts, never across people; resource-owner GitHub grants and masked-label Linear grants remain separate.
Rotate one static file with one authorized `CLAN_NO_COMMIT=1 clan vars set magnetite <generator>/<file>`, route the ciphertext, then redeploy every referencing host.
The person and the platform's authorized administrators approve scopes, recipients, issuance and revocation; the deployment operator replaces only approved static files.
GitHub PATs and Linear API keys have no automatic renewal in these adapters; revoke at the provider, since local deletion alone does not revoke a grant.
Claude setup-token renewal and provider revocation remain explicit human operations.
Kanidm person provisioning, grant issuance, recipient/scope approval and enrollment of real values remain separate human/deploy-gated steps.

OAuth refresh state remains tool-owned and mutable in Atomic, native Pi, independent omp, Codex and Omnigent directories.
Deployment, restart and rollback do not seed, import or restore their authentication files, including after logout or deletion.
The existing explicit selectors and ACP passthrough remain unchanged.
With accepted `sandbox:none`, any code running as the worker can read or use that worker's grants; root and host administrators can also access them.
Private homes and mode `0400` do not isolate credentials from the same UID, and approved projects imported into the shared Nix store remain store-visible.

`checks.<system>.omnigent-worker-credentials` owns synthetic real-module fixtures and negative controls; it is not live enrollment evidence.
The designated follow-up is systemd `LoadCredential`, optionally `LoadCredentialEncrypted` after hardware verification.
Neither is implemented by this file-backed SOPS slice.

## Worker source enrollment sequence

The declaration follow-up enables signing-key and GitHub-token delivery for Cameron and Janette on magnetite and pyrite, and Cameron on stibnite; all five workers keep `enable = false`.
Expected GitHub, Git, signing-public-key and Omnigent identities derive from the canonical owner metadata.
Cameron's workers select `sciexp` and `cameronraysmith` with `defaultOwner = "cameronraysmith"`; Janette's select only `sciexp` with `defaultOwner = "sciexp"`.
The Linear masking follow-up selects `personal` and `work` for Cameron on all three hosts, and only `personal` for Janette on magnetite and pyrite.
Claude setup-token delivery remains disabled.
The typed interface still defaults off for other workers.

`flake.lib.omnigentFleetObligations` reads the exact five-worker matrix from the real machine configurations rather than from synthetic delivery fixtures, and `omnigent-worker-inventory` retains only the cases that need no machine evaluation.
No check compares the real fleet's assertions with the expected missing-source diagnostics for each unenrolled worker; those assertions fail the machine checks directly.
The pre-enrollment state deliberately fails machine build/deploy evaluation.
Once authorized `clan vars generate` or `clan vars set` enrollment has committed all selected ciphertext under `vars/shared`, those real source assertions must pass instead.
Passing the synthetic checks does not authorize deployment or prove live credential identity.

Run these commands only in the operator's authorized enrollment/routing window, after grant and recipient approval in wizard sections A–B.
They replace the proposed GitHub/signing commands in section C; the C2 sequence below replaces the wizard's stale optional Linear examples.
Claude delivery remains undeclared and must not be generated here.
GitHub generation prompts for a hidden single-line token and confirmation; enroll once per approved person/resource-owner grant, through magnetite.
Do not paste a multiline signing key into a generator's single-line prompt.
The signing pipelines extract only `ssh-signing-key` from the approved owner's SOPS bundle and pipe it directly into `clan vars set`, never importing that bundle into the worker.
The key's match to the declared public identity remains an enrollment verification obligation.

```bash
CLAN_NO_COMMIT=1 clan vars generate magnetite --generator omnigent-cameron-github-token-sciexp --no-regenerate
CLAN_NO_COMMIT=1 clan vars generate magnetite --generator omnigent-cameron-github-token-cameronraysmith --no-regenerate
(set +x; set -o pipefail; sops -d --extract '["ssh-signing-key"]' secrets/home-manager/users/crs58/secrets.yaml | CLAN_NO_COMMIT=1 clan vars set magnetite omnigent-cameron-signing-key/key)
CLAN_NO_COMMIT=1 clan vars generate magnetite --generator omnigent-janettesmith-github-token-sciexp --no-regenerate
(set +x; set -o pipefail; sops -d --extract '["ssh-signing-key"]' secrets/home-manager/users/janettesmith/secrets.yaml | CLAN_NO_COMMIT=1 clan vars set magnetite omnigent-janettesmith-signing-key/key)
```

Alternatively, `CLAN_NO_COMMIT=1 clan vars set <machine> <generator>/<file>` accepts hidden multiline input and confirmation, each terminated by Ctrl-D.
Keep shell tracing disabled and secret values out of logs.
`CLAN_NO_COMMIT=1` prevents automatic commits, not Clan's possible Git intent-to-add; route the resulting ciphertext deliberately before evaluating the pinned deployment candidate.
Never run bare `clan vars generate <machine>` here, which would include unrelated pending generators.
Enrollment does not enable a worker or activate a host; later authorization, activation and the worker-local `omnigent-worker-verify` invocation remain separate gates.

## C2: Masked Linear enrollment

These are operator commands, not executed enrollment evidence.
Run from the repository root only after the owners approve delegation, scopes and recipients, with shell tracing disabled.
Cameron's existing bundle declares only `linear-api-key-personal`, `linear-api-key-work`, `linear-workspace-personal` and `linear-workspace-work`; it declares no workspace-ID or viewer-email entries.
Enter each expected organization ID and each person's expected Linear viewer email at the hidden `clan vars set` prompt and confirmation, ending each input with Ctrl-D.
Do not infer the Linear viewer email from Git or SSO metadata.
Enroll Cameron's personal/work grants once, then Janette's personal grant, through magnetite; shared storage serves all referencing hosts.
Janette's workspace and identity files are enrolled first; persistent hidden prompts let `--no-regenerate` reuse them and ask only for her own missing personal API key.
Never give Janette Cameron's API key.

```bash
(
set +x
set -e -o pipefail
for label in personal work; do
  sops -d --extract "[\"linear-api-key-$label\"]" secrets/home-manager/users/crs58/secrets.yaml |
    CLAN_NO_COMMIT=1 clan vars set magnetite "omnigent-cameron-linear-$label/key"
  sops -d --extract "[\"linear-workspace-$label\"]" secrets/home-manager/users/crs58/secrets.yaml |
    CLAN_NO_COMMIT=1 clan vars set magnetite "omnigent-cameron-linear-$label/workspace"
  CLAN_NO_COMMIT=1 clan vars set magnetite "omnigent-cameron-linear-$label/workspace-id"
  CLAN_NO_COMMIT=1 clan vars set magnetite "omnigent-cameron-linear-$label/viewer-email"
done
sops -d --extract '["linear-workspace-personal"]' secrets/home-manager/users/crs58/secrets.yaml |
  CLAN_NO_COMMIT=1 clan vars set magnetite omnigent-janettesmith-linear-personal/workspace
CLAN_NO_COMMIT=1 clan vars set magnetite omnigent-janettesmith-linear-personal/workspace-id
CLAN_NO_COMMIT=1 clan vars set magnetite omnigent-janettesmith-linear-personal/viewer-email
CLAN_NO_COMMIT=1 clan vars generate magnetite --generator omnigent-janettesmith-linear-personal --no-regenerate
)
```

Stop on any failed command rather than proceeding to the next grant.
Route the resulting ciphertext deliberately and re-evaluate the pinned candidate before separately authorized activation and live identity verification.
All workers remain execution-disabled throughout this sequence.

## Shared-credential migration

The 2026-09-14 shared-credential contract supersedes the earlier per-host static enrollment policy, not the host-local mutable OAuth policy.
The current matrix selects 17 shared secret files: three GitHub tokens, two signing keys and twelve Linear files.
The operator must migrate existing per-machine values before deploying the shared schema; synthetic fixture success does not satisfy real source assertions.

Pinned Clan `1c21a2388ffbf9a957a60f58d18757420666cc43`, `pkgs/clan-cli/clan_lib/vars/set.py:15-34,43-50`, resolves all referencing machines before setting a shared variable.
`clan_lib/vars/_types.py:281-295,311-322` removes each old per-machine variable and writes the shared value with that machine list.
This automatic deletion is the approved credential cleanup.
`clan_lib/vars/generate.py:358-375` fixes existing shared secrets after generation; `clan_lib/vars/secret_modules/sops.py:446-482` adds missing machine recipients and re-encrypts when recipient sets differ.
Adding a referencing host therefore requires the authorized generation/fix step before deployment, not a new copy of the person's grant.
These sources are available locally (see local: `~/ghq/git.clan.lol/clan/clan-core`).

The operator-only `logs/omnigent-migrate-shared-vars.fish` first decrypts every old source directly with `sops -d vars/per-machine/<machine>/<generator>/<file>/secret` into a `0700` temporary directory, choosing magnetite where present and pyrite only as fallback.
The operator's age key is an existing recipient; values must never reach the terminal.
Do not use `clan vars get` for this step: `clan_lib/vars/get.py:16-41` resolves the current shared schema rather than the old path.
Only after all source values are saved does the script pipe each into `CLAN_NO_COMMIT=1 clan vars set magnetite <generator>/<file>`.
It checks all shared ciphertext files, removes empty generator parents with `rmdir`, and rejects remaining per-machine paths for exactly the eight worker generators selected by the evaluated declarations.
The server's `omnigent-cookie-secret-omnigent` and all other non-worker generators remain untouched.
Clan's SOPS delete removes the variable directory only (`secret_modules/sops.py:230-233`); `rmdir` refuses nonempty parents.
Finally, the script rips its temporary plaintext directory and prints the all-three-machine fail-closed evaluation command.
The script is an operator artifact, not an automatically executed migration or enrollment evidence.

## Worker Linear parent-directory repair, 2026-09-14

Magnetite generation `lm8r61ijiw4kv860hz8ggx8j40j8a8m6` activated with both worker Home Manager units failing at `linkGeneration` because their `.config` directories were root-owned.
The activation log is `logs/omnigent-magnetite-activate-prepare-20260914-235007.log:90-139` (journal timestamps are September 15 UTC).
The operator reported that SOPS had created `.config` and `.config/linear` as `root:root` mode `0755`, while the rendered Linear files were correctly worker-owned mode `0400`.
The live repair was `chown -R <worker>:<worker> /home/<worker>/.config` for `omnigent-cameron` and `omnigent-janettesmith`, followed by restarting their Home Manager units.
That repair was already performed by hand; this change performs no host action.

The declarative fix leaves worker templates at SOPS' default `/run/secrets/rendered/<name>` and gives Home Manager ownership of the home-local symlink through `mkOutOfStoreSymlink`.
At pinned sops-nix `fbf759290e0cb0a98dfc813a4eb7d53ad1dacb57`, `modules/sops/templates/default.nix:34-38` defines that default; `pkgs/sops-install-secrets/main.go:269-279` creates custom destination parents with `os.MkdirAll(parent, os.ModePerm)`, and `:189-218` changes only the symlink's ownership, not the parent directories (see local: `/Users/crs58/ghq/github.com/Mic92/sops-nix`).
Under root activation and umask `0022`, those missing parents become root-owned `0755` directories.
Using the default skips custom-destination symlink creation entirely.
Readiness continues to require the rendered file before Home Manager activation, without requiring the home link to exist yet.
The Linear wrapper's Git-root guard, endpoint stripping and `LINEAR_IGNORE_ENV_FILE` behavior are unchanged.
Human Linear templates retain their existing destinations and content.

## ZeroTier MSS lifecycle recovery, 2026-09-15

The shared clamp remains a fixed TCP MSS of 1300 for IPv4/IPv6 INPUT and OUTPUT on `zt+` interfaces.
It mitigates constrained TCP paths; it does not guarantee every network path or UDP behavior, and it does not change interface MTU.
The lifecycle correction must converge exact legacy duplicates to one rule per family/direction and remove only those rules on stop, preserving unrelated mangle rules and chains.
It applies to an enabled NixOS iptables firewall, with IPv6 hooks following `networking.enableIPv6`; native nftables and firewalld are not covered by this implementation.

The September 15 source/live reconciliation found six copies of each rule on cinnabar and an interrupted magnetite activation, not a builder Unix-account defect.
The switch failed while reading a disappearing logind user object's GID, before firewall and other pending service work.
An advanced system profile is not successful activation; preserve the pending firewall, Home Manager and sysinit work.
That reconciliation was a read-only research run on 2026-09-15; it performed no recovery, restart, deployment or source change.

Before activation approval, require both platform `zerotier-mss-clamp` structural checks, the isolated Linux `zerotier-mss-clamp-runtime` check, `nix develop -c prek run --all-files`, independent review, one signed delivery child and a build of the exact routed integrated join's magnetite closure.
The VM must exercise actual NixOS firewall unit scripts and real iptables/ip6tables through install, legacy-duplicate convergence, repeated reload/restart, stop and re-enable, with unrelated-rule preservation and material-error checks.
These are acceptance gates, not claims that activation has occurred.

Candidate verification passed on September 15: both structural builds and `nix develop -c prek run --all-files` exited 0, and the narrow Omnigent unit/Home Manager/profile projection matched the pre-edit integrated baseline byte-for-byte.
The runtime check at candidate `9759bec8a79203b2d10fa8383551de147e30c3f1` executed Linux 6.18.42 in an isolated VM and exited 0; it was not a cached result.
It verified all lifecycle transitions and error exits above, plus IPv4/IPv6 negotiation of MSS 1300 for an offered 1460 and preservation of an offered 1200 in both directions; stopping the firewall supplied the unclamped negative control.
Full evidence is in `logs/zerotier-mss-runtime-green-20260915-2.log`, the two `zerotier-mss-structural-*-20260915.log` files, and `logs/zerotier-mss-acceptance-20260915.md`.
The observed cinnabar duplicates establish the regression; the pre-fix VM attempt timed out during dependency construction, and no automated pre-fix lifecycle failure is claimed.

The user subsequently reported working direct Cameron SSH after the laptop's phone Wi-Fi switched to Wi-Fi upstream; network reachability no longer blocks deployment approval.
After separate approval, prefer normal `clan machines update magnetite --flake "git+file:///Users/crs58/projects/vanixiets?rev=$FINAL_JOIN_SHA"`, with `FINAL_JOIN_SHA` set to the reviewed, routed and built integrated join, without moving the checkout.
The documented controller IFD correction removes its own evaluator override; it does not modify Clan's evaluator, and a direct Nix toplevel build does not validate Clan's evaluation path.
ProxyJump through `cameron@cinnabar.vanixiets.internal` remains an available alternative, not a prerequisite; a firewall-only restart would leave other pending work unfinished.
Require switch exit 0, exactly one copy of all four rules, stability after one separately authorized firewall restart, fresh direct Cameron SSH without multiplexing or KEX overrides, and healthy Cameron/Janette worker units.
Capture complete outputs and individual exits, and stop on failure: pinned NixOS firewall reload failure can remove its base firewall jump.
If the same logind race recurs, stop and re-evaluate rather than retrying, changing accounts, restarting logind or deleting pending lists.
Cinnabar duplicate cleanup requires its own later activation approval; full Omnigent application acceptance remains separate.

## VCS author identity amendment, 2026-11-09

Every git and jj author in the fleet now derives from one rule, `flake.lib.vcsAuthor meta = { name = meta.fullname; email = meta.gitEmail; }`, held by the home-manager option `vcs.author`.
Human homes default it from their own profile; the NixOS and Darwin adapters set it in each worker home from `flake.users.${worker.owner}.meta`.
Worker `owner` is now typed as a `flake.users` key in the worker options and the clan interface.
Janette's `extraHomeModules` author binding, the hand-passed meta and the credential module's `user.email` are removed; her worker's author and `expected` values are unchanged.
Cameron's workers gain a git and jj name, and the raquel, tara, christophersmith, ubuntu and janettesmith human profiles gain a jj author; no address, signer principal, signing key or token changes.
The fleet obligations replace Janette's binding with `authorBinding` over every Linux worker, whose mutants run once in `checks.x86_64-linux.omnigent-worker-inventory`; stibnite's worker is covered through the shared module.
A controller comparing protected projections against the fixed baselines recorded above must allow `programs.git.settings.user.name`, `programs.jujutsu.settings.user.name` and `programs.jujutsu.settings.user.email` for these homes.
The Janette identity amendment above remains the record of that change.
The requirements, design and task ledger for this amendment are in the OpenSpec change `openspec/changes/unify-vcs-author-identity/`, or under `openspec/changes/archive/` once it is archived.

## jj sign-on-push revset amendment, 2026-11-09

jj 0.47.1 deprecates the boolean `git.sign-on-push` in favor of the `revsets.git-sign-on-push` revset, so `modules/home/development/jujutsu.nix` now sets the revset: `"~signed() & mine()"` for personal homes, the value jj migrates `true` to, and `"none()"` otherwise, which matches the former `false`.
Worker homes therefore lose `programs.jujutsu.settings.git.sign-on-push = false` and gain `programs.jujutsu.settings.revsets.git-sign-on-push = "none()"`; no signing key, signing behavior or push-time signing changes.
The worker capability assertion in `modules/home/ai/omnigent/worker.nix` now requires the boolean key to be absent and the revset to be `none()`.
A controller comparing protected projections against the fixed baselines recorded above must allow those two `programs.jujutsu.settings` paths for every worker and human home.

## Commit signing key amendment, 2026-11-13

Each person's commit signing key is generated by the clan vars shared generator `<person>-commit-signing-key`, where `<person>` is the profile after `flake.userAliases` (`crs58` serves the `crs58` and `cameron` accounts); no host authorizes it for login and no secret is encrypted to it.
Each worker's `omnigent-<owner>-signing-key` keeps its name, file, owner, mode and delivered path, takes no prompt, and copies the owner's key through `dependencies`; `expected.signingPublicKey` is the owner's `meta.signingKey`.
The signing pipelines in the enrollment sequence above (`sops -d --extract '["ssh-signing-key"]' … | clan vars set … omnigent-<owner>-signing-key/key`) are retired, so a worker no longer holds its owner's login key once its host deploys this change.
Rotation is `clan vars generate --regenerate --generator <person>-commit-signing-key`, which regenerates the workers' copies in the same run.
The requirements, design and task ledger are in the OpenSpec change `openspec/changes/separate-commit-signing-from-login/`, or under `openspec/changes/archive/` once it is archived.
