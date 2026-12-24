## ADDED Requirements

### Requirement: A LikeC4 release reaches the repository through the pin

A new LikeC4 release SHALL be proposed and realized through the package's pin like any other pinned package, and a release that pins a Playwright other than the one the repository's browser set provides SHALL fail to build with a message naming the fix rather than build a package that cannot find its browsers.

#### Scenario: A release with the same Playwright

- **WHEN** Renovate proposes a LikeC4 release whose Playwright is unchanged
- **THEN** realizing the pin updates the version, the source hash and the pnpm dependency hash, and nothing else needs editing unless a patch no longer applies

#### Scenario: A release that moves Playwright

- **WHEN** a LikeC4 release pins a Playwright other than the repository's browser set's
- **THEN** the package fails to build, and the browser set's fork is rebased onto that Playwright and tagged, or the catalog and lockfile are patched to the fork's version, before LikeC4 is bumped
