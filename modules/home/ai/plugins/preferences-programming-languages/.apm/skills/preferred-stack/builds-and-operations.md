# Builds and operations

Read this when choosing how a project is built, checked and watched while it runs.
Nearly every role on this page is owned by another skill; the entries below are the ones this skill keeps.

| Role | Tool | State | Why | What would change it | Checked |
|---|---|---|---|---|---|
| Building a Rust workspace in Nix | crate2nix | Ready | Each crate is a derivation of its own, so an unchanged crate comes from the store or a cache | Something that does this better; crane does not, since any change to `Cargo.lock` rebuilds its one artifact for all dependencies | 2026-12-26 |
| Where telemetry is stored | GreptimeDB | Ready | One store for metrics, logs and traces, queried with SQL and PromQL | | 2026-12-26 |
| Dashboards | Perses | Ready | Dashboards are data that can be kept in the repository; `greptimedb-perses-dashboard` writes them | Its data model is stable by its README; its libraries for writing dashboards as code are still changing | 2026-12-26 |
| Running a cluster from Git | Flux | Open: a direction, not yet a rule | The cluster follows the repository from its first minute; programs come from the Nix store where practical, not from images built for the purpose | | 2026-12-26 |

While developing, telemetry goes to a small local copy of the same store and dashboards, so that a query written there works in production.

## Owned by other skills

| Role | Choice | Skill |
|---|---|---|
| What programs emit | OpenTelemetry, sent to a collector | `preferences-observability-engineering` |
| Builds, checks and environments | Nix flakes; every check a flake check | `preferences-nix-development`, `preferences-nix-checks-architecture` |
| Python and JavaScript in Nix | uv2nix with pyproject-nix; bun2nix | `preferences-nix-development` |
| Continuous integration | nixbot, which evaluates and builds every check | `preferences-nix-ci-cd-integration` |
| Formatting and scanning for secrets | treefmt, gitleaks | `preferences-nix-checks-architecture` |
| Secrets | sops with age keys | `preferences-secrets` |
| Landing changes | Stacked pull requests through a merge queue | `git-stacked-pr-integration` |
| Version control | jj where a checkout has it, git otherwise | `jj-version-control`, `preferences-git-version-control` |
| Work and its state | Linear for the state of work, OpenSpec for a change and its steps | `linear-project-management` |
