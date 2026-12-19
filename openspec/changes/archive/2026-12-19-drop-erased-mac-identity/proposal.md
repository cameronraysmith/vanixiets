## Why

The Mac that held the name blackphos was erased, and the name is reserved for
the next MacBook. The repository still declared that Mac's identity: a
`.sops.yaml` reader derived from its SSH host key, the host key itself pinned
in every host's known_hosts, and its ZeroTier address and member id, which
the controller admits and the fleet resolves as `blackphos.zt`. Two
interface requirements describe the declarations that go: the correspondence
check's comparison of host-key anchors, and a ZeroTier record every host
must carry.

## What Changes

- `.sops.yaml` loses `&blackphos`, the `secrets/hosts/blackphos/` rule and
  the fallback rule's `*blackphos`. The anchor was a recipient of no file, so
  no encrypted file changes.
- `flake.secretRotation.readerKeys.blackphos` is removed. The key is not
  recorded in `destroyedReaders`, because the Bitwarden item
  `sops-blackphos-ssh` still holds the host key it is derived from; the
  registry's entry for that host key now says so.
- `sops-correspondence` no longer compares host-key anchors.
- `flake.lib.darwinHostKeys` loses blackphos's key, and `host-list-keys`
  requires it to name exactly the enrolled darwin hosts.
- `flake.fleet.hosts.<name>.zerotier` may be null, for a host that is no
  ZeroTier member; blackphos's is. The controller's `allowedIps`, the `.zt`
  records, the known_hosts entries and the `.zt` ssh blocks skip a null
  record.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `secret-custody-interface` (stratum: `interface`): the requirement
  comparing host-key anchors is removed; the correspondence check's inputs
  and anchor accounting no longer name host keys; darwin host keys are read
  by known_hosts and `host-list-keys`.
- `fleet-host-registry-interface` (stratum: `interface`): `zerotier` is
  `nullOr`, and the controller's `allowedIps` holds the non-null addresses.

## Impact

- Specs: `openspec/specs/secret-custody-interface/spec.md` and
  `openspec/specs/fleet-host-registry-interface/spec.md` at archive.
- Hosts: every host's known_hosts, `/etc/hosts` and homes' ssh configuration
  lose their `blackphos.zt` entries; cinnabar's dnsmasq loses the record and
  its ZeroTier auto-accept script the allow line for the address.
- The controller's authorization of the erased Mac's member stays until it is
  revoked on cinnabar; the declaration only stops re-admitting it.
