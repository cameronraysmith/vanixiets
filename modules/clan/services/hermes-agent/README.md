# hermes-agent (clan service)

Clan-service wrapper around the upstream
[NousResearch/hermes-agent](https://github.com/NousResearch/hermes-agent)
NixOS module.
This wrapper imports `inputs.hermes-agent.nixosModules.default` and adapts
clan-vars secrets to the upstream `services.hermes-agent.environmentFiles`
option.

The service is parked on cinnabar because it is not in use.
Setting `enable = true` for cinnabar in `modules/clan/inventory/services/hermes-agent.nix` and running `just docs topology-generate` switches it back on (`checks.x86_64-linux.fleet-topology-fresh` fails until the recipe has run); the option's description says what parking removes and what it leaves alone.
At its first start, check that both units are active, that the bot answers a message, that it transcribes a voice message, and that `journalctl -u hermes-agent -u hermes-agent-dashboard` shows no error about `/dev`.
Both units run with `PrivateDevices = true`, which hides sound cards, GPUs and every other physical device.
A tool that the agent starts inside a unit therefore cannot make a tunnel or a virtual machine, because `/dev/net/tun` and `/dev/kvm` are gone; that is intended, not a fault.
If hermes needs such a device one day, `PrivateDevices = false;` in that unit's `serviceConfig` in `flake-module.nix` takes the setting back.
The same change must remove the unit from `wanted.unitsWithPrivateDevices` in the inventory file above, because `checks.x86_64-linux.nixos-cinnabar` otherwise fails.

## What the module does

- It declares the secrets `hermes-openrouter-api-key` and `matrix-password-hermes`, and passes their files (`OPENROUTER_API_KEY`, `MATRIX_PASSWORD`) to `services.hermes-agent.environmentFiles`.
- It gives the service the Matrix homeserver, the bot's user and the allowed users through its environment.
- It adds kernel-hardening options to `hermes-agent.service`.
- It defines `hermes-agent-dashboard.service`, which listens on loopback only; Caddy on cinnabar is its reverse proxy.
- At activation it moves a `config.yaml` that does not parse out of the way before upstream's merge, and writes the merged file's lists in one style after it.

`HERMES_HOME` is `.hermes` in the service user's home directory and is not a setting.

## Settings

| Option | Default | Purpose |
|---|---|---|
| `enable` | `true` | Whether the service runs; `false` parks it |
| `serviceUser` | `cameron` | Unix user (createUser=false; user is provisioned by the machine config) |
| `openrouterApiKeyGenerator` | `hermes-openrouter-api-key` | Name of clan-vars generator for the LLM API key |
| `matrixBotPasswordGenerator` | `matrix-password-hermes` | Name of clan-vars generator for the bot's Matrix password |
| `matrixServerName` | `matrix.vanixiets.internal` | Homeserver hostname |
| `matrixUserName` | `hermes` | Bot localpart |
| `matrixHomeserverUrl` | `http://localhost:8008` | API endpoint of the homeserver, as the bot reaches it |
| `port` | `18791` | Gateway port (loopback) |
| `dashboardPort` | `18790` | Dashboard port (loopback) |
| `channelsAllowlist` | `[ ]` | Matrix MXIDs allowed to DM the bot |
| `homeRoom` | `""` | Matrix room ID of the bot's home channel; empty sets none |
| `homeRoomName` | `Home` | Display name of that room |
| `configOverrides` | `{ }` | Deep-merged into upstream's `services.hermes-agent.settings` |

## References

- Upstream NixOS module: `~/projects/planning-workspace/hermes-agent/nix/nixosModules.nix`
