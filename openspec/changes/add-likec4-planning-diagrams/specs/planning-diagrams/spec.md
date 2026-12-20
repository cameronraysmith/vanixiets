## ADDED Requirements

### Requirement: The planning diagrams are checked, viewed and rendered with one command each

A person working in the repository SHALL be able to check both planning projects, view them as live diagrams, render the plan views into one titled document, and write d2 and mermaid copies, each with one command, from a package the repository builds from source, with nothing downloaded at run time.
Rendered and generated files SHALL stay out of version control.

#### Scenario: The diagrams are checked

- **WHEN** a person runs the check command in the repository on a fleet Mac or Linux host
- **THEN** both projects are validated and an error in either is reported

#### Scenario: The plan is rendered

- **WHEN** a person runs the render command
- **THEN** one PDF with a titled page for each of the six plan views in a fixed order is written under the planning directory's build output, replacing the previous one whole, and version control does not show it as a new file

#### Scenario: The diagrams are viewed

- **WHEN** a person runs the serve command
- **THEN** both projects are served as live diagrams on a local port, no browser is opened by the command, and no browser is downloaded

### Requirement: The planning diagrams are planning material

The planning directory SHALL state that its diagrams are working material that may be wrong, that the flake and its modules are the source of truth for configuration, and that, the repository being public, the diagrams name only what is already public and write placeholders for the rest.

#### Scenario: A reader opens the planning directory

- **WHEN** a reader opens the planning directory's README
- **THEN** it says the diagrams are not a source of truth, lists the two projects and what each draws, names the placeholders, and describes how a private repository binds the real names without changing the public model

### Requirement: A LikeC4 release reaches the repository through the pin

A new LikeC4 release SHALL be proposed and realized through the package's pin like any other pinned package, and a release that pins a Playwright other than the one the repository's browser set provides SHALL fail to build with a message naming the fix rather than build a package that cannot find its browsers.

#### Scenario: A release with the same Playwright

- **WHEN** Renovate proposes a LikeC4 release whose Playwright is unchanged
- **THEN** realizing the pin updates the version, the source hash and the pnpm dependency hash, and nothing else needs editing unless a patch no longer applies

#### Scenario: A release that moves Playwright

- **WHEN** a LikeC4 release pins a Playwright other than the repository's browser set's
- **THEN** the package fails to build, and the browser set's fork is rebased onto that Playwright and tagged, or the catalog and lockfile are patched to the fork's version, before LikeC4 is bumped
