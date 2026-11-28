## MODIFIED Requirements

### Requirement: The monitor actor reads and nothing else

`services.omnigraph.extraBearerTokenFiles` SHALL add each named actor's token to the server's tokens, refusing one `bearerTokensFile` names; magnetite SHALL set `monitor` from `omnigraph-monitor-token` and each `omnigraph-access` person (group `people`) from `<account>-omnigraph-token`. `server.policy.yaml` SHALL grant both only `graph_list`; `examples.policy.yaml` SHALL grant `monitor` only `read` and `people` only `read`, `invoke_query`, `change`, `branch_create` and `branch_merge`.

#### Scenario: the policy check runs

- **WHEN** `nix build .#checks.x86_64-linux.omnigraph-cluster-actor-policy` runs
- **THEN** `monitor` is allowed `read` on the first and last graph and denied `change`, `export`, `schema_apply` and `maintain`
- **AND** each person's actor is allowed `graph_list`, `read`, `invoke_query`, `change` on `main` and on another branch, `branch_create` and `branch_merge`, and denied `schema_apply`, `branch_delete`, `export`, `maintain`, `reclaim` and `config_manage`

## ADDED Requirements

### Requirement: A person's token is one shared entry on the members of their omnigraph-access instance

Every member of an `omnigraph-access` instance SHALL declare `vanixiets.secrets."<account>-omnigraph-token"`, where `<account>` is `flake.lib.accountOf` of the instance's person, with `share = true`, one file `token` of mode `0400`, no `restartUnits`, and a script writing `openssl rand -hex 32` to it.

#### Scenario: a host outside the instance gets no token

- **WHEN** cinnabar's `vanixiets.secrets` is evaluated
- **THEN** it has no entry `crs58-omnigraph-token`

### Requirement: The token's owner and reader follow the roles

On a member in the `client` role the token file SHALL be owned by the host's one attachment of the person in `home-manager-integration.attachments`; the `server` member SHALL set `services.omnigraph.extraBearerTokenFiles.<person>` to the file's path.

#### Scenario: the entry's owner follows the host's attachment

- **WHEN** `vanixiets.secrets.crs58-omnigraph-token.resolved.files.token` is evaluated on stibnite and on pyrite
- **THEN** its owner is `crs58` on stibnite and `cameron` on pyrite, its mode is `0400` and its `restartUnits` is empty on both

#### Scenario: the server reads the same file

- **WHEN** magnetite's `services.omnigraph.extraBearerTokenFiles` is evaluated
- **THEN** it maps `cameron` to the path of `crs58-omnigraph-token/token` and `monitor` to the path of `omnigraph-monitor-token/token`

### Requirement: A person's home reads the delivered token

The `magnetite` target of the person's home content SHALL read its token from `auth.source.file` set to the path of the home's view of `<account>-omnigraph-token/token` when the home has that view, and from `auth.source.store` otherwise.

#### Scenario: a client host's home names the file

- **WHEN** the `.omnigraph/config.yaml` rendered for cameron's home on pyrite, or for crs58's home on stibnite, is read
- **THEN** its `magnetite` target's `auth.source` is `file: /run/secrets/vars/shared/crs58-omnigraph-token/token`

#### Scenario: a home without the token keeps the secure store

- **WHEN** the same target is evaluated for cameron's home on cinnabar or for the standalone `crs58` home
- **THEN** its `auth.source` is `store: {}`

### Requirement: A host's delivery mismatch fails its machine check

The fleet obligation `omnigraphAccess` SHALL fail a host's machine check when the host declares an `omnigraph-access` instance's entry whose resolved owner is no attachment of the person there; when the owning home has no `programs.omnigraph.enable`, or its target named after the server host reads another source; or when the host is the server and `extraBearerTokenFiles.<person>` is not the entry's path.

#### Scenario: a mismatch fails the host

- **WHEN** `flake.lib.omnigraphAccess.failures` is evaluated over pyrite with the entry's owner forced to `root`, over pyrite with the home's target forced to `store`, over pyrite with `programs.omnigraph.enable` forced off, over stibnite with the owner forced to `root`, and over magnetite with the actor's file forced to another path
- **THEN** each returns one message naming the host and the mismatch, and the same function over the unmodified five hosts and cinnabar returns no message

### Requirement: An instance's clients are hosts of its person

`flake.lib.omnigraphAccess.problems`, asserted by every machine check, SHALL be non-empty when an `omnigraph-access` instance's roles do not name one person, its `server` role has other than one machine, or a `client` member carries no attachment of the person.

#### Scenario: the declared instance is consistent

- **WHEN** `flake.lib.omnigraphAccess.problems` is evaluated
- **THEN** it is `[]`
