## MODIFIED Requirements

### Requirement: The writer accepts only constrained requests

The writer SHALL accept one request per connection, at most 4 KiB, naming exactly one of `get` (a target, whether lazy, whether an update, whether every tag), `deepen` (a positive depth and a path), `promote` (a path) or `hydrate` (a revision and a path).
It SHALL run git and ghq without a shell, with no system or global git configuration, and with `protocol.allow=never` except for its allowed protocols, which default to `https`.

#### Scenario: A request carries an option, an unknown action, or a disallowed protocol

- **WHEN** a request reaches the writer whose target begins with `-`, whose action is outside the fixed set, whose depth is not a positive integer, whose revision is a range, a reflog entry, a path within a tree or begins with `-`, or whose URL uses a protocol outside the allowed set, such as `ext::` or `file://`
- **THEN** the writer refuses it, the requester exits non-zero, and the shared root is unchanged

#### Scenario: A request asks for every tag in a shallow clone

- **WHEN** a `get` request with an update and every tag names a shallow clone whose branch was deepened
- **THEN** every remote tag is present afterwards, every shallow boundary present before remains, and the branch's depth is unchanged

#### Scenario: A hydrate request needs a protocol the writer does not allow

- **WHEN** a `hydrate` request names a clone whose remote uses a protocol outside the allowed set
- **THEN** the fetch fails, the requester is told the hydration failed, and the revision's contents remain absent

#### Scenario: A request names a path outside the shared root

- **WHEN** a `deepen`, `promote` or `hydrate` request names a path that resolves outside the shared root
- **THEN** the writer refuses it without running git

## ADDED Requirements

### Requirement: The writer refuses targets, revisions and paths outside its grammar

The writer SHALL refuse a target that begins with `-`, contains `..` as a path segment or `::`, contains a character outside `A-Za-z0-9._~:/@+%-`, or names a scheme outside its allowed protocols, a revision that does not begin with a letter or digit, contains a character outside `A-Za-z0-9._/+-` before an optional run of `~N` or `^N` suffixes, or contains `..`, and a path that does not resolve inside the shared root.

#### Scenario: A target or revision outside the grammar

- **WHEN** a `get` names a target with a `..` segment, or a `hydrate` names a revision with `@{` or `:`
- **THEN** the writer refuses it, the requester exits 2, and the shared root is unchanged

Witness: `pkgs/by-name/ghq-shared/test_handler.py`, its refused request classes ("dotdot segment", "hydrate reflog", "hydrate tree path").

### Requirement: The writer fetches every tag a request asks for

On an update of a full clone the writer SHALL fetch every remote tag.
On a `get` that asks for every tag in a shallow clone it SHALL fetch the tags whose commits are present without a depth limit and the tags whose commits are absent at depth 1, so no existing shallow boundary is removed and the branch's depth is unchanged.

#### Scenario: An update of a full clone

- **WHEN** upstream adds a tag and an update names a full clone
- **THEN** the tag is present afterwards

Witness: `pkgs/by-name/ghq-shared/test_handler.py`, the tags case ("a full clone must fetch tags on plain update").

### Requirement: The writer moves a tag upstream moved and keeps one upstream deleted

Every tag fetch the writer runs, in a `get` with every tag, an update of a full clone and `ghq-sync --full`, SHALL move a local tag that upstream moved to upstream's target, forcing no ref but tags, and the answer SHALL say `tag moved upstream: <path> <tag> (<old commit> -> <new commit>)`, or `tag re-made upstream: <path> <tag> (<old object> -> <new object>, at <commit>)` for an annotated tag re-made at the same commit; a local tag upstream deleted SHALL stay.

#### Scenario: A get with every tag of a shallow clone

- **WHEN** upstream moves a tag a shallow clone holds and a `get` with an update and every tag names it
- **THEN** the request exits 0, the tag names upstream's commit, and the answer holds the line naming both commits

Witness: `pkgs/by-name/ghq-shared/test_handler.py`, the tags case ("a tag upstream moved must move, the reply naming both commits").

#### Scenario: An update of a full clone

- **WHEN** upstream moves a tag a full clone holds and an update names it
- **THEN** the request exits 0, the tag names upstream's commit, and the answer holds the line naming both commits; an annotated tag upstream re-made at the same commit names the new tag object, and the answer holds the line naming both objects

Witness: `pkgs/by-name/ghq-shared/test_handler_history.py`, case "An update of a full clone, or one that brings in nothing, walks no history".

#### Scenario: A full clone carries another, unforced refspec

- **WHEN** a full clone also fetches upstream's branch `topic` into `refs/topic-kept` without forcing it, upstream force-pushes `topic`, and an update names the clone
- **THEN** `refs/topic-kept` keeps its commit

Witness: `pkgs/by-name/ghq-shared/test_handler_history.py`, case "The tag fetch of a full clone's update forces tags alone".

#### Scenario: A promote

- **WHEN** upstream moves one tag a blobless clone holds and deletes another, and `ghq-sync --full` promotes the clone
- **THEN** the moved tag names upstream's commit, the line naming both commits precedes `promoted to full: <path>`, and the deleted tag still names its commit

Witness: `pkgs/by-name/ghq-shared/test-wrapper.nix`, case "a promote makes every ref's objects present, moves a tag upstream moved and keeps a deleted one".

### Requirement: A hydrate fetches only what the revision's tree lacks

On a `hydrate` the writer SHALL fetch, in one request per pass, every object of the revision's tree the clone lacks, keeping the clone's filter and depth, and SHALL skip a revision whose commit the clone does not hold without fetching it.

#### Scenario: A revision whose commit the clone does not hold

- **WHEN** a `hydrate` names a revision whose commit the clone lacks
- **THEN** the writer skips it, saying so, and fetches nothing

Witness: `pkgs/by-name/ghq-shared/test_handler.py`, case "Hydrate: every object a revision's tree needs arrives in the blobless clone, over an allowed protocol only, and a revision the clone lacks is skipped".

### Requirement: A promoted clone holds every object its refs reach

After `ghq-sync --full` promotes a clone in place, every object any of the clone's refs reaches, its tags and remote-tracking refs included, SHALL be present, so that `git --no-lazy-fetch rev-list --objects --all --missing=print` lists nothing missing.
Promoting a clone already promoted with missing objects SHALL fetch them.
The promote SHALL need no program but git, coreutils and `ghq-sync`'s own runtime inputs, which is all the writer gives it.

#### Scenario: A tag on a commit no branch reaches

- **WHEN** a blobless clone holds a tag whose commit no branch reaches, and `ghq-sync --full` promotes it, run directly with `PATH` reduced to git and coreutils or through the writer's `promote` request
- **THEN** the promote prints `promoted to full: <path>`, nothing its refs reach is missing, the tag's files read with lazy fetching off, and `remote.origin.promisor` is unset

Witness: `pkgs/by-name/ghq-shared/test_handler_boundary.py`, case "A promote through the writer".

#### Scenario: A promoted copy with missing objects

- **WHEN** a clone promoted before this change lacks the blobs of a commit only a tag reaches, and `ghq-sync --full` promotes it again
- **THEN** those blobs are present and nothing its refs reach is missing

Witness: `pkgs/by-name/ghq-shared/test-wrapper.nix`, case "a promote makes every ref's objects present, moves a tag upstream moved and keeps a deleted one".

### Requirement: A promote removes the partial-clone settings only from a whole clone

Once nothing any ref reaches is missing, a promote SHALL remove every remote's promisor settings and `extensions.partialclone`, so a clone whose partial-clone source was another remote is no longer a partial clone.
A promote that cannot make the clone whole SHALL print `failed: <path>` and SHALL leave the clone's promisor settings as they were before the promote; it SHALL never set them.

#### Scenario: The partial-clone source is another remote

- **WHEN** a clone's `extensions.partialclone` names a second remote with its own promisor settings, and `ghq-sync --full` makes the clone whole
- **THEN** it prints `promoted to full: <path>`, and no remote's promisor settings and no `extensions.partialclone` remain

#### Scenario: The promote cannot fetch everything

- **WHEN** a tag upstream deleted names a commit upstream no longer holds, or upstream cannot be reached, and `ghq-sync --full` promotes the clone
- **THEN** the promote prints `failed: <path>`, and the clone's promisor settings are as they were before the promote

Witness: `pkgs/by-name/ghq-shared/test-wrapper.nix`, case "a promote makes every ref's objects present, moves a tag upstream moved and keeps a deleted one".
