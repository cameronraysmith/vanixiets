# Aspects of more than one class

This folder has the modules that define a part for more than one class: NixOS, nix-darwin or home-manager.
Paths in this file are relative to `modules/`.

## Secrets

A module declares and reads secrets through one option, `vanixiets.secrets.<name>` on the NixOS and nix-darwin classes (`system/secrets.nix`), where `<name>` is the generator name:
- to declare, `vanixiets.secrets.<name> = { files.<f> = { owner = …; }; runtimeInputs = …; script = …; }`;
- to read, `config.vanixiets.secrets.<name>.files.<f>.path` (or `.value`, `.exists`, `.placeholder`).

The secrets module gives clan vars only the fields a module set, so clan's defaults decide the rest, and reads clan's values back; `resolved` is the generator as clan evaluated it, for judges of custody.
A generator one of clan's own services declares, such as sshd's `openssh`, is a provided entry: `provided = true`, its files by name only.
`nixos.base` and `darwin.base` import the secrets module; a module evaluated without the base aspect imports it itself, as clan service modules and the modules runtime tests import directly do.

A hand-entered credential is a hidden prompt, `files.<f>.deploy = false` and a script rendering the file the service reads (the `greptimedb-r2` entry in `nixos/greptimedb-server.nix`).
Generators whose script only exits 1, their file filled by `clan vars set`, keep that superseded shape, because changing a generator changes its vars and can prompt again.

Homes see the host's secrets through files their user owns, `config.vanixiets.secrets.<name>.files.<f>.{path,placeholder}`, set by `system/hm-sops-bridge.nix`; a standalone home sees `{ }`.
Committed public values are read through `flake.lib.vars` (`lib/vars.nix`); judges that need clan's whole generator tree read `flake.lib.secretsBackend.generatorsOf`.
`checks.x86_64-linux.secrets-seam-confinement` fails when a module outside these two files names `clan.core.vars` or spells the committed `vars/` layout.
Its list holds the checks and runtime tests that must pin clan itself, each with its reason.

## Shared CLI capabilities

`system/cli-tools/` exports `cli-unix`, `cli-archives`, `cli-network`, `cli-host-inspection` and their `cli-tools` aggregate under each of `flake.modules.nixos`, `flake.modules.darwin` and `flake.modules.homeManager`.
Import the export matching the consumer's module class; packages come from that consumer's `pkgs`.
The aggregate adds jq through its Home Manager module or as a system package.
The exports are opt-in: Omnigent workers import `homeManager.cli-tools`; human terminal declarations stay independent.

`cli-host-inspection` is the exception, serving whoever lands on a host, person or agent: `fastfetch` (`fastfetch --format json`), `nix-info`, `dix` (`dix diff` between two system generations), and on Linux `pciutils` and `usbutils`, all reporting without root.
The NixOS and nix-darwin `base` aspects put it on the system PATH of every account on every machine, root included.
`homeManager.engineering-tools` imports it into every home, including the standalone `claude-sandbox` and `antigravity` profiles, which have no system configuration.
So on every host any account can describe the machine without root, with `fastfetch --format json -s <modules>` (for example `-s os:kernel:cpu:memory`) and `nix-info -m`.
NixOS hosts add `systemd-detect-virt`, `lscpu -J` and `lsblk -J` for virtualisation, CPU and block-device detail.

Worker profiles prefer procps' `kill` over coreutils', matching the supervisor PATH; the shared capabilities impose no worker-specific package priorities.
`checks.<system>.omnigent-worker-capabilities` evaluates the worker module twice in Home Manager.
A valid worker home has its assertions, PATH order, ACP settings, tools, skills and harnesses compared; one composite invalid home must fail with exactly the four guard messages.
Its build confirms that the harness executables exist in the profile and that `playwright-cli` reports its packaged version; it runs no CLI adapters, archive or file utilities, or workflow-tool smoke tests.
