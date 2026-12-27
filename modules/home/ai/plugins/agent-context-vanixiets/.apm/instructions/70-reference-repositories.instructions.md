---
description: vanixiets reference repositories, covering the ghq lookup mechanism and fork policy.
---

## Reference repositories

Local copies of upstream sources live under `$(ghq root)/<host>/<org>/<repo>`, which is `~/ghq` unless a host shares one tree.
`ghq list -p <name>` is the authority for whether a copy exists, because it walks the filesystem rather than consulting an index; `zoxide query -l <name>` is a fast path only and must be validated against `ghq list -p` before it is relied on.
On a miss, `ghq-sync <url>` clones shallow and blobless and registers the path with the caller's zoxide.
Before reading at a revision other than the checked-out one, `ghq-sync --hydrate <rev> <path-or-owner/repo>` fetches the file contents that revision needs; Git LFS paths in the shared tree hold pointer files.
Prefer the canonical upstream over a personal fork; acquire a personal fork only when contribution back to that upstream is anticipated.
Which upstream repositories to read, by topic, and the books behind the domain-modeling skills are listed in `modules/README.md` §Reference repositories.
