## MODIFIED Requirements

### Requirement: Network association is declarative, and the credentials are sops-encrypted clan vars

Every enrolled NixOS laptop of the fleet, today only pyrite, SHALL associate with the fleet's wireless network through clan-core's wifi clanService (`modules/clan/inventory/services/wifi.nix`), whose `default` role is computed from the host registry rather than naming a machine. The network's SSID and PSK SHALL be sops-encrypted, committed clan vars, MUST NOT be entered on the machine nor stored only in its `/var/lib`, and MUST NOT appear as plaintext in the repository or a world-readable store path.

#### Scenario: the credentials are shared vars, and the SSID is one for the same reason as the PSK

- **WHEN** the wifi generator and the profile the service emits are read
- **THEN** both credentials are shared clan vars under `vars/shared/wifi.<name>/` rather than `vars/per-machine/pyrite/`, because `clanServices/wifi/default.nix:88` sets `share = true` on the per-network generator carrying both prompts and `roles.default.interface` exposes no setting through which an instance declines it, which is the intent, since the network exists to serve the fleet
- **AND** the SSID is a var like the PSK because the NetworkManager profile the service emits is world-readable
- **AND** which network the `fleet` identifier denotes, and the reasoning that chose the pre-existing household network, are recorded in the design that introduced the network rather than imposed here
- **AND** this scenario and the NetworkManager-profile, zerotier and wifi-role scenarios are decidable by `nix eval` against the built configuration; the wipe, association and router scenarios are observed at install and first boot

#### Scenario: the built configuration carries NetworkManager and the declared profile

- **WHEN** `nix eval .#nixosConfigurations.pyrite.config.networking.networkmanager.enable` is evaluated
- **THEN** it returns `true`, which `clanServices/wifi/default.nix:96` sets unconditionally — not as a `mkDefault` — inside the `lib.mkIf (settings.networks != {})` opened at `:92`, making pyrite the fleet's first NetworkManager host
- **AND** `nix eval --json .#nixosConfigurations.pyrite.config.networking.networkmanager.ensureProfiles.profiles --apply builtins.attrNames` returns the declared network's identifier, and `networking.useDHCP` evaluates to `false`, forced by `nixos/modules/services/networking/networkmanager.nix:690`

#### Scenario: the credentials survive the wipe because they are repository state

- **WHEN** the recorded install path runs from a fresh ISO boot and its `blkdiscard` first step destroys `/var/lib` along with the rest of the disk
- **THEN** the SSID and the PSK are unaffected, because they are sops-encrypted clan vars in the repository rather than state on the machine
- **AND** the installed machine associates with no operator entering credentials, which is what makes the post-install association check an observation that can fail rather than a step that produces its own result

#### Scenario: the zerotier unmanaged rule is already correct and nothing is added for it

- **WHEN** `nix eval --json .#nixosConfigurations.pyrite.config.networking.networkmanager.unmanaged` is evaluated
- **THEN** it contains `interface-name:zt*`, which `clanServices/zerotier/default.nix:461` sets unconditionally and which has been inert fleet-wide because no machine enabled NetworkManager
- **AND** the pyrite configuration declares no additional `unmanaged` entry, because zerotier's `systemd.network.networks."09-zerotier"` (`:450-457`) means networkd is intended to own `zt*` and the existing entry is what keeps NetworkManager off it

#### Scenario: the association is declarative, from committed vars, with nothing typed into the installed system

- **WHEN** the installed machine is cold-booted and its wireless state is inspected
- **THEN** the active connection is the fleet network on `wlp2s0`, reached unattended across the boot, with no operator having entered an SSID or a PSK into the installed system at any point
- **AND** the profile backing it is `/var/run/NetworkManager/system-connections/fleet.nmconnection` — the path `ensureProfiles` writes, under `/run` — so the profile came from the built configuration rather than from the machine
- **AND** `/etc/NetworkManager/system-connections/` is empty, which is what separates a declared profile from one an operator added by hand through `nmcli` after the fact
- **AND** the SSID and PSK it interpolates come from the sops-encrypted `wifi.fleet` generator's files under `vars/shared/`, per the `shared` path fragment `clan_lib/vars/_types.py:41-49` returns, so neither value exists as plaintext in the repository or in the world-readable store path holding the profile

#### Scenario: unattended association depends on the router serving the SSID and the vars existing before the deploy

- **WHEN** the fleet SSID is broadcasting with the PSK the router serves, and `clan vars generate pyrite` has run against those values and its output has been committed before `clan machines install`
- **THEN** the machine associates unattended at first boot, because `autoConnect` defaults true (`clanServices/wifi/default.nix:30-33`) and lands as `connection.autoconnect` in the profile (`:107`)
- **AND** if the vars do not exist the profile interpolates empty strings and association fails silently, because no assertion and no eval-time error guards the condition
- **AND** if the SSID recorded in the var is not the one the router serves the interface never associates, which is equally unguarded, because the SSID reaches the var through a prompt the operator types and nothing compares it against the network

#### Scenario: the wifi role follows the registry

- **WHEN** `flake.lib.inventoryMembers` is read for the wifi instance's `default` role
- **THEN** it is `[ "pyrite" ]`, the one enrolled NixOS host tagged `laptop`, and `wifi.nix` names no machine
