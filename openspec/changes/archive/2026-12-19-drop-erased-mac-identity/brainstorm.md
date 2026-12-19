# Brainstorm: drop-erased-mac-identity

The Mac that held the name blackphos was erased: its owner states that its
disk was encrypted, that it was erased and that the disk's key was destroyed.
The name is reserved for the next MacBook, and its configuration is that
machine's template. The repository still declared the erased Mac's identity:

- `&blackphos` in `.sops.yaml`, ssh-to-age of that Mac's SSH host key, named
  by the `secrets/hosts/blackphos/` rule and the fallback rule. It is a
  recipient of no encrypted file.
- its SSH host key in `flake.lib.darwinHostKeys`, so every host's known_hosts
  trusted that key for `blackphos.zt`.
- its ZeroTier address and member id in the host registry, from which the
  controller's `allowedIps`, cinnabar's `.zt` records, every host's
  `/etc/hosts` and every home's `blackphos.zt` ssh block are generated.

The SSH host key is not destroyed with the Mac: the Bitwarden item
`sops-blackphos-ssh` still holds it, and ssh-to-age of it is the former
reader. So the key is not recorded in `destroyedReaders`.

Options considered for the mesh identity:
- Keep the address in the record. The controller would keep admitting the
  erased Mac's member and the fleet would keep resolving its name.
- Derive "no member" from an existing fact. The record has no declared field
  meaning "not provisioned": its declared fields are system, endpoints,
  deploy user, services, ZeroTier record, memory (`"unknown"`, which means an
  unmeasured machine, not an absent one), `nixClassic`, `stateVersion`, tags
  and description. The derived `enrolled` is false for the reserved name, but
  also for both phones, which are ZeroTier members, so it cannot select the
  controller's members.
- Let `zerotier` be null for a host that is no member. Every reader skips a
  null record, and the next Mac sets its own once it joins.

Chosen: a nullable `zerotier` with default `null`, which the reserved name
leaves unset, so "no ZeroTier member" has one encoding.

Options considered for the host-key anchor comparison in
`sops-correspondence`:
- Keep the comparison with an empty table. Its mutant would have no subject,
  so the check would pass vacuously for that failure mode.
- Remove it. No darwin host has an anchor derived from its host key; the
  three enrolled Macs read through their clan machine keys. A new reader is
  never derived from an SSH key (the secrets guide's rule), so the next
  MacBook's reader is a native age key and would never be a host-key anchor.

Chosen: remove it. The pinned darwin host keys are instead held to the
enrolled darwin hosts by `host-list-keys`, so the next Mac's key is required
once its clan machine key is committed.
