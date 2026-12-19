## 1. Reader

- [x] 1.1 Remove `&blackphos`, the `secrets/hosts/blackphos/` rule and the fallback rule's `*blackphos` from `.sops.yaml`, and `readerKeys.blackphos` from the registry, keeping the registry's entry for the host key in the vault — verify: the recipients of every sops-encrypted file under `secrets/`, `sops/` and `vars/` are equal before and after, and `checks.x86_64-linux.sops-correspondence` and `checks.x86_64-linux.secret-rotation-registry` build.

## 2. Host key

- [x] 2.1 Remove blackphos's key from `flake.lib.darwinHostKeys` and the host-key anchor comparison from `sops-correspondence`, and add `darwinHostKeys` to `host-list-keys` with fixture cases for a key pinned for a host that is not enrolled, an enrolled darwin host with no key, and a control — verify: `checks.x86_64-linux.host-list-keys` builds, and fails on a tree that pins blackphos's key again and on a tree that drops argentum's key, naming the host under `darwinHostKeys`.

## 3. Mesh

- [x] 3.1 Make `zerotier` nullable with default `null`, leave blackphos's unset, and skip a null record in the controller's `allowedIps`, `flake.lib.ztRecords`, known_hosts and the `.zt` ssh blocks — verify by evaluation: each host's `networking.hosts` or `vanixiets.hosts`, `programs.ssh.knownHosts` and homes' `programs.ssh.settings` differ from the parent only by their `blackphos.zt` entry, cinnabar's dnsmasq `address` only by `/blackphos.zt/…`, and its `zerotier-autoaccept-zerotier` script only by the allow line for blackphos's former address.

## Integration Verification

- [x] 4.1 The specs apply — verify: `openspec validate secret-custody-interface --strict` and `openspec validate fleet-host-registry-interface --strict` pass after archive.
