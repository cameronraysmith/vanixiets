# Process-compose checks

process-compose starts the services of a composition as host processes in dependency order and probes them, on Linux and macOS, without systemd.
When to choose it instead of a container or a VM is in `SKILL.md`, "Choosing among integration regulators".
`process-compose-init` scaffolds a composition.

`process-compose-flake` turns each `process-compose.<name>` definition into the runner `packages.<name>`.
Building the runner starts nothing.

## The eval gate

```nix
checks.dev-platform = self'.packages.dev-platform;
```

This shows that the configuration evaluates, every package it names builds, and the runner links.
It does not show that anything starts, binds a port or answers.
It suits a composition that only serves the developer loop, while the deployed system has checks of its own.

## The executed test

A process named `test` in the composition makes process-compose-flake define `checks.<name>`, which runs the composition in the sandbox with that process enabled:

```nix
process-compose.dev-platform.settings.processes.test = {
  command = "${lib.getExe pkgs.curl} --fail http://localhost:8080/health";
  depends_on.api.condition = "process_healthy";
  availability.exit_on_end = true;
};
```

- Making it hermetic is the hard part: the services bind real ports and write state, and the build sandbox restricts both.
- Where that fails, run the composition from a recipe or a CI step in the dev shell, keep only the eval gate in `checks`, and say that the runtime test is outside them.
- If you keep fighting the sandbox, ask whether the service is really deployed as a host process; if it is a systemd unit on NixOS, write a container test.

## What it can and cannot show

It can show start order through `depends_on`, bound ports, probe results, and services in several languages talking to each other over loopback.

It cannot show systemd ordering or resource limits, NixOS module behaviour, secrets activation, the boot sequence, kernel features, or several machines, which collapse to processes on one loopback.
A fault in any of these passes here and fails in production, so a smoke test kept in process-compose for a system deployed on NixOS needs a container test beside it.

When the claim is that telemetry flows through a collector into a store, and the deployed system is NixOS, use a container test; use a VM only for capture in the kernel.
`preferences-observability-engineering` describes that test.
