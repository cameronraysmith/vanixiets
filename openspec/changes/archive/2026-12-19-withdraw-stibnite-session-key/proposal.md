## Why

The keypair `stibnite-agent-session`, generated on magnetite and authorized
with no restriction on `crs58` on stibnite, is used by nothing: its only
consumer is a root-only ssh alias on magnetite, and no service, timer or
script calls it. It is an Ed25519 login key, and the fleet's login keys are
moving off Ed25519. The owner decided to withdraw it rather than replace
it. Three main-spec statements name its modules.

## What Changes

- `modules/system/stibnite-session.nix` is deleted: the caller aspect
  `services.stibnite-session` (the generator and the alias) and the host
  aspect `services.stibnite-session-host` (the authorization).
- Magnetite no longer imports the caller aspect, and stibnite no longer
  imports or configures the host aspect, so `crs58`'s authorized keys on
  stibnite lose the session key.
- The generator's committed files under
  `vars/per-machine/magnetite/stibnite-agent-session/` and its rotation
  registry entry are deleted. The private half stays in git history,
  encrypted to its former readers; the key is authorized nowhere.
- `nix-builders-wiring` no longer asserts that the session key is
  authorized. Its assertions that the retired ssh build accounts and
  dispatch keys stay gone are kept.
- Build access is unaffected: it is the grpc transport of the
  `nix-builders` service, and no login key takes part in it.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `host-user-attachment-interface` (stratum: `interface`): the requirement
  fixing the stibnite session modules' file name is removed.
- `host-configuration-independence-interface` (stratum: `interface`): the
  requirement that no host configuration reads another host's evaluated
  configuration keeps its rule; the clause requiring stibnite's session
  keys to be read through `flake.lib.vars` is dropped, and its mutant adds
  a cross-host read instead of restoring the session key's.
- `host-composition-interface` (stratum: `interface`): the modules that take
  effect wherever imported no longer include `stibnite-session` and
  `stibnite-session-host`.

## Impact

- Specs: the three main specs above at archive.
- Hosts: stibnite's `crs58` authorized keys lose the session key at its
  next activation; magnetite loses the ssh alias and the generator's secret
  at its next deploy. No other host changes.
