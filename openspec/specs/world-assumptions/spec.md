# world-assumptions Specification

## Purpose
This capability (stratum: `world`) records the indicative assumptions about the fleet's environment that its requirements rest on, each with the violation condition under which it stops holding and the requirements that then lose their discharge, together with the designation table that grounds the vocabulary of behavioral requirements.

## Requirements

### Requirement: A1 — No native permission system

It is true of Pi's execution environment, independent of what this fleet builds, that Pi ships no built-in mechanism to gate, approve, or defer a tool call pending human interactive confirmation.
Any requirement whose discharge depends on this fact SHALL name it explicitly rather than restating it as unattributed justification prose, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

#### Scenario: Pi gains a native permission system

- **WHEN** a Pi release ships a built-in mechanism to gate, approve, or defer a tool call pending human interactive confirmation
- **THEN** this assumption is void, and the `pi-agent-environment` requirements `Permission-gate reuse`, `Non-Bash edit and write policy`, and `The non-Bash policy requires no interactive answer to permit a mutation` lose the discharge argument that currently rests on enforcing policy entirely through first-party and third-party extensions rather than a native mechanism

### Requirement: A2 — Unanswerable dialog stalls a session with UI but no human present

It is true of a Pi session that has a UI channel, independent of what this fleet builds, that a dialog left unanswered because no human is present to answer it stalls that session indefinitely, unless some other responder on the event bus answers in the human's place.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

**Scope**: a session with no UI channel at all is not covered by this claim: no dialog is ever shown to a session without a UI, so the stall this assumption describes cannot arise there. The reachable condition is therefore the inverse of headlessness — a UI channel present, a human absent — not the mere absence of a UI.

#### Scenario: An unanswerable dialog stops stalling a session with UI but no human present

- **WHEN** Pi or its host harness gains a way to hold an unresolved interactive prompt open on a session that has a UI channel but no human present, without blocking that session's progress, such as a default-on-timeout or a standing event-bus responder that answers in the human's place
- **THEN** this assumption is void, and the `pi-agent-environment` requirements `Additional shell policy`'s prompted decision class, `Non-Bash edit and write policy`'s notify-and-allow class, and `The non-Bash policy requires no interactive answer to permit a mutation` lose the discharge argument that currently rests on prompting being unsafe for a session with UI but no human present

### Requirement: A3 — Policy failure carries no safety evidence

It is true of the first-party and third-party policy machinery, independent of what this fleet builds, that a parser error, a core or adapter exception, an ambiguous repository state, or a missing or throwing capability establishes nothing about whether the mutation it was evaluating is actually unsafe.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge, for the specific failure mode found to carry evidence, once this assumption's violation condition below is observed.

#### Scenario: A failure mode is shown to correlate with an unsafe mutation

- **WHEN** a specific parser, decision, adapter, repository, or capability failure mode is shown, by incident or audit, to correlate with an actually unsafe mutation rather than with an indeterminate but harmless state
- **THEN** this assumption is void for that specific failure mode, and the `pi-agent-environment` requirements `Non-Bash edit and write policy`, `Git default-branch boundary`, `Jj diamond boundary`, and `Fail-open policy` lose the discharge argument for treating that failure as announce-and-allow rather than refuse

### Requirement: A4 — Refusing on ambiguity has a real cost and prevents nothing

It is true of this fleet's operating history, independent of what is built, that refusing an edit or write on an ambiguous or indeterminate policy state has cost every edit and write in the affected repository while having prevented no unsafe mutation.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

#### Scenario: A refusal on ambiguity is found to have prevented an unsafe mutation

- **WHEN** an audit of previously refused ambiguous cases finds at least one instance where the refusal actually prevented an unsafe mutation, rather than merely costing productivity
- **THEN** this assumption is void, and the `pi-agent-environment` requirements `Non-Bash edit and write policy` and `Fail-open policy` lose the discharge argument for preferring announce-and-allow over refuse on ambiguity

### Requirement: A5 — A tracked target is recoverable from repository history

It is true of a version-controlled repository, independent of what this fleet builds, that a target tracked by that repository's version control can be recovered from its history after an unwanted mutation.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge, for the targets it does not cover, whether or not this assumption's general form is ever violated.

**Scope**: this assumption does not extend to a target that is inside a repository's working tree but is both untracked and matched by an ignore rule, because no commit, stash, or reflog entry of that repository covers such a target; the sharp edge is recorded here rather than left implicit.

#### Scenario: A mutation targets an untracked, gitignored file inside a repository

- **WHEN** a proposed mutation's target is inside a repository's working tree, is not tracked by that repository's version control, and is matched by an ignore rule, so no commit, stash, or reflog entry of that repository covers it
- **THEN** this assumption does not hold for that target, and the `pi-agent-environment` requirements `Non-Bash edit and write policy`, `Git default-branch boundary`, and `Jj diamond boundary` announce-and-allow a mutation their own governing text describes as refusable, because the target is in fact unrecoverable by the repository's history despite being inside the repository

### Requirement: A6 — Atomic inherits Pi's configuration root unconditionally

It is true of the atomic harness as currently released, independent of what this fleet builds, that atomic inherits Pi's configuration root and loads every extension in Pi's extension directory unconditionally, with no per-extension opt-out atomic itself exposes.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

#### Scenario: Atomic gains conditional extension-directory loading

- **WHEN** a future atomic release adds its own configuration root, or makes loading Pi's extension directory conditional or opt-in rather than unconditional
- **THEN** this assumption is void, and the `pi-agent-environment` requirement `Non-Bash policy scope is declared to atomic`'s obligation to declare Pi-only extensions as force-excludes to atomic loses the discharge argument for why that declaration is necessary at all

### Requirement: A7 — Pi's enumerated path forms are exhaustive

It is true of Pi's own path resolution, independent of what this fleet builds, that the forms this fleet's policy enumerates — the `@` prefix, a leading `~`, a `file://` URL, and Unicode space variants — are the complete set of forms Pi itself accepts when opening a tool-call target.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

**Commentary**: this is a measurement-fidelity assumption in Parnas' sense: the normalized path the policy computes is an input register standing in for the path Pi actually opens, and the two coincide only while this assumption holds.

#### Scenario: Pi accepts a path form outside the enumerated set

- **WHEN** Pi's own path resolution accepts a path form not among the `@` prefix, a leading `~`, a `file://` URL, or a Unicode space variant
- **THEN** the normalized register this assumption backs no longer matches the monitored quantity it stands in for, and the `pi-agent-environment` requirements `Non-Bash policy paths are normalized as Pi resolves them`, `Git default-branch boundary`, and `Common jj health, which ordinary jj health does not extend` lose the discharge argument that the path the policy judges is the path the tool opens

### Requirement: A8 — Jj's outside-repository diagnostic is stable

It is true of the pinned jj release, independent of what this fleet builds, that jj's outside-repository diagnostic has a stable textual form followed by trailing `Hint:` advisory lines, and that this shape is what this fleet's Git-branch fallback and repository-health probes parse.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

#### Scenario: Jj changes its outside-repository diagnostic shape

- **WHEN** a jj release changes the wording, exit code, or trailing `Hint:` line shape of its outside-repository diagnostic
- **THEN** this assumption is void, and the `pi-agent-environment` requirements `Git default-branch boundary` and `Common jj health, which ordinary jj health does not extend` lose the discharge argument for falling through to the Git branch check or classifying repository health from that probe's output

### Requirement: Grounded vocabulary for behavioral requirements

The corpus SHALL provide one designation record per content term this repository's `behavioral`-stratum requirements use, recording the term, the sense in which it is used when a term carries more than one, the world phenomenon it denotes, and whether that phenomenon is world-only, shared with the machine, or machine-only.
A term found to denote two distinct phenomena within this repository's vocabulary SHALL be recorded as two rows rather than collapsed into one.

#### Scenario: The designation records are read

- **WHEN** the designation records are read
- **THEN** they are the rows of this table, one per term and sense

| Term | Sense | World phenomenon it denotes | Status |
|---|---|---|---|
| session | autonomous | a bounded episode during which an agent acts without a human present to answer a prompt | world-only |
| session | Pi-persisted | Pi's own stored record of a run (a session file, or the absence of one under `--no-session`) | machine-only |
| package | fleet | a named unit of externally sourced code with recorded provenance (commit, hash, license) this fleet vets before use | world-only |
| package | nix | a Nix derivation output with a store path | machine-only |
| policy | fleet | the organization's decision about which mutations are acceptable, independent of what enforces it | world-only |
| policy | machine | the running decision core (permission-gate, or the first-party pure core) that classifies a tool call | machine-only |
| `@` | Pi | Pi's own path-prefix sigil in its path-resolution grammar | machine-only |
| `@` | jj | jj's revset symbol for the current working-copy commit | machine-only |
| mutation | world | an irreversible-to-a-person change made to a file or a repository someone maintains | world-only |
| mutation | machine | the specific tool-call class the policy core classifies (`edit`, `write`, a semantic HTTP verb) | machine-only |
| activation | world | the human act of authorizing a new configuration to take effect on a real machine | world-only |
| activation | machine | the nix-darwin system-profile-link switch a `just activate` run performs | machine-only |
| probe | measurement | the act of interrogating actual repository state to learn something true about it | shared |
| probe | machine | a specific subprocess invocation (for example `jj --ignore-working-copy log ...`) with a literal argv and exit code | machine-only |
| machine | WRSPM | M, whatever executes the program, in this framework's own vocabulary | machine-only |
| machine | fleet | a nix-darwin laptop or cloud server this fleet manages | world-only |
| host | fleet | a physical or virtual machine in the fleet that runs a configuration | world-only |
| host | nix | the build or target platform designation nixpkgs cross-compilation vocabulary uses (`buildHost`/`hostPlatform`) | machine-only |
| interface | WRSPM | the alphabet of phenomena shared between world and machine, at which the specification is stated | shared |
| interface | nix/code | a module option interface, or a TypeScript interface type in extension source | machine-only |
| permission system | — | a native mechanism that gates a tool call pending human interactive approval | world-only |
| dialog | — | an interactive prompt awaiting a human's answer | world-only |
| UI channel | — | the means by which a Pi session can present a dialog to a human at all, independent of whether one is actually present to answer it | world-only |
| repository | recoverability | a version-controlled tree whose history can potentially recover a prior state of a file within it | shared |
| repository | forge-hosted | a version-controlled tree kept on a forge, whose declared outputs a build service can be asked to build | shared |
| history | — | the sequence of recorded prior states a repository's version-control system retains | shared |
| target | — | the file or path a proposed mutation would act on | shared |
| path | — | the string identifying a target's location, in whatever form the tool that opens it accepts | shared |
| untracked file | — | a file present in a repository's working tree that its version-control system has never recorded | shared |
| gitignored file | — | a file a repository's ignore rules exclude from being tracked even if added | shared |
| diagnostic | — | the textual output a probe emits describing the state it found | shared |
| `Hint:` line | — | a trailing advisory line jj appends after certain diagnostics | machine-only |
| configuration root | — | the directory atomic inherits from Pi and treats as the source of its own settings | machine-only |
| extension directory | — | the directory Pi loads extensions from unconditionally once a harness inherits its configuration root | machine-only |
| build service | fleet | a service that evaluates a forge-hosted repository's declared outputs, builds them, and publishes the outcome back to that forge | world-only |
| build service | machine | one running service unit and the state it owns, distinguished by its own user, database, and state directory | machine-only |
| forge | — | the hosted service where a forge-hosted repository lives, which announces its events and displays the outcomes published about it | world-only |
| forge application | — | a registered identity on a forge through which a build service acts, whose installation selection bounds the repositories that identity can see | shared |
| delivery | — | a message a forge sends a build service announcing that something happened in a repository | shared |
| check run | — | a named pass-or-fail outcome a build service publishes on a forge against a repository's commit | shared |
| required check | — | the repository's own forge-side configuration naming which check runs must pass before a change may merge | world-only |
| hostname | service | the public name at which a person reaches a service over the network | shared |
| hostname | host | the name the fleet gives one of its hosts, such as `magnetite`, which a requirement also writes as the host's name or the name of the host | shared |
| certificate | — | the credential that lets a hostname be served over a connection a browser accepts without warning | shared |
| forge credential | — | a secret value that authenticates a build service to a forge, or authenticates a forge's delivery to that service | shared |
| build capacity | — | the finite memory, processor time, and store disk available on one host at one time, shared by everything running on it | world-only |
| operator | — | the person who maintains this fleet's hosts and holds the credentials its services use | world-only |
| suspended state | — | a low-power state in which a host stops running entirely and does nothing further until a wake source rouses it | world-only |
| inactivity | — | an elapsed interval during which no person operates a host's own keyboard, pointer, or panel | world-only |
| wake source | — | a physical or electrical event a suspended host will resume for, such as a control pressed on the machine itself | shared |
| panel | — | the display built into a laptop, which is the surface a person standing at that machine looks at | shared |
| login screen | — | the state in which a host displays a credential prompt at its panel and no person is logged in | shared |
| desktop session | — | the state in which a person is logged in at a host's panel and interacting with a graphical desktop | shared |
| settings panel | — | the interface a desktop offers a person for changing that desktop's own settings, at the machine | shared |
| power source | — | whether a laptop is drawing from mains power or from its own battery | shared |
| telemetry store | — | the one service that keeps the fleet's series and answers queries over them | shared |
| signal | — | a measurable quantity of a host or of a service on it, such as available memory, a unit's restart count, or a pool's health | world-only |
| memory | — | the finite working store a host's processes draw on, whose available and used amounts are signals of that host | shared |
| out-of-memory | — | the event in which the kernel kills a process because its host's memory, or a service's memory ceiling, ran out; an out-of-memory signal counts those events on a host | shared |
| service | — | a program a host runs continuously on behalf of people or of other services, such as the forge, the build service, or the telemetry store | shared |
| source | — | the place on a host a collector reads a signal from, such as the host's own kernel counters or an endpoint on which a service publishes its own signals | shared |
| log record | — | a timestamped text record of one event a host or a service emits, one of the two kinds of telemetry that are not series | shared |
| trace | — | a record of one request's path through one or more services as a tree of timed spans, the other kind of telemetry that is not a series | shared |
| series | — | a named sequence of timestamped measurements of one signal, distinguished by its labels, kept in one database of the telemetry store | shared |
| database | telemetry | a named partition of the telemetry store whose series share one retention and are queried together | shared |
| database | service-state | a relational database a service keeps its own state in, on the host's database instance | machine-only |
| part of a database | — | a table within one of the telemetry store's databases, holding some of that database's series, which can carry a retention of its own that overrides the database's | shared |
| retention | — | the age past which a database's series are no longer kept or returned to a reader | shared |
| envelope | — | the ceilings on memory, disk, and processor share a service may draw on its host, together with its place in the order the kernel kills processes under memory pressure | shared |
| throttle | — | the kernel's slowing of a service once its memory reaches a level set below its memory ceiling, by reclaiming that service's memory before granting it more | shared |
| parallelism | — | the number of tasks a service runs at once | shared |
| memory pressure | — | the condition in which a host's demand for memory exceeds what it has, so the kernel must reclaim or kill | world-only |
| evaluation | build service | the part of a build service's work that computes a repository's declared outputs, which draws the most memory of any work on its host | world-only |
| collector | — | the service on a host that gathers that host's signals and writes them to the telemetry store | shared |
| queued interval | — | measurements a collector has gathered but the telemetry store has not yet accepted | shared |
| gap | — | an interval within a series for which measurements were gathered, or were due to be, but none are stored | shared |
| cardinality | — | the number of distinct series one signal produces | shared |
| writer | database | a person or service permitted to add series to a database | shared |
| writer | reference tree | the one account permitted to change a host's reference tree, held by no person and no agent | shared |
| reader | — | a person or service permitted to query a database's series | shared |
| store credential | — | a secret that authenticates a writer or reader to the telemetry store, or the telemetry store to its object storage | shared |
| object storage | — | the off-host bucket service in which the telemetry store keeps its series' data | shared |
| object data | — | the data the telemetry store keeps in object storage, where its series' data lives | shared |
| local state | — | the files a service keeps on its own host's disk | shared |
| unit | — | a supervised service or job on a host whose running state and restarts the host's supervisor records | shared |
| Omnigent worker | — | a service the fleet runs on behalf of one person to carry out Omnigent agent work, whose unit name carries that person's name | shared |
| person | service | a human being on whose behalf the fleet runs a service, or who uses one | world-only |
| person | account | a human who works under an account on a host | world-only |
| alias | — | a fixed name the fleet assigns one person, stored in place of that person's name | shared |
| failure notice | — | a message on the fleet's notification service telling a person that a named unit on a named host failed | shared |
| notification service | — | the fleet's push-message service, which delivers a message posted to a topic to every device subscribed to it | world-only |
| notifier | — | the job on a host that posts a failure notice to the fleet's notification service when a unit there fails | shared |
| credential | notification service | a secret a publisher presents to the fleet's notification service to be allowed to post to a topic that requires one | shared |
| vendor | — | the organization that publishes the telemetry store's software | world-only |
| release | vendor | a version of the telemetry store's software its vendor publishes; stable when its version carries no prerelease suffix | world-only |
| build | vendor | the packaged program of a release that its vendor publishes, as distinct from a package a channel builds from the vendor's source | world-only |
| channel | — | a nixpkgs branch this fleet pins packages from, which carries a vendor's release some time after the vendor publishes it | world-only |
| usage report | — | data a vendor's software sends back to its vendor about its own installation and use | shared |
| binary cache | — | a service that serves build outputs to hosts that would otherwise build them | world-only |
| web front end | — | the service on a host that terminates connections for its hostnames and forwards them to the services behind it | shared |
| overlay network | — | the fleet's private ZeroTier network, membership of which lets a host reach another host's mesh-only names | world-only |
| store account | — | a named identity the telemetry store authenticates, holding one store credential and one fixed permission to write, to read, or both | shared |
| watched list | — | the fleet's single list of units whose running state and restarts the collector records | shared |
| regulator | — | a check that fails when the property it watches does not hold, whether run when a host's configuration is evaluated or periodically on the host | shared |
| mutant | — | a deliberately broken variant of a configuration or regulator input, used to show that a regulator can fail | shared |
| runtime test | — | an on-demand test that runs services together in a container or a virtual machine and observes their behavior | shared |
| configuration | — | the declared settings from which a host's running system is built and activated | shared |
| kernel | — | the operating-system core of a host, which allocates its memory and kills a process when memory runs out | shared |
| kill preference | — | the weight a process declares for being chosen first or last when the kernel must kill a process for memory | shared |
| compressed swap | — | a swap device held compressed in a host's own memory, into which the kernel moves pages under memory pressure | shared |
| process | — | one running program on a host, identified to a reader only by its program name | shared |
| identifier | per-process | a value a series carries that tells one process apart from another process with the same program name | shared |
| process number | — | the number a host's kernel assigns a process when it starts, which differs for each process started | shared |
| command line | — | the program name and arguments with which a process was started | shared |
| memory floor | — | the least memory a process must hold for the collector to record a series for it | shared |
| storage pool | — | the pool of disks on a host from which every dataset on that host draws its space | shared |
| disk share | — | the portion of a host's storage pool set aside for one service, with a cap on what it may use and an amount held for it | shared |
| automatic snapshot | — | a copy of a disk share's contents a host takes on a schedule, which keeps holding the space it references | shared |
| query language | — | a language in which a reader asks the telemetry store for series, such as PromQL or SQL | shared |
| dashboard | — | the web pages a telemetry store serves through which a reader views its series as panels | shared |
| alert | — | a message on the fleet's notification service telling a person that an alert instance has started firing, is still firing, or has resolved | shared |
| alert rule | — | a named condition over a signal's series, with a severity and a holding time, whose truth on a host means one known failure class is present there | shared |
| alert instance | — | one alert rule's condition holding for one host and one set of labels, from the time it first holds until it resolves | shared |
| severity | — | the urgency an alert rule declares, critical, warning or info, which decides how loudly and how often a person is told | shared |
| evaluator | alerting | the job on magnetite that once a minute checks every alert rule against the telemetry store and posts alerts, each such check being one pass of the evaluator | shared |
| evaluator | build service | the build service's program that performs its evaluation, the first process the kernel kills on magnetite under memory pressure | shared |
| heartbeat | — | the minimum-priority message each completed pass of the evaluator posts, whose absence shows the evaluator has gone silent | shared |
| dead-man | — | the job on cinnabar that raises an alert when no heartbeat has reached the notification service for 10 minutes | shared |
| topic | — | a named channel on the fleet's notification service to which a publisher posts and from which every subscribed device receives | shared |
| alert budget | — | the number of firing alerts and failure notices, info alerts excluded, that may be posted in a rolling 24 hours across the fleet and from any one laptop before the excess is itself reported | shared |
| agent | — | software that works under an account on a person's behalf, without that person present | world-only |
| account | world | the standing under which a person, or an agent acting for a person, works on a host, with its own private home and its own credentials | shared |
| account | nix | a `users.users.<name>` declaration in a host's configuration | machine-only |
| private home | — | an account's own directory on a host, which no other account without administrative authority can read | shared |
| reference repository | — | a copy of an upstream project's source kept on a host so that accounts there can read it, as opposed to a repository someone maintains | shared |
| reference tree | — | the one location on a host holding every reference repository that host's participating accounts read | shared |
| participating account | — | an account the operator has declared as reading a host's reference tree | shared |
| acquisition request | — | a participating account's ask that a reference repository be added to, refreshed in, or deepened within the reference tree | shared |
| repository-local setting | — | a setting stored inside one repository that names a program git runs as whichever account uses that repository | shared |
| per-account copy | — | a reference repository an account held in its own private home before the reference tree was shared | shared |
| administrator | — | an account on a host that can run any program as any other account on that host | shared |
| failure class | — | a kind of fault a host or a service on it can be in, such as a degraded storage pool or a failed unit, which one alert rule is written to detect | shared |
| condition | alerting | the statement over a signal's series, or over dev-loop records, that an alert rule checks on each pass of the evaluator, and which either holds or does not | shared |
| holding time | — | how long an alert rule's condition must hold on every pass of the evaluator before its alert instance fires | shared |
| publisher | — | a person or service that posts a message to a topic of the fleet's notification service | shared |
| fleet | — | the set of hosts this repository configures, together with the services they run for the people who use them | world-only |
| pass | evaluator | one run of the evaluator over every alert rule, once a minute | shared |
| memory incident | — | an episode of memory pressure on a host, ending in reclaim or in the kernel killing a process | world-only |
| path | alert delivery | the chain of services an alert travels from the telemetry store, through the evaluator and the notification service, to a person's device | shared |
| time zone | — | a region's rule for converting an instant into a person's local clock time, including its daylight-saving changes | world-only |
| always-on host | — | a host the fleet expects to report its memory signal at all times, such as magnetite, whose silence is itself reported | shared |
| dev-loop history | — | the fleet's lasting record of how changes moved through the build service, the merge queue and deploys, kept in the telemetry store's dev-loop database for 365 days | shared |
| dev-loop record | — | one entry of the dev-loop history describing one event: an attribute's outcome in a build, a finished build, a batch event or a deploy | shared |
| build | build service | one run of the build service over one commit of a forge-hosted repository, from the time the build service accepts it until it finishes | shared |
| attribute | — | one declared output of a forge-hosted repository that a build evaluates and builds, and whose outcome the build service records | shared |
| derivation | — | the recipe from which one attribute's output is built, named by a store path, so that the same derivation in two builds means the same inputs | shared |
| outcome | — | how an attribute ended in one build: passed, failed on its own, failed because something it depends on failed, was cancelled, or was abandoned | shared |
| commit | — | one recorded state of a forge-hosted repository's history, named by its hash | shared |
| pull request | — | a proposed change to a forge-hosted repository, which the build service builds before the change may merge | shared |
| merge queue | — | the service that groups approved pull requests into batches, builds each batch and lands the batches that pass | shared |
| batch | — | a group of pull requests the merge queue builds and lands together | shared |
| batch event | — | one of the five transitions the merge queue announces for a batch: formed, built, landed, bisecting and done | shared |
| deploy | — | one activation, in the machine sense, of a configuration on a host, including the one each NixOS boot performs | shared |
| deploy record | — | the entry a host writes at each deploy naming the host, the closure it activated, the closure it replaced and the time | shared |
| closure | host | the complete built system a configuration produces for one host, identified by its store path | shared |
| closure | home | the complete set of built files and programs one account's home configuration produces, which a cloud session's setup step fetches from the binary cache and activates without producing it | shared |
| collected host | — | a host whose deploy records a collector ships to the telemetry store: magnetite, cinnabar, pyrite and stibnite | shared |
| error text | — | the free-form message the build service keeps when an attribute or a build fails, which can carry compiler output and repository content | shared |
| message body | — | the free text of a log record, as distinct from the named fields parsed out of it | shared |
| free text | — | any value whose content is not drawn from a fixed or bounded set, such as an error message or a whole log line | world-only |
| flaky attribute | — | within a window, an attribute whose one derivation both passed and failed on its own in builds there | shared |
| abandoned attribute | — | an optional attribute the build service stopped waiting for once the required attributes had settled, which this fleet's patch to it marked with fixed error text until 2026-11-25; stored rows from before then still carry it | shared |
| formation-to-land | — | for one batch, the interval from the merge queue forming it to the merge queue announcing it done | shared |
| queue wait | — | for one build, the interval from the build service accepting it to the build starting | shared |
| event | dev-loop | one occurrence in the dev loop, such as an attribute finishing, a build finishing, a batch transition or a deploy, that one dev-loop record describes | shared |
| field | — | one named value a dev-loop record or a source's entry carries | shared |
| credential | service database | a password or other secret that authenticates a reader to a service's own relational database | shared |
| credential | Linear | a key that lets an agent act in one of the operator's Linear workspaces, kept in a secret file that only the readers named for it can open | shared |
| agent host | — | a host of the fleet that runs a collector of its own, which gathers that host's signals and sends them on to the telemetry store | shared |
| provisioned host | — | a host of the fleet that currently exists and runs, as opposed to one that is only configured and is created on demand | world-only |
| ingress | — | the part of magnetite's collector that alone accepts other hosts' signals and writes them to the telemetry store | shared |
| collection certificate | — | the credential each agent host presents to the ingress, issued by the fleet's own collection authority, without which the ingress refuses the connection | shared |
| laptop | — | a portable host of the fleet, such as pyrite, that sleeps, travels and is powered off in ordinary use, so that its silence is not a fault | world-only |
| file system | — | a mounted dataset of a host's storage pool, whose used and free space are signals of that host | shared |
| disk health | — | the condition a physical disk reports about itself, such as a critical warning, its wear, its spare capacity and its media errors | shared |
| back-pressure | — | the ingress refusing signals for a while because it cannot pass them on, which the sending collector answers by keeping them and trying again | shared |
| notifier instance | — | one run of the notifier for one failed unit on one host, which the host's supervisor records as a unit of its own | shared |
| identifier | collector start | a value the collector's signals about itself carry that differs at each start of the collector | shared |
| owner | — | the person an Omnigent worker runs for, whose name the worker's unit name carries | world-only |
| collection | — | a collector's continuing gathering of its host's signals | shared |
| job | — | a unit that runs to completion each time it is started, by a timer or by another unit's failure, such as a regulator or the notifier | shared |
| expected host | — | for one alert rule, a host from which the fleet expects its signal: every collecting host, or for the disk-health rules each collecting host with a disk-health source | shared |
| silent | — | of a host or a job, having sent nothing it is expected to send for a stated time: a host no memory signal, the evaluator no heartbeat | shared |
| day | — | a UTC calendar day, the period the reconcile compares | shared |
| watch service | — | a monitoring service run by a third party outside the fleet, healthchecks.io, that expects a ping from the dead-man at a set period and emails the operator when one is late | world-only |
| ping | — | the request the dead-man sends the watch service at the end of a run in which it found the path working, which the watch service counts as the dead-man being alive | shared |
| email | — | a message the watch service sends to the operator's mailbox, delivered by a mail provider that runs on no host of the fleet | world-only |
| dashboard service | — | the service at its own hostname through which an admitted person views the fleet's signals and the dev-loop history, as distinct from the dashboard the telemetry store itself serves | shared |
| view | — | one named page of the dashboard service, holding charts over one subject, committed to the repository | shared |
| chart | — | one plot or table within a view, drawn from one query of the telemetry store | shared |
| dashboard group | — | the group of people the identity provider lets into the dashboard service | shared |
| admitted person | — | a person the identity provider has let into the dashboard service as a member of the dashboard group | shared |
| identity provider | — | the service that authenticates the fleet's people and tells another service who they are and whether to let them in, Kanidm here | shared |
| browser | dashboard | the program on a person's own device through which the person views the dashboard service | world-only |
| browser | relay | the program on a host of the fleet, Helium, in which the person works with their own browser profiles, signed-in sites and browser extensions such as the password manager | shared |
| browser profile | — | one separate set of a browser's signed-in sites, browser extensions and their settings, of which a person may keep several in one browser | shared |
| browser extension | — | a program a browser profile runs alongside the pages it shows, with the access to them the person grants it | shared |
| password manager | — | the browser extension, Bitwarden here, from which the person fills their stored sign-in details into sites | world-only |
| browser policy | — | a setting imposed on a browser from outside it, which the person cannot change from within that browser | shared |
| relay | — | the part of the agent that listens on the person's host for the relay extension and passes the agent's browser requests to it | shared |
| relay extension | — | the browser extension through which the relay drives tabs of the person's browser, published with each agent release | shared |
| extension folder | — | the one folder in an account's private home from which a browser profile loads the relay extension and into which the relay writes a newer release of it | shared |
| unpacked load | — | the person's act, once in a browser profile, of telling the browser to run a browser extension from a folder on the host rather than from the browser's extension catalogue | world-only |
| extension identity | — | the identifier a browser assigns a loaded browser extension, under which a browser profile keeps that extension's settings and permissions | shared |
| tab | — | one page a browser profile shows, which the person, or an agent through the relay, can open, read and act on | shared |
| browser request | — | an agent's request to open, read or act on a page, carried out in a browser the agent runs for itself or, when the request asks for the relay, in the person's browser | shared |
| release | agent | a version of the agent's software its publisher ships, together with the relay extension of the same version | world-only |
| darwin host | — | an agent host that runs macOS under nix-darwin, stibnite today, whose jobs launchd starts and whose job states and disk health its probe reads, as distinct from the NixOS hosts | shared |
| launchd job | — | a job or service a darwin host's launchd starts from its declaration, whose state, runs and last exit code launchd reports for as long as it is loaded, and of which launchd reports nothing once it is not loaded | shared |
| kept-alive job | — | a launchd job that launchd restarts whenever it stops, so that it is expected to be running whenever its darwin host is awake | shared |
| probe | darwin host | the job on a darwin host that once a minute, while the host is awake, reads each allow-listed launchd job's state and the host's disk health and writes them where the collector gathers them | shared |
| sleep | — | a laptop's suspended state, in which it runs nothing and sends nothing until it wakes | world-only |
| dark wake | — | a brief wake of a sleeping laptop for maintenance, without its panel lit, after which it sleeps again | world-only |
| watched launchd jobs | — | the fleet's single list of launchd job labels whose state, runs and last exit code a darwin host's probe reads, each job on it an allow-listed launchd job | shared |
| secret | — | a value whose disclosure would let someone act as the fleet, its operator, or a person in it | world-only |
| secret file | — | a file in the repository holding secrets, protected so that only its readers can recover them | shared |
| reader | secret file | a key whose holder can recover a secret file's contents | shared |
| operator credential | — | a secret that authenticates the operator to an outside service such as the forge, a DNS provider or a binary cache | world-only |
| operator identity | — | the personal key the operator uses day to day to read secrets | shared |
| recovery key | — | a key kept offline whose only use is to regain access to secrets when every other reader is lost | world-only |
| personal key | — | the private key a person holds to read the secrets meant for them | shared |
| machine key | — | the private key a host holds to read the secrets meant for it, distinct from its host key | shared |
| host key | — | the key a host proves its identity with over SSH, which the fleet pins for its hosts | shared |
| public key | — | the non-secret half of a key pair, from which anyone can encrypt to its holder or verify the holder's identity | shared |
| key store | — | the password manager in which the operator keeps people's SSH key pairs | world-only |
| workstation | — | a host a person logs into and works at, and which holds that person's personal key | world-only |
| retired host | — | a host that no longer exists, or a host's earlier hardware after the host was moved to new hardware | world-only |
| maintenance tool | — | a command the operator runs by hand to change the fleet's keys, readers or secrets | shared |
| working tree | — | the files of a repository's checkout on disk, tracked or not | shared |
| automated runner | — | an unattended run on a forge's or provider's machines that holds its own key to read the secrets it needs | shared |
| change | repository | a set of edits proposed to a repository and pushed to its forge for checking before it is accepted | shared |
| reader rule | — | the repository's own statement of which readers each secret file must have | shared |
| procedure | documentation | a sequence of steps the documentation tells a person to perform | world-only |
| documentation | — | the prose the fleet publishes describing how its hosts and secrets are arranged and how to operate them | world-only |
| correspondence | key | the fact that a public key the repository names is the public half of the key the named person or host actually holds | world-only |
| key | — | the secret half of a key pair, or the pair itself, held by a person or a host; qualified as personal key, machine key, host key, recovery key or public key wherever the sense matters | world-only |
| hardware | host | the physical machine a host runs on, which a host can outlive when it is moved to new hardware | world-only |
| item | key store | one named entry in the key store, holding a key pair or a credential and the fields that describe it | world-only |
| command | — | an instruction a person or a maintenance tool runs, named in the documentation or the repository, to act on a host, a secret file or the key store | shared |
| dependency updater | — | the service that looks for newer releases of a forge-hosted repository's dependencies and proposes each update to that repository as an update pull request | shared |
| hosted updater | — | the vendor-operated instance of the dependency updater's software that served this repository before the fleet ran its own, and which runs no update tasks for it | world-only |
| run | dependency updater | one pass of the dependency updater over the repository, started by its schedule or by the operator | shared |
| dry run | — | a run of the dependency updater that performs every step up to writing, records what it would have committed and opened, and writes nothing to the forge | shared |
| dependency | — | an externally sourced component a forge-hosted repository declares at a chosen version, such as a flake input or an npm package | shared |
| release | dependency | a version of a dependency that its upstream publishes, which the dependency updater can propose moving to | world-only |
| declaration | — | the place in a forge-hosted repository that states which version of a dependency it wants, such as a flake input's reference or a package's version range | shared |
| lock file | — | a file in a forge-hosted repository that records the exact versions its declarations resolved to, or a projection of another lock file into the form the build consumes | shared |
| derived pin | — | a declaration the repository requires to equal the version of another dependency rather than choosing its own | shared |
| npm Playwright pin | — | the version the documentation package declares for the npm `playwright` and `@playwright/test` packages, a derived pin | shared |
| Playwright flake input | — | the flake input that provides the Playwright driver and browsers the documentation tests run against, whose driver version the npm Playwright pin must equal | shared |
| consistent commit | — | a commit in which every lock file agrees with the declarations it records and every derived pin equals its source | shared |
| update pull request | — | a pull request the dependency updater opens to move one or more dependencies to newer releases | shared |
| update task | — | a command the repository asks the dependency updater to run in its copy of the repository after it changes a declaration and before it commits | shared |
| allowlist | — | the operator's list of patterns naming the commands the dependency updater may run as update tasks | shared |
| branch | — | a named, movable reference to a commit in a forge-hosted repository, on which a pull request proposes its change | shared |
| push | — | the act of sending commits to a branch of a forge-hosted repository, after which the build service evaluates the new tip | shared |
| follow-up commit | — | a commit pushed to a pull request after its first push to repair what the first push left inconsistent | shared |
| application key | — | the long-lived private key of a forge application, from which short-lived forge credentials for its installation are minted | shared |
| merge authorization | — | a person's act on a pull request that tells the merge queue to land it once its required checks pass, such as applying the queue's label or enabling auto-merge | shared |
| bypass | — | standing on the forge that exempts an identity from a repository's required checks and branch rules | shared |
| dependency dashboard | — | the issue on the forge in which the dependency updater lists the updates it has pending, held or awaiting approval | shared |
| flake input | — | a dependency a forge-hosted repository's flake declares by reference, whose exact version the flake lock file records | shared |
| comment | — | a message a person or service posts on a pull request or an issue on the forge | shared |
| Renovate instance | — | one running copy of the dependency updater's software, writing to the forge under one forge identity; the hosted updater and the fleet's updater are two instances | shared |
| flake-input updater | — | the dependency updater that refreshes the locked revisions of branch-tracking flake inputs, one pull request per input, apart from Renovate | shared |
| branch-tracking flake input | — | a flake input whose declaration names a branch, or no reference at all, so its locked revision moves whenever that branch does | shared |
| cloud session | — | a Claude Code conversation that runs in a container Anthropic hosts, started from claude.ai/code, the command line or another cloud session | shared |
| cloud environment | — | a named definition the operator owns on Anthropic's platform (allowed hosts, variables, setup step) from which cloud sessions start | shared |
| container | — | the virtual machine one cloud session runs in, either freshly built or started from an environment snapshot | shared |
| setup step | — | the shell script a cloud environment defines, which the platform runs as root in a freshly built container after cloning the attached repositories and before the model starts | shared |
| environment snapshot | — | the platform's saved copy of a container's disk after a successful setup step, from which later cloud sessions on the same cloud environment start without running it | shared |
| first prompt | — | the first turn of a cloud session, whose context the model reads before any of its tools runs | shared |
| user context | — | the instructions this repository generates for the operator's agents to follow in every repository they work in | shared |
| skill corpus | — | the named agent skills this repository composes for the operator's agents, first-party and vendored | shared |
| skill | — | one named set of instructions in the skill corpus, which an agent lists in its context and reads in full when it uses it | shared |
| required tool | — | a command-line program a skill tells the agent to run and cannot do its work without | shared |
| agent's shell | — | the shell in which a cloud session's agent runs commands | shared |
| attached repository | — | a repository selected when a cloud session starts, which the platform clones into its container and serves through the GitHub gate | shared |
| repository context | — | the instructions a repository carries for agents working in it, as distinct from the user context | shared |
| harness-owned state | — | the files and programs the platform places in a container and manages itself, such as its launcher settings, its hooks, its synced skills and the Claude Code program | shared |
| GitHub gate | — | the platform's filter on a cloud session's GitHub traffic, which refuses archive, codeload and API requests for repositories not attached to the session and serves anonymous git reads | world-only |
| pinned revision | — | one commit of this repository named by its full hash | shared |
| bootstrap run | — | one execution, inside a container, of the work this repository defines to install the user context, the skill corpus, the required tools and the repository context | shared |
| bootstrap report | — | a record a bootstrap run leaves in the container, stating what it installed, what it could not install and why, readable by the operator from the cloud session | shared |
| controller session | — | a cloud session the operator starts to create other cloud sessions on its cloud environment, change that environment's setup step and read what the other sessions report | shared |
| approval card | — | the prompt the platform shows the operator before it applies a change to a cloud environment that a cloud session proposes | shared |
| operator action | — | an act the operator performs by hand, such as starting a cloud session with a prompt, as distinct from accepting an approval card | world-only |
| Linear workspace | — | a named organisation on Linear in which the operator's issues, projects and documents live, reached with a key that workspace issues | world-only |
| disk | cloud session | the persistent storage of a cloud session's container, which survives into the environment snapshot, as distinct from memory-backed storage that does not | shared |
| interactive terminal | — | a terminal screen a person watches and types into while a program runs, as distinct from a shell that only runs commands and returns their output | world-only |
| clipboard | — | the copy-and-paste buffer of a person's desktop session | world-only |
| main branch | — | this repository's default branch on the forge, whose newest commits the build service builds and publishes, and which a cloud environment that is not pinned follows | shared |
| input source | — | the fetched contents of one flake input at the version the flake lock file records, which evaluating the flake needs before anything is built | shared |
| plugin group | — | a named set of skills, or of agent instructions, that this repository publishes as one installable unit | shared |
| marketplace | — | the catalogue of plugin groups this repository publishes, which a person registers once in a tool to browse and install plugin groups from it | shared |
| apm consumer | — | a person, outside this fleet or in it, who registers the marketplace with apm and installs plugin groups into a project of their own | world-only |
| Claude app | — | Anthropic's Claude Code program or Claude desktop application, in which a person can add a marketplace by the forge name of its repository | world-only |
| Claude user | — | a person who has added the marketplace in a Claude app and installs plugin groups from it | world-only |
| skills CLI | — | the `skills` command-line program (vercel-labs/skills, run as `npx skills`), which clones a repository by its forge name and installs the individual skills it finds there | world-only |
| skills CLI user | — | a person who lists or installs skills from this repository with the skills CLI | world-only |
| evaluator | Nix | the program that computes the derivations a commit's declarations describe: stock Nix, or an alternative implementation such as iets answering to the same command name | shared |
| home configuration | — | the declared settings from which one user's environment on one platform is built and activated, separately from any host's configuration | shared |
| check | — | a test the build service builds for a pull request whose inputs it depends on, publishing its outcome as a check run | shared |
| refactor | — | a change to the repository whose author states that it alters no host's configuration, home configuration, check or runtime test, or only those it names as declared differences | shared |
| declared difference | — | a host's configuration, home configuration, check or runtime test that a refactor names, with its reason, before it is accepted, as one it changes, adds or removes, either certainly or possibly | shared |
| base commit | — | the commit a refactor starts from, against which its effect is judged | shared |
| candidate commit | — | the commit that carries a refactor's edits | shared |
| comparison | refactor | setting the derivations of every host's configuration, home configuration, check and runtime test at a refactor's base commit beside those at its candidate commit | shared |
| evaluation cost | — | the processor time, memory and work an evaluator spends computing one derivation, or the names of a set of them, from a commit's declarations | shared |
| cost measurement | — | one computation, by a fresh evaluator process, whose evaluation cost is recorded together with the evaluator, host and other work running at the time | shared |
| baseline | evaluation cost | the cost measurements of an unchanged commit, kept in the repository, against which a later claim about evaluation cost is compared | shared |
| fleet member | — | an apparatus enrolled by name in the fleet's overlay network and recorded in the host registry: a host, or a phone | shared |
| phone | — | a fleet member a person carries that runs no configuration this fleet builds | world-only |
| host kind | — | whether a fleet member is a NixOS host, a nix-darwin host or a phone, which decides how it is built and reached | shared |
| system | — | the processor architecture and operating system pair a host's configuration is built for, such as x86_64-linux or aarch64-darwin | shared |
| host registry | — | the one record per fleet member, kept in the repository, of its name, system and the other facts about it | shared |
| host fact | — | one property of a fleet member that the host registry records, such as its system, its memory or the account it is deployed as | shared |
| derived fact | — | a host fact computed from other host facts rather than written down | shared |
| fleet pin | — | the literal list of hosts and their kinds kept in the repository apart from the host registry, against which the registry's derived kinds are compared | shared |
| checked host | — | a host whose configuration the fleet's per-host checks evaluate before a change merges | shared |
| enrolled host | — | a host whose name a machine has taken, holding a machine key the fleet's secret store recognises | shared |
| cloud server | — | a rented virtual server at a cloud provider on which a host runs, which exists or not by the operator's decision | world-only |
| cloud machine type | — | a provider's named size of cloud server, which fixes its processors and memory | world-only |
| service role | — | the part a service gives one host or device, such as controller, peer, server or agent, which decides what that member does for the service | shared |
| role membership | — | the set of hosts that play one service role | shared |
| inventory tag | — | a label the operator gives hosts to select them as a group, both for a service role and for deploying several hosts in one command | shared |
| externally joined member | — | a fleet member that joins the overlay network with its own client rather than through the fleet's configuration, today the nix-darwin hosts and the phones | shared |
| state version | — | the release a host's stateful defaults were first set from, fixed when the host is installed and not changed afterwards | shared |
| graph store | — | the program on a host that keeps the fleet's graphs and answers queries and changes to them over the network, OmniGraph on magnetite | shared |
| graph | — | one named body of entities and their relations that the graph store keeps and answers questions about | shared |
| example graph | — | a graph whose content is example data recreated from its published seed, so its loss costs no one's work | world-only |
| seed | — | the published file of example data loaded once into a new example graph | shared |
| graph data | — | everything the graph store keeps for its graphs across restarts: the graphs, their history, their policies and the record of which writer holds them | shared |
| graph data name | — | the name that identifies one body of graph data in either storage location and records the storage format its graphs were created at | shared |
| storage format | — | the version of the on-disk layout the graph store wrote a graph in, which every later release that serves the graph must read | shared |
| entity count | — | the number of entities of a graph as the graph store reports it for its current version | shared |
| stored query | — | a named question declared with a graph, which the graph store answers on request | shared |
| writer | graph store | a running program that holds graph data open for change; the graph store admits one at a time | shared |
| direct writer | — | a writer the operator runs by hand against graph data, outside the graph store's own service | shared |
| writer claim | — | the record a writer leaves in graph data naming itself as its one writer, which any later writer must find absent before it starts | shared |
| stale writer claim | — | a writer claim left behind by a writer that is no longer running | shared |
| crash | — | the end of the graph store's run without its own orderly shutdown, by a kill, a fault or a loss of power | shared |
| boot | — | one period of a host's running between two starts of its operating system | shared |
| serving | — | the state in which the graph store answers for every graph it is configured with and none is blocked | shared |
| blocked graph | — | a graph the graph store is configured with but could not open at its last start | shared |
| storage location | — | where a host's graph store keeps its graph data: that host's disk or a bucket, one at a time | shared |
| bucket | — | a named container of objects at the fleet's object storage provider, Cloudflare R2, reached over the network with a credential | shared |
| disk | host | the storage attached to one host, which survives its reboots and is lost with the host | shared |
| local snapshot | — | a read-only image of graph data as it stood at one instant, kept on the host's disk and lost with it | shared |
| graph backup | — | a copy of graph data made from one local snapshot and held in a bucket away from the host, which survives the loss of the host and its disk | shared |
| runbook | — | the written procedure in the repository's operations docs that the operator follows for a named task | shared |
| recovery notice | — | a low-priority message on the fleet's notification service telling the operator that the graph store cleared a stale writer claim on a named host | shared |
| primary user | — | the person a host belongs to and is set up around, at most one per host, whose account on it is that person's own | shared |
| admin account | — | the one account on a darwin host through which the operator administers it and under which its system-wide steps that act for a user run, which may or may not belong to the host's primary user | shared |
| person-account correspondence | — | the fixed pairing between a person and the one account name under which the fleet keeps that person's home configuration and keys, which for cameron is crs58 and for every other person is the person's own name | world-only |
| private settings | — | the part of a person's home configuration that only that person's own accounts may hold, such as the references to that person's secrets and personal choices | shared |
| fleet description | — | the repository's statement of the fleet's hosts, people, packages and inputs, from which every host and home configuration is built | shared |
| checked system | — | a platform, x86_64-linux or aarch64-darwin, for which the fleet's checks are built | shared |
| feature | fleet | a capability the fleet runs on one or more hosts, such as the build service, the forge or the telemetry store, together with the services and secrets it needs, as distinct from the repository files that declare it | shared |
| secret backend | — | the tool that produces, encrypts, stores and installs the fleet's secrets on its hosts; clan's vars today | shared |
| secret seam | — | the part of the repository that alone translates what features state about their secrets into the secret backend's terms and reads their delivered locations back | shared |
| delivered secret | — | a secret installed on a host at a fixed location, which the services its custody names read at runtime | shared |
| custody | secret | who may read a delivered secret, at which point of a host's activation it is installed, and which units restart when it changes | shared |
| recipe | secret | the program and prompts that produce a secret's value when it is first generated or regenerated | shared |
| generator | clan | clan's declaration of one named group of secret and public files: its recipe, its files' custody and whether hosts share it | machine-only |
| delivery step | — | one change of a refactor that is accepted on its own comparison, so that the refactor lands as several | shared |
| base settings | — | the settings every host of one kind, NixOS or darwin, receives in common from the fleet description, separately from the settings particular to that host | shared |
| agent tooling | — | the coding agents and their supporting tools that a person's home configuration receives together when that person works with agents | shared |
| part | — | one named portion of the base settings or of the agent tooling, holding one concern, which a host's configuration, a home configuration or a check can take without the rest | shared |
| parts list | — | the one statement in the fleet description naming, in order, every part of the base settings of one kind of host, or of the agent tooling | shared |
| member order | — | the order in which a host's or home's list of installed packages, accounts or other entries holds its members, as distinct from which members it holds | shared |
| review binding | — | a key in a person's pull-request dashboard that starts an action on the selected pull request, such as enqueueing it or opening a code review | shared |
| restatement step | — | one delivery step that rewrites the base settings of one kind of host, or the agent tooling, as a parts list, accepted on its own comparison | shared |
| Homebrew entry | — | one tap, command-line formula or application that a darwin host's configuration asks Homebrew to install, listed among the entries of its kind | shared |
| group | — | a named set of accounts on a host, identified by a group id, that grants its members shared access | shared |
| capability | fleet | a service or facility a host provides to people or to other hosts, such as a telemetry store, a reference tree or a provider's network setup | world-only |
| aspect | nix | a named module under `flake.modules.<class>.<name>` that a host configuration imports to take up one capability or shared shape | machine-only |
| cloud provider | — | the company whose infrastructure runs a cloud server, Hetzner Cloud or Google Cloud | world-only |
| network uplink | — | the network interface through which a cloud server reaches the internet | shared |
| dataset | ZFS | a named file system in a host's storage pool, carrying properties such as quota, reservation and whether it is snapshotted | shared |
| install-time declaration | — | the statement of a host's disk layout from which it was installed, which later deploys do not reapply | shared |
| activation step | — | one ordered piece of work a darwin host performs while a new configuration takes effect | shared |
| uid | — | the number by which a host's operating system identifies an account, which that host alone holds and which decides whose files the account owns | shared |
| recorded uid | — | the uid the repository records for an account a person holds on a nix-darwin host, which every deploy of that host asks the host to give the account | shared |
| attached account | — | an account a person holds on a host that the repository records together with that person, as distinct from an account a service uses | shared |
| deploy check | — | a run on a host of the checks a deploy would make before changing anything; on a nix-darwin host (`darwin-rebuild check`) a run whose checks pass goes on to activate the new configuration without setting the system profile | shared |

#### Scenario: The terms with two senses are read

- **WHEN** the table is read for terms that carry two senses in this repository
- **THEN** twenty-seven terms carry more than one sense today and are disambiguated by separate rows rather than left to context: `session`, `package`, `policy`, `@`, `mutation`, `activation`, `probe`, `machine`, `host`, `interface`, `repository`, `build service`, `database`, `hostname`, `evaluator`, `person`, `writer`, `account`, `build`, `path`, `credential`, `identifier`, `browser`, `release`, `reader`, `closure`, and `disk`, of which `probe`, `release`, `credential`, `evaluator` and `writer` carry three and every other term two

#### Scenario: A term resolves to two phenomena

- **WHEN** a content term used in a behavioral requirement denotes two distinct phenomena within this repository's vocabulary
- **THEN** this designation table records both senses as separate rows rather than collapsing them into one

#### Scenario: A behavioral requirement uses an unlisted term

- **WHEN** the designation lint finds a content noun in a behavioral requirement that resolves to no row in this table
- **THEN** the noun is either added here as a world or shared phenomenon, or the requirement using it is redirected toward the interface stratum, and neither disposition is applied silently

### Requirement: A13 — Resuming this laptop from a suspended state is unreliable, and recovering a failed resume requires a person at the machine

It is true of pyrite, this fleet's bare-metal Apple laptop, independent of its configuration, that a suspend sometimes never resumes, that only a control on the machine wakes it, and that it no longer suspends in use, falling silent instead by power-off, reboot or leaving the network.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

**Evidence**: a host which entered a suspended state sometimes never ran again, measured at 7 failures against 30 successes across 14 boots, with no distinguishing record left behind and no identified mechanism, and the duration of the suspended interval did not predict which outcome occurred; its only remaining wake source is a physical control on the machine itself, so a host that fails to resume and a host that resumes without anyone present to press that control are indistinguishable from anywhere but the machine, an automatic suspend is a cost taken on behalf of a person who is by definition absent, and a deliberate suspend a cost taken by someone standing there; on 2026-10-27 its logind set `HandleLidSwitch=lock` and `HandleLidSwitchExternalPower=lock`, its last `systemd-suspend` entry across 75 journal boots was dated 2026-09-09, and on 2026-10-25 it booted seven times between 23:42 and 23:58 EDT (`journalctl -b all -u systemd-suspend.service` and `journalctl --list-boots` on pyrite; `logs/s4/brainstorm-prep.md` C4).

#### Scenario: Resume becomes reliable, or a wake source reachable from elsewhere appears

- **WHEN** this host is observed to resume from a suspended state across a run of attempts long enough to distinguish it from the recorded failure rate, or a wake source becomes available that a person not at the machine can trigger
- **THEN** this assumption is void, and the `graphical-desktop-session` requirement `The laptop does not suspend itself when nobody is using it` loses the reason it exists, becoming a preference about power use rather than an avoidance of a known harm

#### Scenario: pyrite suspends in use again

- **WHEN** pyrite's journal records `systemd-suspend` runs during ordinary use, or its lid switch suspends it again
- **THEN** this assumption is void for its silence, and the `fleet-alerting` requirement `A missing signal is itself reported` loses the argument that pyrite's silence comes from power-off, reboot or leaving the network, on which its acceptance by taking pyrite offline rests

### Requirement: A29 — Cloudflare R2 behaves as S3-compatible object storage for the telemetry store's client

It is true of Cloudflare R2, independent of what this fleet builds, that it serves the S3 operations the telemetry store's client issues, addressed path-style with region `auto` and no instance metadata, under an Object Read & Write token minted for the `sciexp` bucket.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

**Evidence**: the bucket's durability and the token's scope are set and provided by Cloudflare, and this machine does not assert them; no activation exercises this assumption before magnetite's first with the telemetry store, so that activation's confirmation and the hourly readiness probe are its monitors.

#### Scenario: R2 refuses or mishandles an operation the telemetry store's client issues

- **WHEN** R2 rejects a path-style request, a request naming region `auto`, or any object operation the telemetry store issues under its prefix, or the telemetry store fails to report ready after start because its object storage is unreachable
- **THEN** this assumption is void, and the `telemetry-store` requirement `A database keeps its series for its retention and no longer` and the `telemetry-store-interface` requirement `Object data lives under one prefix of one bucket` lose the discharge argument that rests on object data being kept in R2

### Requirement: A30 — nixpkgs channels lag the telemetry store's vendor releases and omit its dashboard

It is true of nixpkgs, independent of what this fleet builds, that its GreptimeDB package reaches the channels this fleet pins some time after the vendor publishes a release, and omits the web dashboard the vendor's release build embeds.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

**Evidence**: on 2026-10-16 `nixpkgs-unstable` and `nixos-unstable` both carried GreptimeDB 1.1.4, while the vendor had published 1.2.1 on 2026-09-16 and nixpkgs master alone carried it; the nixpkgs source build depends on nightly-only Rust features enabled through `RUSTC_BOOTSTRAP`, one reason the channel package trails the vendor's release; and the vendor's release tarball is built with the `servers/dashboard` feature, serving the dashboard at `/dashboard/`, while the nixpkgs build omits that feature.

#### Scenario: The pinned channel carries the deployed release with the dashboard

- **WHEN** the nixpkgs revision this fleet pins carries a stable GreptimeDB release at or above the version the fleet deploys, built with the embedded dashboard
- **THEN** this assumption is void for that release, and the `telemetry-store` requirement `The telemetry store runs a stable vendor release that serves its dashboard` loses the discharge argument for running the vendor's own build instead of the channel's package; the evaluation-time release check then accepts either package once the channel's package declares the dashboard, and choosing between them is the operator's decision

### Requirement: A31 — magnetite's memory is finite and shared with the build service's evaluation work

It is true of magnetite, independent of what this fleet builds, that its memory is finite, that the build service's evaluation draws more of it than any other work there, and that pages moved into its compressed swap occupy memory no per-service ceiling accounts for.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

**Evidence**: magnetite is a 16-vCPU cloud guest with 30.6 GiB of usable memory, and overlapping evaluations exhausted that memory and brought the host down on 2026-09-27 and 2026-10-01; a ceiling chosen for the telemetry store or the collector is therefore a share of a pool the evaluation already draws on, and sizing either in isolation establishes nothing about the host.

#### Scenario: The evaluation work stops sharing magnetite's memory, or magnetite's memory changes

- **WHEN** the build service's evaluation work moves to another host, or magnetite's memory is resized
- **THEN** this assumption no longer describes magnetite, and the `telemetry-store` requirement `The telemetry store stays inside a memory envelope that leaves build capacity to the build service` loses the sizing argument its ceilings and kill order rest on, until they are chosen again against the host as it then is

### Requirement: A32 — magnetite has no /dev/kvm, and the kernel's kill order does not depend on the host it runs on

It is true of magnetite, independent of what this fleet builds, that it exposes no `/dev/kvm` while pyrite does, and of the Linux kernel that it picks which process to kill for memory from declared kill preferences the same way in a virtual machine on pyrite as on magnetite.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

**Evidence**: magnetite is a cloud guest and pyrite is bare-metal; magnetite can run tests in containers that share its kernel but cannot boot a virtual machine of its own, and a container cannot observe the kill order, because magnetite's own kernel, not one the test controls, kills a container's processes.

#### Scenario: magnetite gains /dev/kvm, or the kernel's kill order comes to depend on the host

- **WHEN** magnetite comes to expose `/dev/kvm`, or a kernel change makes the choice of victim under memory exhaustion depend on something other than the declared kill preferences that differs between a virtual machine on pyrite and magnetite
- **THEN** this assumption is void, and the `telemetry-store` requirement `The telemetry store stays inside a memory envelope that leaves build capacity to the build service` loses the discharge argument that a kill-order test run on pyrite establishes the order on magnetite

### Requirement: A33 — The fleet's notification service on cinnabar is reachable over ZeroTier and is the single delivery path

It is true of cinnabar, independent of what this fleet builds on magnetite, that it serves the fleet's notification service at `https://ntfy.zt` to members of the fleet's ZeroTier network, and that it is the only path by which a message posted on any host reaches a person.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

**Evidence**: the name resolves through cinnabar's own resolver and caddy serves it only on the mesh addresses, so ZeroTier membership bounds who reaches it, and the notification service's access entries, not this assumption, bound who may publish to the fleet topics; while cinnabar or its notification service is down no alert or failure notice reaches a person, and the watch service's email reports that outage, not its content (CAM-76; ADR-009 Q5); the forced failure delivered at first activation, the weekly test alert and the watch service's email are its monitors.

#### Scenario: Publishing to the notification service requires a credential, or the service becomes unreachable from magnetite

- **WHEN** once the access entries are in force the notification service refuses a publish to a `fleet-*` topic that carries the `alerter` credential, or refuses an anonymous publish to a topic named after a host, or `ntfy.zt` stops resolving or answering from magnetite, or cinnabar's notification service stops running
- **THEN** this assumption is void, and the `telemetry-store` requirement `The telemetry store's own failures reach a person`, the `host-metrics-collection` requirement `A failed collection or store job notifies a person` and every `fleet-alerting` requirement that ends in a person being told lose their discharge until the credential is accepted again or delivery is restored, except `An outage of the alert path reaches the operator by email from outside the fleet`, which does not rest on this assumption and reports the violation

#### Scenario: A second delivery path appears

- **WHEN** the fleet gains a path other than cinnabar's notification service by which an alert or a failure notice reaches a person; the watch service's email is not such a path, because it reports only that the dead-man's pings stopped and carries no alert or failure notice
- **THEN** this assumption no longer describes the fleet, and the `fleet-alerting-interface` trust-boundary statement on an outage of the notification service is revised with it

### Requirement: A37 — ntfy provisions users, access entries and tokens from its declaration, and refuses to start on an undeclared user

It is true of ntfy 2.31.0, independent of what this fleet builds, that it provisions the users, access entries and tokens its configuration declares, deletes at its next start any entry no longer declared, and refuses to start when an access or token entry names an undeclared user or a token is malformed.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

**Scope**: cinnabar runs this ntfy release.

**Evidence**: declarative provisioning arrived in 2.14.0 through `auth-users`, `auth-access` and `auth-tokens`, or `NTFY_AUTH_USERS`, `NTFY_AUTH_ACCESS` and `NTFY_AUTH_TOKENS` (`binwiederhier/ntfy@v2.31.0:cmd/serve.go:61-63`); an entry naming a user missing from `auth-users` stops the server (`cmd/serve.go:714`, `:753`); a token must match `^tk_[-_A-Za-z0-9]{29}$` (`user/util.go:24`); removed entries are deleted at the next start (`docs/config.md:688-689`); these lines were read at the v2.31.0 tag, the source cinnabar's package builds from, on 2026-11-01, and their text is unchanged from 2.28.0, at which this assumption was first read (`logs/s4-evidence/12.4-ntfy-2.31-20261101T183920Z.log`); cinnabar has run 2.31.0 since 2026-10-25T16:09:05Z, its `ntfy serve --help` listed the three flags on 2026-11-01, and ntfy started at 2026-11-01T06:03:17Z under 2.31.0 with its declared access entries `alerter:fleet-*:rw` and `*:fleet-*:ro`; the provisioning check before each deploy and the dead-man's anonymous-publish probe every 5 minutes are its monitors.

#### Scenario: ntfy stops honouring or enforcing its provisioning declaration

- **WHEN** a ntfy release on cinnabar starts with an access or token entry naming an undeclared user, keeps an entry the declaration no longer names, or ignores a declared user, access entry or token
- **THEN** this assumption is void, and the `fleet-alerting` requirement `Only the alerting credential publishes alerts and heartbeats`, the `fleet-alerting-interface` requirement `ntfy grants the fleet topics to alerter through declarative provisioning`, the `telemetry-store` requirement `The telemetry store's own failures reach a person` and the `host-metrics-collection` requirement `A failed collection or store job notifies a person` lose the discharge argument that the declaration is the whole of ntfy's access state and that the provisioning check guards its start

### Requirement: A38 — One ntfy access entry decides a request, a named user's before the anonymous one's

It is true of ntfy 2.31.0, independent of what this fleet builds, that one access entry decides each request: among the entries whose topic pattern matches, a named user's entry outranks the anonymous `*` entry and a longer pattern outranks a shorter one, and with no matching entry the default access applies.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

**Scope**: cinnabar runs this ntfy release.

**Evidence**: the access query orders matching rows `u.user DESC, LENGTH(topic) DESC, write DESC` and takes the first (`binwiederhier/ntfy@v2.31.0:user/manager.go:702-735`, `user/manager_sqlite.go:90-96`), so `alerter:fleet-*:rw` outranks `*:fleet-*:ro`, an anonymous write under `*:fleet-*:ro` is refused with 403, and a topic no entry matches keeps `auth-default-access`; the in-memory access cache keeps the query's order (`user/access_cache.go:55-58`) and is off unless `auth-access-cache` is set, which cinnabar's configuration does not set; these lines were read at the v2.31.0 tag on 2026-11-01, and the query and the cache are unchanged from 2.28.0 (`logs/s4-evidence/12.4-ntfy-2.31-20261101T183920Z.log`); under 2.31.0 the dead-man's anonymous-publish probe was refused with 403 on each of its 1,088 runs from 2026-10-29T00:00Z to 2026-11-01T18:39Z, and it and the acceptance publish to a host-named topic are its monitors.

#### Scenario: ntfy changes how it chooses among access entries

- **WHEN** a ntfy release on cinnabar lets the anonymous entry outrank a named user's, combines several matching entries, or applies something other than the default access to a topic no entry matches
- **THEN** this assumption is void, and the `fleet-alerting` requirement `Only the alerting credential publishes alerts and heartbeats` and the `fleet-alerting-interface` requirement `ntfy grants the fleet topics to alerter through declarative provisioning` lose the discharge argument that `alerter` alone writes the fleet topics while every other topic stays open

### Requirement: A39 — ntfy refuses a request whose token it does not know, even where anonymous access is allowed

It is true of ntfy 2.31.0, independent of what this fleet builds, that a request whose `Authorization` header fails authentication is refused with 401, even on a topic an anonymous client may write.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

**Scope**: cinnabar runs this ntfy release.

**Evidence**: the pinned source refuses a failed `Authorization` header before consulting access (`binwiederhier/ntfy@v2.31.0:server/server_auth.go:45-50`, a file identical to 2.28.0's), so a sender may carry the token only once cinnabar has provisioned it, which is why the cutover provisions the user and token before any sender uses them; nothing monitors it at runtime, and a ntfy upgrade on cinnabar is the event at which it is read again; the upgrade to 2.31.0 reached cinnabar on 2026-10-25 through a nixpkgs update, and this reading followed on 2026-11-01 (`logs/s4-evidence/12.4-ntfy-2.31-20261101T183920Z.log`).

#### Scenario: ntfy starts treating an unknown token as anonymous

- **WHEN** a ntfy release on cinnabar accepts a request carrying an unknown token where anonymous access is allowed, or refuses an unknown token with something other than 401
- **THEN** this assumption no longer describes ntfy, and the `fleet-alerting-interface` requirement `The alerter token travels only as a file` loses the reason its senders must not carry the token before cinnabar provisions it; the requirement still holds, but its ordering constraint becomes unnecessary

### Requirement: A40 — ntfy rate-limits a client by its address masked to a prefix, taken from a trusted proxy's forwarding header

It is true of ntfy 2.31.0, independent of what this fleet builds, that it rate-limits a client without a tier by its address, masked for IPv6 to `visitor-prefix-bits-ipv6` bits, 64 by default, and takes that address from `X-Forwarded-For` only with `behind-proxy` set and the peer in `proxy-trusted-hosts`.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

**Scope**: cinnabar runs this ntfy release.

**Evidence**: a visitor is keyed by user only when the user has a tier and otherwise by masked address (`binwiederhier/ntfy@v2.31.0:server/visitor.go:592-602`); without `behind-proxy` the address is the TCP peer (`server/util.go:84-92`); the default budget is a burst of 60 requests refilled at one per 5 s (`docs/config.md:1905-1910`); these lines were read at the v2.31.0 tag on 2026-11-01, and `visitorID`, `extractIPAddress` and the rate-limit paragraph are unchanged from 2.28.0 (`logs/s4-evidence/12.4-ntfy-2.31-20261101T183920Z.log`); every ZeroTier member lies in `fddb:4344:343b:14b9::/64`, so at the default prefix the whole mesh is one visitor; the deployed 2.31.0 binary's `ntfy serve --help` listed all three settings on 2026-11-01, the prefix defaulting to 64; the two-client visitor observation at the cutover's first cinnabar deploy, made under 2.28.0 and not repeated under 2.31.0, is its monitor.

#### Scenario: ntfy changes how it identifies a rate-limited client

- **WHEN** a ntfy release on cinnabar keys a client without a tier by something other than its masked address, ignores `visitor-prefix-bits-ipv6`, or reads `X-Forwarded-For` from an untrusted peer or not at all
- **THEN** this assumption is void, and the `fleet-alerting` requirement `Each known failure class on a host reaches a person as an alert` and the `fleet-alerting-interface` requirement `ntfy counts each mesh client as its own visitor` lose the discharge argument that another client's burst cannot spend the evaluator's publishing budget

### Requirement: A41 — caddy reaches ntfy from ::1 and forwards the mesh client's address

It is true of caddy as cinnabar runs it, independent of what this fleet builds, that its reverse proxy for `ntfy.zt` connects to ntfy at `[::1]:2586` from `::1` and sets `X-Forwarded-For` to the address of the mesh client that connected to it.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

**Evidence**: cinnabar's caddy serves `ntfy.zt` with `reverse_proxy [::1]:2586` (`modules/machines/nixos/cinnabar/caddy.nix:29-34`), so its upstream connection leaves from loopback, and caddy's `reverse_proxy` sets `X-Forwarded-For` to the client address by default; neither fact has yet been observed on cinnabar, and the two-client visitor observation at the cutover's first cinnabar deploy is its monitor.

#### Scenario: caddy's upstream source or forwarding header changes

- **WHEN** caddy on cinnabar connects to ntfy from an address other than `::1`, stops setting `X-Forwarded-For`, or sets it to something other than the connecting mesh client's address
- **THEN** this assumption is void, and the `fleet-alerting` requirement `Each known failure class on a host reaches a person as an alert` and the `fleet-alerting-interface` requirement `ntfy counts each mesh client as its own visitor` lose the discharge argument that ntfy sees each mesh client's own address

### Requirement: A42 — ntfy keeps a topic's messages for the cache duration it is given and returns a recent window to a poll

It is true of ntfy 2.31.0, independent of what this fleet builds, that it keeps each published message for the `cache-duration` it is given, in a cache that survives a restart, and answers `GET /<topic>/json?poll=1&since=10m` with that topic's cached messages of the last 10 minutes.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

**Scope**: cinnabar runs this ntfy release and sets its `cache-duration` to 168 hours.

**Evidence**: cinnabar's running `ntfy serve` is the `ntfy-sh-2.31.0` store path, observed on 2026-11-01; `cache-duration` defaults to 12h (`binwiederhier/ntfy` `docs/config.md:503`, `:2387`, read on `main` rather than the 2.31.0 tag), `modules/machines/nixos/cinnabar/ntfy.nix` sets it to `168h` by the operator's decision of 2026-11-01 (charter v24), and the NixOS module sets a persistent `cache-file`; a poll with `since=<duration>` returns the cached messages of that window (`docs/subscribe/api.md:239-261`); 2.29.0, older than cinnabar's 2.31.0, fixed `poll=1` missing messages for up to 40 s under bursts, and without that fix one heartbeat a minute would still leave the 10-minute window full; the dead-man's own `AlertEvaluatorSilent`, which a cache that stopped answering would raise falsely, and R9.3's acceptance step of stopping and restarting the evaluator are its monitors.

#### Scenario: ntfy stops returning recent messages to a poll

- **WHEN** ntfy on cinnabar keeps messages for less than 10 minutes, loses its cache on restart and is polled before a new heartbeat arrives, or answers `poll=1&since=10m` without the messages of that window
- **THEN** this assumption is void, and the `fleet-alerting` requirement `A silent evaluator is reported from another host` and the `fleet-alerting-interface` requirement `The dead-man on cinnabar polls the heartbeat topic after an anonymous-publish probe` lose the discharge argument that an empty poll means no heartbeat was published

### Requirement: A34 — Git runs repository-local programs as the invoking account, and refuses foreign-owned repositories unless trusted

It is true of git as this fleet runs it, independent of what this fleet builds, that a repository-local setting such as `core.fsmonitor`, `core.hooksPath`, `core.pager`, `core.sshCommand`, `diff.external`, or a filter or textconv driver names a program that git runs as the account that invoked git in that repository, that such a setting outranks the same key in that account's own global configuration, and that git refuses to read the configuration of a repository owned by a different account unless a `safe.directory` entry in protected configuration admits it, where `*` admits every repository and a value ending in `/*` admits every repository beneath that directory.
A prompt that shows a repository's status invokes git whenever an account enters that repository, so a repository-local setting takes effect on entry rather than only on an explicit git command.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

#### Scenario: Git stops running repository-local programs or stops refusing foreign-owned repositories

- **WHEN** a git release ships that no longer runs programs named by repository-local settings as the invoking account, lets an account's global configuration override them, or reads a foreign-owned repository's configuration without a matching `safe.directory` entry
- **THEN** this assumption is void, and the `shared-reference-tree` requirement `Only the writer changes the reference tree` loses the discharge argument that a single writer is what keeps one account from running code as another, and the `shared-reference-tree-interface` requirement `Readers trust the writer's tree and nothing broader` loses its reason for existing in its stated form

### Requirement: A35 — ghq resolves its root from the environment, then git configuration, then the home directory, through symlinks

It is true of ghq at the release this fleet pins, independent of what this fleet builds, that a nonempty `GHQ_ROOT` environment variable is its sole root, that otherwise every `ghq.root` value returned by `git config --get-all` is a root with the last one primary, that otherwise its root is `$HOME/ghq`, that a `ghq.<url>.root` value selects a root for matching URLs, and that every root is resolved through symbolic links before use.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

#### Scenario: ghq changes its root resolution

- **WHEN** a ghq release changes the precedence among `GHQ_ROOT`, `ghq.root` and `$HOME/ghq`, stops honoring `ghq.root` from global git configuration, or stops resolving symbolic links in a root
- **THEN** this assumption is void, and the `shared-reference-tree` requirement `Every participating account reads one reference tree per host` and the `shared-reference-tree-interface` requirement `Each participating account resolves the shared root` lose the discharge argument that a git-configured root reaches every process an account starts

### Requirement: A36 — A host's administrator can act as any account on that host

It is true of the hosts this fleet runs, independent of what this fleet builds, that an account in a host's administrator group (`wheel` on NixOS, `admin` on darwin) can run any program as any other account on that host, including the writer and every participating account.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

#### Scenario: Administrators lose the authority to act as other accounts

- **WHEN** a sharing host's administrator group no longer confers the authority to run programs as other accounts, for example because its sudo rule is removed or narrowed
- **THEN** this assumption is void, and the `shared-reference-tree` requirement `Moving per-account copies into the reference tree loses nothing and is reversible` loses the discharge argument that an administrator's per-account copies may enter the reference tree unaltered

### Requirement: A43 — nixbot's migrations create the build and attribute columns the dev-loop copy reads, and finish times are transaction start times

It is true of nixbot at `Mic92/nixbot@d020013fa`, independent of what this fleet builds, that its migrations create the columns the dev-loop queries read, that a restart overwrites an attribute's finish time, which is its transaction's start time, and that rows are kept 90 days.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

**Evidence**: magnetite's deployed migrations `0001_initial.sql` to `0037_effect_when_changed.sql` are byte-identical to `b1f699803`'s, and `schema_migrations` records versions 1 to 37 with matching checksums (`logs/s2/grounding.md` §1.3); `d020013fa`, which PR #3536 pinned on 2026-10-21, adds no migration and changes no file under `nixbot/nixbot/migrations/` or `db_gen/` (`git diff --stat b1f699803 d020013fa`); finish times are written as `now()` (`nixbot/nixbot/db_gen/builds.py:257`, `:303`, `:352`, `:417`, `:436`) and reset to null on restart (`db_gen/events.py:97`); the prune is `retention_days`, 90 by default (`nixbot/nixbot/config.py:427-428`, `db_gen/maintenance.py:232-238`); the `devloop-queries` check at each input bump and `devloop-pg-grants`'s wait for its columns at each nixbot start are its monitors.

#### Scenario: A nixbot input bump changes the schema the copy reads

- **WHEN** a nixbot revision renames, drops or retypes a column the dev-loop queries or the reconcile read, drops the `(build_id, attr)` uniqueness, sets finish times from something other than the recording transaction, or changes its retention below the reconcile's window
- **THEN** this assumption is void, and the `devloop-collection` requirements `Every dev-loop event is recorded once and kept for a year`, `A gap in the dev-loop history reaches a person within a day` and `The past week of the dev loop can be asked about` lose the discharge argument that the export queries and the reconcile read the rows nixbot keeps

### Requirement: A44 — gitea-mq announces each batch transition in one of five exact journal messages

It is true of gitea-mq at `Mic92/gitea-mq@02264515b`, independent of what this fleet builds, that it journals each batch transition as one line whose `msg` is one of five exact values with fixed keys, with one `batch formed` and one `batch done` per batch number.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

**Evidence**: the five messages and their keys are `batch formed` (`batch`, `branch`, `members`), `batch built` (`batch`, `build`, `sha`, `current`, `pending`), `batch landed` (`batch`, `sha`, `prs`), `batch bisecting` (`batch`, `build`, `failed_check`, `left`, `right`) and `batch done` (`batch`, `landed`, `ejected`, `builds`, `flaky`), written by slog's text handler to standard error (`internal/batch/batch.go:143`, `:228`, `:328`, `:391`, `:568`; `cmd/gitea-mq/main.go:52`); every one of the last 7 days' batch lines and the 9 retained `batch bisecting` lines carried exactly those keys, and `batch formed` and `batch done` occurred once per batch in the retained journal (`logs/s2/grounding.md` §2.1-§2.3); the four further messages beginning `batch ` at the pin do not equal any of the five; the reconcile's daily liveness comparison against nixbot's batch-branch builds is its monitor.

#### Scenario: gitea-mq renames a batch message or changes its keys

- **WHEN** a gitea-mq revision renames one of the five messages, drops or renames a key the dev-loop copy keeps, writes batch transitions elsewhere than its journal, or reuses a batch number
- **THEN** this assumption is void, and the `devloop-collection` requirements `Every dev-loop event is recorded once and kept for a year` and `The past week of the dev loop can be asked about` lose the discharge argument for batch events and formation-to-land, until the parser and the reconcile are revised

### Requirement: A45 — PostgreSQL on magnetite admits a local role named after the connecting system user without a password

It is true of PostgreSQL 16 as magnetite runs it, independent of what this fleet builds for the dev-loop copy, that a connection over the local socket is authenticated by peer, admitting the role whose name equals the connecting process's system user name and no other, with no password.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

**Evidence**: `pg_hba_file_rules` on magnetite lists `local all all peer` after the `niks3` and `postgres` peer lines, and nixbot connects as `nixbot@/nixbot?host=/run/postgresql` (`logs/s2/grounding.md` §1.1); nixpkgs' module renders that default (`NixOS/nixpkgs@ac1faec44836:nixos/modules/services/databases/postgresql.nix:693`); `modules/nixos/gitea-mq.nix` relies on the same rule; the collector's first query after deploy and the reconcile's first run are its monitors.

#### Scenario: Local connections stop being peer-authenticated

- **WHEN** magnetite's PostgreSQL configuration requires a password on the local socket, maps system users to other role names, or admits a role whose name differs from the connecting user
- **THEN** this assumption is void, and the `devloop-collection` requirement `The build service's records are read without being changed and without a stored credential` loses the discharge argument that the readers hold no credential and act only as their own roles

### Requirement: A46 — GreptimeDB 1.2.1 keeps one row per key and time in a pre-created non-append table

It is true of GreptimeDB 1.2.1, independent of what this fleet builds, that a pre-created non-append table keeps one row per key and time, the last written, for OTLP logs through a pipeline, and that `auto_create_table=false` refuses a write to a missing table.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

**Evidence**: a spike on magnetite with the deployed `greptimedb-bin` 1.2.1 and `otelcol-contrib` 0.155.0 wrote the same three rows three and four times through SQL and through OTLP with a pipeline, before and after flush and compaction, and kept three rows in every pre-created non-append table and nine to twelve in every append or write-created table; an extra pipeline field added a column; a missing table with the hint answered 400 (`logs/s2/spike-dedup.md`); the reconcile's daily comparison of stored keys with the source's, which fails on an unexplained extra row, is its monitor.

#### Scenario: A store upgrade changes deduplication or table creation

- **WHEN** a GreptimeDB release keeps more than one row per key and time in a non-append table, makes OTLP logs writes ignore a pre-created table's mode, or creates a missing table despite `auto_create_table=false`
- **THEN** this assumption is void, and the `devloop-collection` requirement `Every dev-loop event is recorded once and kept for a year` loses the discharge argument that re-read rows are stored once

### Requirement: A47 — The collector's sqlquery receiver resumes logs queries from the last row's tracking value

It is true of `otelcol-contrib` 0.155.0, independent of what this fleet builds, that its Development-stability `sqlquery` logs receiver resumes from the last row's tracking value, persisted across restarts, as its `journald` and `file_log` receivers persist their positions.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

**Evidence**: the receiver's documentation at the pin states the body column, the parameterized tracking query and the storage property (`open-telemetry/opentelemetry-collector-contrib@aaf5045a2:receiver/sqlqueryreceiver/README.md:79-83`, `:158`, `:166-173`), and `otelcol-contrib components` on magnetite reports `sqlquery` logs at Development and names the file receiver `file_log` (`logs/s2/grounding.md` §4.2); the Development rating means the behaviour can change without a deprecation period; the on-demand container test at each collector bump and the reconcile's daily comparison are its monitors.

#### Scenario: A collector release changes how logs queries resume

- **WHEN** a collector release changes which row supplies the tracking value, stops binding it to the first parameter, stops persisting it, or stops persisting a journal or file read position
- **THEN** this assumption is void, and the `devloop-collection` requirement `Every dev-loop event is recorded once and kept for a year` loses the discharge argument that each source row is read at least once and no source is re-read from its beginning after a restart

### Requirement: A48 — magnetite's journal keeps gitea-mq's lines for longer than the reconcile's window

It is true of magnetite's journal, independent of what this fleet builds for the dev-loop copy, that it keeps gitea-mq's lines for at least two days after they are written.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

**Evidence**: on 2026-10-21 the journal held gitea-mq lines from 2026-09-16 onwards in 1.9 GB, with no `SystemMaxUse` or `MaxRetentionSec` set (`logs/s2/grounding.md` §2.1); the reconcile, which counts the previous day's lines, fails if they are gone.

#### Scenario: The journal stops holding the previous day

- **WHEN** a journal size or retention limit, or a rotation, removes gitea-mq lines less than two days old
- **THEN** this assumption is void, and the `devloop-collection` requirement `A gap in the dev-loop history reaches a person within a day` loses the discharge argument that the reconcile can count the source side of batch events

### Requirement: A49 — NixOS and nix-darwin run activation snippets before the current system is relinked

It is true of NixOS and nix-darwin as pinned, independent of what this fleet builds, that each activation, including a NixOS boot, runs activation snippets with `$systemConfig` set before relinking `/run/current-system`, which then names the previous system or nothing.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

**Evidence**: `NixOS/nixpkgs@ac1faec44836:nixos/modules/system/activation/activation-script.nix:55`, `:79`, and `nix-darwin/nix-darwin@4cff07de:modules/system/activation-scripts.nix:102`, `:140`, `:146` (ADR-005 Context); the on-demand container test's switch case and the reconcile's comparison of magnetite's latest record with its current system are its monitors.

#### Scenario: Activation relinks before the snippets run, or skips them

- **WHEN** a NixOS or nix-darwin release relinks `/run/current-system` before running activation snippets, stops exporting `$systemConfig` to them, or activates a system without running them
- **THEN** this assumption is void, and the `devloop-collection` requirement `A deploy can be attributed to the commits that built it` loses the discharge argument that each deploy record names the activated and the replaced closure

### Requirement: A50 — electrum, galena and scheelite exist only while provisioned on demand

It is true of the fleet's cloud hosts electrum, galena and scheelite, independent of what their configurations hold, that each exists only while the operator provisions it on demand and is destroyed afterwards, so most of the time it is configured but runs nowhere.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

**Evidence**: the terranix machine tables set `enabled = false` for electrum (`modules/terranix/hetzner.nix:18`) and for galena and scheelite (`modules/terranix/gcp.nix:32`, `:40`), while cinnabar and magnetite are `enabled = true`; ADR-009's Context records the same split, and their absence from the `fleet` database's `count by (host_name) (system_memory_usage_bytes)` on 2026-10-27 is its monitor.

#### Scenario: One of them is provisioned to run permanently

- **WHEN** electrum, galena or scheelite is set to `enabled = true` in its terranix table, or runs for more than a week
- **THEN** this assumption is void for that host, and the `fleet-alerting` requirement `A missing signal is itself reported` and the `host-metrics-collection` requirement `Each agent host contributes its own signals to the telemetry store` lose the argument that its silence is normal and its signals unobserved, until it is added to the always-on hosts

### Requirement: A51 — pyrite's NVMe controller answers the SMART health log at the pinned smartmontools

It is true of pyrite's `APPLE SSD AP0512J` controller at firmware `16.14.01`, independent of what this fleet builds, that it answers smartmontools 7.5's NVMe health log, with its critical warning, spare, wear, media errors and temperature, to a reader allowed to open its controller device.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

**Evidence**: `smartctl -j -H -A /dev/nvme0` with the store's smartmontools 7.5 exited 0 as root on pyrite on 2026-10-27, reporting `Critical Warning 0x00`, `Available Spare 90%`, `Available Spare Threshold 2%`, `Percentage Used 11%`, `Media and Data Integrity Errors 0` and `Temperature 32 Celsius` (`logs/s4/brainstorm-prep.md` §2); the controller rejects the Error Information log page with `Invalid Log Page (0x109)`, which smartctl_exporter 0.15.0 requests with `--log=error` and on which it dropped the device (`logs/s4-evidence/5.3-smart-20261101T060029Z.log`), so the exporter reads the health log through #3668's `--smartctl.path` wrapper, which removes that one argument; through it the store held pyrite's SMART samples every minute from 2026-11-01T06:28:38Z to 17:32:38Z (`logs/s4-evidence/5.7-pyrite-replay-20261101T173317Z.log`); the exporter's read and `RuleSignalMissing` on `smartctl_device_critical_warning_total` are its monitors.

#### Scenario: The controller stops answering the health log

- **WHEN** a firmware update or a smartmontools bump leaves the store without pyrite's `smartctl_device_critical_warning_total` while pyrite reports its memory signal
- **THEN** this assumption is void, and the `host-metrics-collection` requirement `Each agent host contributes its own signals to the telemetry store` and the `fleet-alerting` requirement `Each known failure class on a host reaches a person as an alert` lose the discharge argument for pyrite's disk health, which `RuleSignalMissing` reports within 30 minutes

### Requirement: A52 — The collector answers back-pressure with a retryable refusal and keeps its persistent queue across an outage and a restart

It is true of `otelcol-contrib` 0.155.0, independent of what this fleet builds, that a receiver whose queue is full or whose memory limiter refuses answers HTTP 503, which its exporter retries, and that a `file_storage` queue keeps its items across an outage of the receiver and a restart of its collector.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

**Evidence**: on magnetite on 2026-10-28 a spike ingress with a two-request queue toward an absent store, and then with a refusing limiter, answered `503` with `{"code":14,...}`, the agent logged `Will retry`, its queue grew from 28 to 59 requests across an outage and its own restart, and every one of the 783 points it scraped arrived once the ingress recovered, while the ingress counted the same points as refused and enqueue-failed (`logs/s4/grounding.md` §2); `vmTests.x86_64-linux.fleet-ingress`'s back-pressure case, run before any collector bump merges, is its monitor.

#### Scenario: A collector bump changes the refusal or the queue

- **WHEN** a collector version answers a full queue or a refusing limiter with a status its exporter treats as permanent, or loses persistent-queue items across a restart
- **THEN** this assumption is void, and the `host-metrics-collection` requirement `Collection survives a telemetry store restart without losing the queued interval` and the `fleet-ingress-interface` requirement `otel-envelope regulates each agent from its own collector` lose the argument that the ingress's refusals are back-pressure rather than loss

### Requirement: A53 — healthchecks.io counts a ping by its URL and emails when pings stop for longer than a check's period and grace

It is true of healthchecks.io, independent of what this fleet builds, that a ping to `https://hc-ping.com/<uuid>` is answered `OK` only when that check exists and is not rate-limited, and that a check left without a ping for its period plus grace is reported by email, as is its next ping.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

**Evidence**: the Pinging API documentation (https://healthchecks.io/docs/http_api/, read on 2026-11-01) states that the UUID is assigned by the service and cannot be chosen, that an unknown check is answered `200` with `OK (not found)` and a rate-limited ping `200` with `OK (rate limited)`, and that more than 5 pings a minute to one check may be dropped; the free tier includes email (https://healthchecks.io/pricing/); the ping step's `OK` check at every run, and the acceptance stop of the notification service, which must produce the down and up emails, are its monitors.

#### Scenario: The service changes how it answers or when it emails

- **WHEN** a ping to an unknown or a rate-limited check is answered with exactly `OK`, the ping URL's form changes, the email integration leaves the free tier, or a check left without pings for its period plus grace produces no email
- **THEN** this assumption is void, and the `fleet-alerting` requirement `An outage of the alert path reaches the operator by email from outside the fleet` and the `fleet-alerting-interface` requirement `The dead-man pings the watch service only after a passing run` lose the discharge argument that a missing ping becomes an email and an accepted ping is counted

### Requirement: A54 — healthchecks.io runs outside the fleet, on Hetzner in Germany

It is true of healthchecks.io, independent of what this fleet builds, that it runs on no host of the fleet and depends on none of the fleet's services, and that its hosting provider is Hetzner with servers in Germany, a region that may or may not be `fsn1`, where cinnabar and magnetite run.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

**Evidence**: the service's privacy page names Hetzner as its host (https://healthchecks.io/privacy/) and its comparison page places its servers in Germany (https://healthchecks.io/docs/healthchecks_sentry_comparison/), both read on 2026-11-01; cinnabar and magnetite are in `fsn1` (`modules/terranix/hetzner.nix`); the operator accepted on 2026-11-01 that an outage of that region may silence the service together with the hosts it watches.

#### Scenario: The service and the fleet fail together

- **WHEN** an outage takes down healthchecks.io at the same time as cinnabar, or the service moves onto infrastructure the fleet depends on
- **THEN** this assumption is void for that outage, the `fleet-alerting` requirement `An outage of the alert path reaches the operator by email from outside the fleet` loses its discharge for its duration, and the weekly test alert remains the only report

### Requirement: A55 — The operator's mailbox is reached without the fleet

It is true of the operator's mailbox, independent of what this fleet builds, that its mail provider receives and delivers mail from healthchecks.io without passing through any host or service of the fleet, and that the operator reads it on a device that does not depend on the fleet's ZeroTier network.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

**Evidence**: no host of the fleet runs a mail service, and the address set in the watch service's email integration is chosen at the check's creation to be hosted off the fleet; the acceptance down and up emails, read on the operator's device, are its monitors.

#### Scenario: Mail comes to depend on the fleet

- **WHEN** the address the watch service emails is moved to a mail service hosted on the fleet, or the operator reads it only through the fleet's network, or mail from healthchecks.io stops being delivered
- **THEN** this assumption is void, and the `fleet-alerting` requirement `An outage of the alert path reaches the operator by email from outside the fleet` loses the discharge argument that the email reaches the operator when the fleet cannot

### Requirement: A56 — Kanidm refuses an authorization whose scopes no group of the person maps

It is true of Kanidm 1.11.2, independent of what this fleet builds, that when a person asks an OAuth2 client for scopes outside the union of the scope maps of that person's groups, Kanidm answers Access Denied and issues no code.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

**Evidence**: `kanidm/kanidm@v1.11.2:server/lib/src/idm/oauth2.rs:3473-3502`, called at `:2517-2519`; the same scope maps, with `displayName` and one `originLanding`, put the client's tile in a member's apps portal (`server/lib/src/idm/applinks.rs:6-69`); omnigent's and matrix's clients gate their groups this way (`modules/nixos/kanidm.nix:228-277`); the operator's recorded refusal of `cameron` before he joins `perses_users` is its monitor at deployment.

#### Scenario: Kanidm admits a person outside the scope maps

- **WHEN** a Kanidm upgrade issues a code to a person none of whose groups maps a requested scope, or the operator's refusal test is admitted
- **THEN** this assumption is void, and the `fleet-dashboard` requirement `A person outside the dashboard group is refused` loses its discharge until the dashboard service checks group membership itself

### Requirement: A57 — Dashboard-group membership is kept in the running identity provider

It is true of this fleet, independent of its configuration, that membership of `perses_users` is set by the operator in the running Kanidm with `kanidm group add-members` and `remove-members`, and that provisioning declares the group with no members and does not overwrite them.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

**Evidence**: the repository provisions no person and declares each `*_users` group as a stub with `overwriteMembers = false` (`modules/nixos/kanidm.nix:196-226`); the runbook adds members by hand and records that a non-member sees Kanidm's Access Denied (`packages/docs/src/content/docs/development/operations/identity/kanidm.md:49`, `:63`).

#### Scenario: Membership becomes declarative

- **WHEN** the repository declares members of `perses_users`, or provisioning overwrites them
- **THEN** this assumption is void, and the `fleet-dashboard` requirements `A person outside the dashboard group is refused` and `A person removed from the dashboard group loses access within 8 hours` must be restated over the declared list

### Requirement: A58 — Perses 0.55.1 removes its write routes in read-only mode, proxies with the stored credential and fixed headers, and refreshes a session without depending on the identity provider's answer

It is true of Perses 0.55.1, independent of what this fleet builds, that read-only mode removes writes and sign-up, its proxy authenticates from a secret file, fixes configured headers, drops unlisted ones, refuses unmatched paths, provisioning never deletes, and a refresh ignores the identity provider's answer.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

**Evidence**: read at v0.55.0 (`bfaf3ce2`): `perses/perses@v0.55.0:internal/api/core/server.go:63-93`, `internal/api/impl/v1/user/endpoint.go`, `internal/api/impl/proxy/http/http.go:157-306`, `internal/api/provisioning/service.go:43-120`, `internal/api/crypto/jwt.go:102-110` and `internal/api/impl/auth/auth.go:167-207`, where a refresh issues an access token valid for `access_token_ttl` from the refresh and returns the same refresh token, and calls Kanidm's token endpoint when an OIDC refresh cookie exists but ignores the answer, on failure only clearing the OIDC cookies; `perses/spec@v0.3.0-rc.1:go/datasource/proxy/http/http.go:89-93` for `allowHeaders`; the plan review's stub-upstream probe at 0.55.0 (`logs/cam73-evidence/1.1-runtime-probe-20261104T234415Z.log`), showing a caller's `x-greptime-auth` passed through a datasource without `allowHeaders` and dropped by one with it; 0.55.1 is a patch release, so Task 2's first step re-runs that probe at 0.55.1 before any code lands, and `vmTests.x86_64-linux.perses-greptimedb` is the monitor at 0.55.1 and at every upgrade; at 0.55.1 on magnetite on 2026-11-26, Kanidm refused all but the first of a burst of OIDC token refreshes as reuse of one refresh token, while Perses answered each of its own refreshes with 200 (`internal/api/impl/auth/oidc.go:545-562`).

#### Scenario: A Perses upgrade changes one of these behaviours

- **WHEN** the container runtime test or the probe finds a write route answering in read-only mode, a configured header passed from the caller, a caller header outside `allowHeaders` forwarded, an unmatched path forwarded, a planted resource kept after a restart with the wipe, or a session that outlives `refresh_token_ttl` plus `access_token_ttl`
- **THEN** this assumption is void for that version, and the `fleet-dashboard` requirements resting on it lose their discharge until the configuration or the assumption is restated

### Requirement: A59 — GreptimeDB 1.2.1 reads x-greptime-auth before Authorization

It is true of GreptimeDB 1.2.1, independent of what this fleet builds, that its HTTP authentication reads the `x-greptime-auth` header before `Authorization`, and that a present but unparsable value fails rather than falling back.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

**Evidence**: `GreptimeTeam/greptimedb@179ff8e50:src/servers/src/http/authorize.rs:310-319`; the container runtime test's bypass negative control, through a datasource without `allowHeaders`, is its monitor.

#### Scenario: The store stops preferring the header

- **WHEN** a store upgrade reads `Authorization` first or ignores `x-greptime-auth`
- **THEN** this assumption is void, and neither the datasources' header allow-lists nor the strip in front of the dashboard service is then what keeps a person's credential away from the store; the `fleet-dashboard` requirement `No store credential reaches a person, and the dashboard service only reads` keeps its discharge through the proxy's own authorization only if the bypass control then shows the proxy's identity winning

### Requirement: A60 — magnetite is reachable on public TCP port 80 for HTTP-01

It is true of magnetite, independent of this change, that its public address accepts TCP port 80 from the certificate authority, so nginx's ACME HTTP-01 challenge for a name pointing at it succeeds.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

**Evidence**: magnetite opens TCP 80 and 443 publicly and `security.acme.defaults.dnsProvider` evaluates to `null`, and the existing `accounts.`, `omni.` and `auth.` names hold certificates issued this way (`modules/terranix/cloudflare.nix:177-216`).

#### Scenario: HTTP-01 stops reaching magnetite

- **WHEN** a firewall or proxy change blocks port 80, or issuance for a magnetite name fails
- **THEN** this assumption is void, and the `fleet-dashboard-interface` requirement `The dashboard hostname resolves to magnetite` no longer yields a certificate a browser accepts until DNS-01 or another route is configured

### Requirement: A67 — Helium identifies an unpacked extension by the resolved path of its folder

It is true of Helium, the Chromium-based browser this fleet installs on its darwin hosts, at release 0.20.3.1 where it was observed, independent of what this fleet builds, that a browser extension loaded unpacked is recorded under the fully resolved path of the folder it was loaded from, symbolic links followed, and that when its manifest carries no `key` its extension identity is derived from that recorded path, so one folder path keeps one extension identity however the folder's contents change, and a symbolic link whose target changes yields a new extension identity.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

**Evidence**: on stibnite, loading a symbolic link to a store path unpacked made Helium record the store path, not the link, and assign the extension identity derived from the store path; Chromium derives an unpacked extension's identity from a hash of its absolute path when the manifest has no `key`.

#### Scenario: Helium stops identifying an unpacked extension by its resolved folder path

- **WHEN** a Helium release records an unpacked extension under the path as given rather than resolved, or derives its extension identity from anything other than that path when the manifest has no `key`
- **THEN** this assumption is void, and the `browser-relay-delivery` requirements `Each browser profile loads the relay extension once` and `The loaded relay extension follows the agent release without being reloaded by hand` lose the discharge argument that a fixed extension folder keeps one extension identity across agent releases

### Requirement: A68 — omp's relay refreshes only its own extension folder, only toward a newer release, and then reloads the extension

It is true of omp at the release this fleet deploys, 18.16.0 when this was recorded, independent of what this fleet builds, that when a relay extension reporting an older release than the relay's own is connected to omp's relay and no client is using it, the relay rewrites its extension folder, but only if the extension identity derived from that folder's resolved path equals the connected extension's identity and the folder does not already hold a newer release than the relay's own, deferring the update while a client or an attached tab is using the extension; that the rewrite leaves files whose content is already identical untouched; that after the rewrite the relay tells the extension to reload; that the extension reloads itself on that message; and that no setting disables this.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

**Evidence**: omp source at `github.com/can1357/oh-my-pi` (`v18.16.0-620-gb7221d9948`): `packages/coding-agent/src/tools/browser/relay/server.ts:49-62` (identity and folder-version tests before `writeRelayExtension`), `extension-files.ts:50-53` (identical files skipped), `bridge.ts:786-823` (update only for an outdated extension with no client or attached tab, deferred otherwise) and `bridge.ts:816` (reload message), extension `background.ts:283-285` (reload on that message).

#### Scenario: omp's relay stops refreshing or reloading the loaded extension

- **WHEN** an omp release stops rewriting the extension folder for a connected extension of an older release, changes the identity test so the folder a person loaded no longer matches, or stops sending or obeying the reload
- **THEN** this assumption is void, and the `browser-relay-delivery` requirement `The loaded relay extension follows the agent release without being reloaded by hand` loses its discharge, leaving each browser profile on the older relay extension until the person reloads it

### Requirement: A69 — omp's default relay extension folder is `~/.omp/browser-relay/extension` while no XDG data folder or profile for omp exists

It is true of omp at the release this fleet deploys, independent of what this fleet builds, that its relay extension folder is `<getBrowserRelayDir()>/extension` with `getBrowserRelayDir()` resolving `dirs.rootSubdir("browser-relay", "data")`, which for an account whose `$XDG_DATA_HOME/omp` does not exist and which runs omp under no profile is `~/.omp/browser-relay/extension`.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

**Evidence**: `packages/utils/src/dirs.ts:450` and `:811-812` and `packages/coding-agent/src/tools/browser/relay/extension-files.ts:31` at the same revision; on stibnite for `crs58`, `$XDG_DATA_HOME/omp` did not exist and `~/.omp` was a real directory when this was recorded.

#### Scenario: omp's relay extension folder moves

- **WHEN** an account's `$XDG_DATA_HOME/omp` comes to exist, omp runs under a profile, or an omp release changes where `getBrowserRelayDir()` or the `extension` subfolder resolves
- **THEN** this assumption is void, and the `browser-relay-delivery` requirements `The relay extension is present for every account that runs the agent on a macOS host` and `The loaded relay extension follows the agent release without being reloaded by hand` lose the discharge argument that the folder the fleet fills and a browser profile loads is the folder omp's relay writes

### Requirement: A61 — launchd misses a StartInterval firing during sleep and coalesces missed StartCalendarInterval firings into one run at wake

It is true of launchd on macOS 26.7.1, independent of what this fleet builds, that a `StartInterval` firing due during sleep is skipped, and that `StartCalendarInterval` firings missed during sleep become one run at wake, with no time-zone field.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

**Evidence**: `launchd.plist(5)` on stibnite at macOS 26.7.1, read on 2026-11-05, states at lines 441-445 that a `StartInterval` firing due while the system is asleep "will be missed due to shortcomings in kqueue(3)", and at lines 455-458 that, unlike cron, launchd starts a `StartCalendarInterval` job at the next wake and coalesces several missed intervals into one event (line numbers of the roff source `/usr/share/man/man5/launchd.plist.5`); its calendar fields are Minute, Hour, Day, Weekday and Month with no zone key, and the manual says nothing of clock or zone changes; stibnite's two calendar jobs, `harmonia-gc` daily at 03:15 and `nix-cleanup-gcroots` on Sunday at 03:30 in `America/New_York`, fall in neither the repeated nor the skipped hour of a daylight-saving change; a macOS major-version upgrade on stibnite is the event at which this manual is read again, and the absence of any `otel-envelope` run in stibnite's logs between a recorded sleep and its wake is its monitor.

#### Scenario: launchd changes how it treats sleep

- **WHEN** a macOS release starts a `StartInterval` job for intervals that fell due during sleep, starts a `StartCalendarInterval` job more than once at wake for coalesced firings or not at all, or adds a time zone to the calendar
- **THEN** this assumption is void, and the `fleet-ingress-interface` requirement `No darwin collection job runs on a calendar schedule`, the `fleet-alerting` requirement `An unreachable telemetry store or a silent host freezes alerts` and the `fleet-alerting-interface` requirement `Store errors and silent hosts freeze instance state` lose the argument that a sleeping darwin host runs no collection job and that its existing calendar jobs run once per due time

### Requirement: A62 — launchctl print reports a system job's state, runs and last exit code as unversioned text, and omits the exit code for some killed jobs

It is true of `launchctl` on macOS 26.7.1, independent of what this fleet builds, that `launchctl print system/<label>` prints a job's `state`, `runs` and `last exit code` as unversioned text, `Could not find service` when not loaded, and for some killed jobs no exit code.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

**Evidence**: on stibnite on 2026-11-05, `launchctl print system/org.nixos.nix-daemon` printed `state = running`, `runs = 3`, `pid` and `last exit code = 0`, `launchctl print system/org.nixos.nix-cleanup-gcroots` printed `state = not running` and its calendar, and a label that is not loaded printed `Could not find service`; a read-only survey of the 441 jobs in the system domain found 98, among them the running `com.apple.tzlinkd`, that printed `last exit reason = JETSAM_REASON_MEMORY_IDLE_EXIT` and no `last exit code` line, found exit codes printed as bare integers or `(never exited)`, and found no job printing a signal; of 475 jobs in the operator's per-user domain one printed `last exit reason = JETSAM_REASON_MEMORY_PERPROCESSLIMIT` and no exit-code line; on 2026-11-07, after `kill -KILL` of `org.nixos.otelcol-process`'s pid, launchd relaunched it and `launchctl print` as `nobody` printed `runs = 2`, a new `pid`, `last terminating signal = Killed: 9` and neither a `last exit code` nor a `last exit reason` line, which the probe wrote as -1, and after `launchctl kickstart -k` it printed `last exit code = 0` (`logs/s5-evidence/8.4-signal-20261107T054220Z.log`), so a signal kill omits the exit code without naming a reason; the same text was printed to an unprivileged account as to the operator's; `launchctl(1)` says its print output is not API; the probe's parser fixtures, recorded on stibnite at macOS 26.7.1, among them that signal-killed reply as `org.nixos.signal-killed`, and `RuleSignalMissing` on the launchd selectors are its monitors, and a macOS major-version upgrade on stibnite is the event at which the fixtures are recorded again.

#### Scenario: launchctl changes what it prints

- **WHEN** a macOS release renames or reshapes the `state`, `runs` or `last exit code` lines, changes the answer for a label that is not loaded, or a re-recorded fixture differs from the recorded one
- **THEN** this assumption is void, and the `fleet-ingress-interface` requirement `The darwin probe reports each allow-listed launchd job and the host's disk health in a textfile` and the `fleet-alerting` requirement `Each known failure class on a host reaches a person as an alert` lose the discharge argument that the probe's series state each launchd job's state, runs and last exit code, until the parser is rewritten against the new text

### Requirement: A63 — stibnite's internal SSD answers the SMART health read without privilege at the pinned smartmontools

It is true of stibnite's internal `APPLE SSD AP4096Z`, `disk0`, independent of what this fleet builds, that smartmontools 7.5's `smartctl -j -H -A disk0` returns its NVMe health log, with its overall status, critical warning and wear, to an account without administrative authority.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

**Evidence**: on 2026-11-05 at macOS 26.7.1 (25G241) on an Apple M5 Pro, smartctl 7.5 from the root pin (`NixOS/nixpkgs@3a32588c`) with exactly `-j -H -A disk0` exited 0 as `crs58` and as `nobody`, reporting protocol `NVMe`, `smart_status.passed` true, `critical_warning` 0 and `percentage_used` 0 for device `APPLE SSD AP4096Z`; the probe's own account, `_prometheus-node-exporter`, did not yet exist and is read before deploy; a smartmontools version change or a macOS major-version upgrade on stibnite is the event at which this read is repeated, and `RuleSignalMissing` on the disk-health selectors once stibnite is an expected host for them is its monitor.

#### Scenario: The SSD stops answering an unprivileged read

- **WHEN** a macOS update or a smartmontools bump makes the read fail without privilege, or the store holds no `smartctl_device_critical_warning_total` for stibnite while stibnite reports its memory signal
- **THEN** this assumption is void, and the `host-metrics-collection` requirement `Each agent host contributes its own signals to the telemetry store`, the `fleet-ingress-interface` requirement `A laptop's disk health is read on the host and served on loopback` and the `fleet-alerting` requirement `Each known failure class on a host reaches a person as an alert` lose the discharge argument for stibnite's disk health

### Requirement: A64 — stibnite sleeps and wakes in the dark many times a day

It is true of stibnite, independent of what this fleet builds, that with Power Nap on it sleeps and wakes about 20 to 140 times a day, most of those wakes being dark wakes of seconds in which its kept-alive jobs resume briefly before it sleeps again.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

**Evidence**: on 2026-11-05 `pmset -g` on stibnite reported `sleep 1`, `standby 1`, `hibernatemode 3` and `powernap 1`, and its power log held 132 `Sleep`, 137 `Wake` and 124 `DarkWake` entries for 2026-11-03 and 92, 98 and 87 for 2026-11-04; on 2026-11-07 its power log held 37, 22, 69, 132, 92, 38 and 66 `Sleep` entries for the local days 2026-10-31 to 2026-11-06, and `pmset -g` printed `sleep 0 (sleep prevented by omp, …)`, agent sessions' power assertions keeping stibnite awake; the counts of `pmset -g log` across a lid-closed sleep and a natural overnight sleep at acceptance are its monitor, and a macOS major-version upgrade or a change of these power settings is the event at which they are counted again.

#### Scenario: stibnite's sleep pattern changes

- **WHEN** Power Nap is turned off or the power settings change, stibnite's power log shows a daily count of sleeps or dark wakes far outside this range, or a dark wake lasts long enough for the evaluator to see stibnite report on several consecutive passes
- **THEN** this assumption is void, and the `fleet-alerting` requirement `An unreachable telemetry store or a silent host freezes alerts` and the `fleet-alerting-interface` requirement `Store errors and silent hosts freeze instance state` lose the argument that their pending-time and freeze cases model stibnite's sleep, until those cases are re-derived from the new pattern

### Requirement: A65 — A store-built binary on stibnite reaches the ingress over ZeroTier

It is true of stibnite at macOS 26.7.1, independent of what this fleet builds, that a program built in the Nix store can open a TCP connection over the ZeroTier network to the ingress on magnetite, which then refuses the connection at the TLS handshake only for want of a collection certificate.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

**Evidence**: on 2026-11-05 a store-built curl 8.22.0 on stibnite reached `[fddb:4344:343b:14b9:399:930f:39db:40d2]:4318` and was refused with `tlsv13 alert certificate required`, as `/usr/bin/curl` was, against the note at `pkgs/by-name/ntfy-send/package.nix:5-6` that darwin blocks store binaries from TCP over ZeroTier; stibnite's ZeroTier is the macOS ZeroTier One application, outside nix-darwin; the collector's own first export from stibnite after its activation is its monitor, and a macOS major-version upgrade or an endpoint-security change on stibnite is the event at which it is observed again.

#### Scenario: stibnite blocks store-built programs from the overlay network

- **WHEN** the store-built collector on stibnite cannot connect to the ingress while `/usr/bin/curl` can, or a macOS release or endpoint-security product blocks store-built programs from ZeroTier
- **THEN** this assumption is void, and the `host-metrics-collection` requirements `Each agent host contributes its own signals to the telemetry store` and `A failed collection or store job notifies a person`, whose notifier on stibnite is also store-built, and the `devloop-collection-interface` requirement `Each agent host's collector ships its own deploy records` lose the argument that stibnite's signals, notices and deploy records leave the host

### Requirement: A66 — ntfy refuses an anonymous post to a fleet topic from stibnite

It is true of ntfy as cinnabar runs it, independent of stibnite's configuration, that a post to a `fleet-*` topic from stibnite over ZeroTier without a token is refused with 403, because cinnabar's access entries let `alerter` alone write the `fleet-*` topics and everyone else only read them.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

**Evidence**: on 2026-11-05 an anonymous POST from stibnite over ZeroTier to a `fleet-*` topic was refused with 403, under cinnabar's entries `alerter:fleet-*:rw` and `*:fleet-*:ro`, which A38 orders; so stibnite's senders need the `alerter` token, which stibnite reads as the seventh reader of the existing shared `ntfy-alerter` generator, and a compromised stibnite holding it can post to any `fleet-*` topic, as pyrite can today; the anonymous POST repeated at acceptance is its monitor, and a ntfy version change on cinnabar is the event at which it is repeated.

#### Scenario: An anonymous post from stibnite is accepted

- **WHEN** an anonymous post from stibnite to a `fleet-*` topic is accepted, or cinnabar's access entries for the `fleet-*` topics change
- **THEN** this assumption is void, and the `fleet-alerting-interface` requirements `The alerter token travels only as a file` and `This capability states its own trust boundary` and the `host-metrics-collection` requirement `A failed collection or store job notifies a person` lose the argument that stibnite's notices need the `alerter` token and that holding it is the extent of stibnite's exposure

### Requirement: A70 — macOS top prints a process's physical footprint as unversioned text to an unprivileged account

It is true of `/usr/bin/top` on macOS 26.7.1, independent of what this fleet builds, that `top -l 1 -pid <pid> -stats pid,mem` prints a process's physical footprint as unversioned text, a MEM field with a `B`, `K`, `M` or `G` suffix, to an unprivileged account for a root-owned process too, as `top` is setuid.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

**Evidence**: on stibnite on 2026-11-06, `top(1)` described `mem` as "Physical memory footprint of the process" and `/usr/bin/top` was `-r-sr-xr-x root wheel`; run as `_otelcol` it printed `102M` for the root-owned `otelcol-process` and `134M` for the agent, where `/usr/bin/footprint` as root printed `phys_footprint: 102 MB` and `134 MB` and `ps -o rss=` 183,792 KiB and 223,664 KiB, while `/usr/bin/footprint` as `_otelcol` found no process for the root-owned pid; across all processes it printed values with the suffixes `K`, `M` and `G`, a second sample (`-l 2`) appended `+` or `-` to a changed value, and a pid that does not exist printed the header with no `PID MEM` line (`logs/s5-evidence/c5-top-recording-20261106T052605Z.log`); the recorded texts are `otel-envelope`'s fixtures, every darwin envelope run is its monitor, and a macOS major-version upgrade is the event at which it is recorded again.

#### Scenario: top changes what it prints

- **WHEN** a macOS release reshapes `top`'s logging-mode output or its MEM field, measures MEM other than as the physical footprint, or stops answering an unprivileged account for another account's process
- **THEN** this assumption is void, and the `fleet-ingress-interface` requirement `otel-envelope regulates each agent from its own collector` and the `telemetry-store-interface` requirement `The telemetry store and the collector run inside a declared envelope` lose the argument that the darwin envelope bounds each collector's physical footprint, until the memory clause is rewritten against the new text; an unreadable field already fails the clause

### Requirement: A77 — macOS resident size counts each process's mapped share of the shared cache, so ordinary processes read tens to hundreds of MiB

It is true of macOS 26.7.1, independent of what this fleet builds, that the darwin process scraper's resident size counts mapped shared-cache pages, so ordinary daemons read 65-300 MiB, and that its process name is the kernel's `p_comm`.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

**Evidence**: the value is `proc_pidinfo`'s `pti_resident_size` (`contrib@v0.155.0:receiver/hostmetricsreceiver/internal/scraper/processscraper/process_scraper.go:321-326`; `gopsutil@v4.26.5:process/process_darwin.go:477-492`), and the name is `p_comm` (`process_darwin.go:65-87`).

**Evidence**: stibnite's stored `process_memory_usage_bytes` from 2026-11-06T05:17Z to 21:14Z, as `regulator` (`logs/s5-evidence/cam72-stibnite-names-*.log`, `cam72-hourly-floors-*.log`), held 82 names above the 64 MiB floor, among them `WindowServer` at most 296 MiB, `corespotlightd` 243 MiB, `loginwindow` 193 MiB, `mds_stores` 135 MiB, `logd` 78 MiB and `otelcol-contrib` 230 MiB, the last against a physical footprint `top` printed as 102M and 134M (A70); the hourly distinct-name peak was 70 at 64 MiB, 43 at 128, 31 at 192, 21 at 256, 12 at 384 and 9 at 512 MiB, where pyrite peaked at 15 and magnetite at 37 at 64 MiB, and `otel-envelope` on magnetite failed B3 with `stibnite process_executable_name 63` from 15:00Z; `ps -o comm=` on stibnite showed `nix` for `org.nixos.nix-daemon`, `python3.14` for `org.nixos.omnigent-host-cameron` and `node_exporter` and `dnscrypt-proxy` as the children of their `-start` wrappers; `process.minBytes.darwin` and `process.darwinFleetExecutables` rest on it, and B3 over stibnite's rows is its monitor; a macOS major-version upgrade or a contrib pin that reports another memory figure is the event at which the distribution is read again.

#### Scenario: darwin resident size no longer counts the shared cache, or names change

- **WHEN** the darwin process scraper reports a figure other than `pti_resident_size`, a macOS release stops counting shared-cache pages in it, or a fleet daemon's process reports a name other than its `process.darwinFleetExecutables` entry
- **THEN** this assumption is void, and the `host-metrics-collection` requirement `Series cardinality stays bounded` loses the argument that a 384 MiB darwin floor with the fleet's executables kept holds stibnite at or below 20 names an hour, and the argument that every fleet executable stays visible below the floor, until the distribution is measured again and the floor and map follow it

### Requirement: A116 — Only clan's deployment and upload commands install a host's machine key

It is true of clan-core at the pinned revision, independent of what this fleet builds, that `/var/lib/sops-nix/key.txt` is written to a host only by `clan machines update`, `clan machines install` or `clan vars upload <machine>`, never by local activation.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation condition below is observed.

**Evidence**: clan-core `dbae21013aca`, `pkgs/clan-cli/clan_lib/vars/upload.py` (`upload_secret_vars` uploads phases activation, users and services); `pkgs/clan-cli/clan_lib/vars/secret_modules/sops.py:243-260` (`populate_dir` decrypts `<machine>-age.key` as the admin user and writes `key.txt` mode 0600 for the users and services phases) and `:302-315` (`upload`, over SSH as root); `pkgs/clan-cli/clan_lib/machines/update.py:612` (`clan machines update` calls `upload_secret_vars`). This fleet's darwin activation path is `nh darwin switch` (`modules/darwin/app.nix:81`), which calls none of them.

#### Scenario: Activation starts installing the machine key, or upload stops
- **WHEN** a pinned clan-core or nix-darwin starts writing the machine key during local activation, or `clan vars upload` stops writing `key.txt` for a machine whose `<machine>-age.key` exists
- **THEN** this assumption is void, and the `secret-custody` requirement `A darwin host is not activated without its machine key` loses the argument that the remedy it names is the only one, and the `secret-custody-interface` guard's message must be re-examined

### Requirement: A117 — clan-core points sops-nix at the uploaded machine key exactly when the repository holds one

It is true of clan-core at the pinned revision, independent of what this fleet builds, that its sops vars backend sets `sops.age.keyFile` to `<secretUploadDirectory>/key.txt`, `/var/lib/sops-nix/key.txt` by default, whenever `sops/secrets/<machine>-age.key/secret` exists in the flake, and leaves it unset otherwise.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation condition below is observed.

**Evidence**: clan-core `dbae21013aca`, `nixosModules/clanCore/vars/secret/sops/default.nix:52-54`; `nix eval --raw .#darwinConfigurations.stibnite.config.sops.age.keyFile` printed `/var/lib/sops-nix/key.txt` on 2026-11-16.

#### Scenario: The key path or its condition changes
- **WHEN** a pinned clan-core sets `sops.age.keyFile` to another path, or sets it for a machine without `<machine>-age.key`, or stops setting it
- **THEN** this assumption is void, and the `secret-custody-interface` requirement `The .#darwin app refuses activation without the host's machine key` checks the wrong file or the wrong hosts

### Requirement: A118 — sops-nix fails to install secrets when its configured age key file cannot be read

It is true of sops-nix at the pinned revision, independent of what this fleet builds, that `sops-install-secrets` returns an error, installing no secret, when the manifest names an `ageKeyFile` it cannot read.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation condition below is observed.

**Evidence**: sops-nix `fe7b4228405a`, `pkgs/sops-install-secrets/main.go:1434-1440` (`cannot read keyfile '%s'`). The diagnosis of 2026-11-16 traced the consequences on darwin: `omnigent-host.nix:474` exits activation non-zero when it has credential deliveries, and the otelcol job waits in `wait4path` (`otel-collector-agent.nix:140-142`).

#### Scenario: Missing keys become non-fatal
- **WHEN** a pinned sops-nix skips an unreadable key file and installs what it can
- **THEN** this assumption is void, and the reason the `secret-custody` requirement `A darwin host is not activated without its machine key` stops activation, rather than letting it proceed, must be re-examined

### Requirement: A119 — ssh-to-age maps one ed25519 key to one age key, deterministically

It is true of ssh-to-age 1.3.0, independent of what this fleet builds, that the same ed25519 SSH key always yields the same age key pair, whose private half decrypts for its public half, and that every other key type is rejected.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation condition below is observed.

**Evidence**: ssh-to-age 1.3.0 `convert.go:22-29` (private key: SHA-512 of the seed), `:32-58` (public key: the birational Edwards-to-Montgomery map, `edwards25519.Point.BytesMontgomery`, bech32 `age`), `:19` (`only ed25519 keys are supported`); nixpkgs `6dadaf4375be` ships 1.3.0.

#### Scenario: The conversion stops being deterministic or changes form
- **WHEN** a pinned ssh-to-age yields a different age key for the same SSH key, or its private and public conversions stop corresponding
- **THEN** this assumption is void, and the `secret-custody` requirements `Every public key the repository names corresponds to the person or machine it names` and `A workstation's personal key is derived from the person's SSH key in the key store` lose their discharge, because both compare ssh-to-age images

### Requirement: A120 — sops updatekeys keeps a file's data key, and only sops rotate renews it

It is true of sops 3.13.3, independent of what this fleet builds, that `sops updatekeys` re-wraps a file's existing data key for its rule's recipients without changing it, and that `sops rotate` generates a new data key and re-encrypts every value with it.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation condition below is observed.

**Evidence**: getsops.io, "Key management" (https://getsops.io/docs/usage/key-management/): "When removing keys, it is recommended to rotate the data key using -r, otherwise, owners of the removed key may have add access to the data key in the past", and the compromised-key procedure `sops updatekeys` then `sops rotate --in-place`; "Use updatekeys if you want to add a key without rotating the data key". So a former recipient that held the old data key can read values written after `updatekeys` until `rotate` runs, and earlier ciphertext in git history stays readable by its recipients of that time. sops 3.13.3 is the devshell's version.

#### Scenario: updatekeys starts rotating, or rotate stops renewing
- **WHEN** a pinned sops renews the data key during `updatekeys`, or `rotate` keeps the old data key
- **THEN** this assumption is void, and the `secret-custody` requirement `Narrowing a secret file's readers keeps every reader still in use and renews its protection` loses the argument for, or the sufficiency of, the separate rotate step

### Requirement: A121 — A Bitwarden SSH key item carries its key pair in the sshKey fields

It is true of Bitwarden's SSH key item type, independent of what this fleet builds, that `bw get item <name>` for such an item returns JSON whose `.sshKey.privateKey` holds the OpenSSH private key and `.sshKey.publicKey` the public key.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation condition below is observed.

**Evidence**: `justfile` `provision-bridge-key` reads these fields and produced `secrets/bridge/crs58-age-key.enc` and `secrets/bridge/tara-age-key.enc`, whose decrypted keys the NixOS hosts use; the diagnosis of 2026-11-16 confirmed the field names on the operator's vault. This evidence is observational, not from Bitwarden's source; the client choice is being researched separately and may replace `bw`.

#### Scenario: The item shape changes
- **WHEN** the key-store client in use returns the key pair under other fields, or a key item stops carrying the private key
- **THEN** this assumption is void, and the `secret-custody` requirement `A workstation's personal key is derived from the person's SSH key in the key store` loses its documented procedure until the procedure is updated

### Requirement: A136 — apm installs a locked remote dependency from apm_modules without fetching

It is true of apm 0.38.0, independent of what this fleet builds, that `apm install` with a lock recording a remote dependency and that dependency's tree in `apm_modules` installs it without git or network.
Any requirement relying on this SHALL name it and SHALL lose its discharge once the condition below is observed.

**Evidence**: 2026-11-18 spike and magnetite sandbox runs under 0.36.x, 10/10 `(cached)` (`logs/apm-sandboxlinux-compose-*`); on 2026-11-23 the composition, which refuses to run with git on its path, built under apm 0.38.0 on aarch64-darwin and in the x86_64-linux sandbox on magnetite.

#### Scenario: apm stops reusing apm_modules

- **WHEN** the pinned apm leaves 0.38.x before this evidence is re-run, or an offline install with a matching lock and tree attempts a fetch
- **THEN** this assumption is void, and `third-party-plugin-dependency` requirement `The composition installs remote apm dependencies offline from the download` loses its discharge

### Requirement: A137 — apm installs a virtual-subdirectory dependency as that directory alone

It is true of apm 0.38.0 that an `owner/repo/<path>#<sha>` dependency installs only `<path>` as the package root, so files outside it, hooks included, are never seen.
Any requirement relying on this SHALL name it and SHALL lose its discharge once the condition below is observed.

**Evidence**: experiments E3, E9 and E10 and the v7.0.2 addendum run f1 under 0.36.x (`logs/apm-superpowersd1-*`); on 2026-11-23 the composition under apm 0.38.0 was byte-identical to 0.36.0's, superpowers' and agency's skills included, and its `.claude/settings.json` was unchanged.

#### Scenario: a subdirectory dependency brings repository files

- **WHEN** the pinned apm leaves 0.38.x before this evidence is re-run, or a subdirectory dependency installs a hook or file from outside its path
- **THEN** this assumption is void, and `third-party-plugin-dependency` requirement `superpowers and agency are consumed per skill directory` loses its discharge

### Requirement: A138 — apm removes a downloaded package whose content no longer matches its lock

It is true of apm 0.38.0 that an installed package whose tree differs from its lock's content hash is deleted and re-fetched rather than used.
Any requirement relying on this SHALL name it and SHALL lose its discharge once the condition below is observed.

**Evidence**: F6 under 0.36.x, `apm_cli/install/phases/integrate.py:281-300` (`logs/apm-verify-f5f6v-*`). Re-observed under 0.38.0 on 2026-11-23 in the compose's layout (the download's `apm_modules` and lock, an isolated HOME): after one line was appended to `apm_modules/obra/superpowers/skills/brainstorming/SKILL.md`, `apm install` reported "Content hash mismatch ... Re-downloading from the locked source". Offline (no usable git) the re-fetch failed, the install failed and rolled back ("Deployed files restored to their previous state"), and the deployed `brainstorming` stayed unedited; unlike 0.36, which deleted the copy before fetching, the edited copy stayed in `apm_modules` (`logs/apm-verify-f5f6-038-20261123-151020.log`). With git and the network the same install re-fetched it, passed, and left the copy byte-identical to the download (`logs/apm-verify-f6-online-038-20261123-151107.log`). The edited download is never used, so the assumption holds.

#### Scenario: an edited download is used

- **WHEN** the pinned apm leaves 0.38.x before this evidence is re-run, or an install uses a package whose tree differs from its locked hash
- **THEN** this assumption is void, and `third-party-plugin-dependency` requirement `Upstream tool skills are delivered unmodified` loses its discharge

### Requirement: A139 — apm's download bytes change only with apm's version

It is true of apm that, for full-SHA refs, its download is byte-identical across runs and platforms for one apm version, and differs between versions only through apm's own normalization (0.36 carries each repository LICENSE into every skill; 0.37 moved the lock to format v4, which changes its bytes).
Any requirement relying on this SHALL name it and SHALL lose its discharge once the condition below is observed.

**Evidence**: U1, R2 and R3 (`logs/apm-verify-r3-*`, `logs/apm-sandboxlinux-deps-*`); on 2026-11-23 the download under apm 0.38.0 had the same hash on aarch64-darwin and x86_64-linux, and rebuilt to the same hash with `--rebuild`.

#### Scenario: the same apm version yields different bytes

- **WHEN** a cold build of the download under an unchanged apm version reports a hash mismatch
- **THEN** this assumption is void, and `third-party-plugin-dependency` requirement `Remote apm dependencies are downloaded in one guarded fixed-output derivation` loses its discharge

### Requirement: A140 — apm lock records commits and content hashes but no deployed files

It is true of apm 0.38.0 that `apm lock` writes, per remote dependency, its resolved commit and content hash, with no deployed-files records, so `--frozen` cannot install from it.
Any requirement relying on this SHALL name it and SHALL lose its discharge once the condition below is observed.

**Evidence**: U3 and F5 under 0.36.x (`logs/apm-verify-f5f6v-*`); on 2026-11-23 a frozen install of the composition under apm 0.38.0 (forced by `CI=true`) failed because the lock records no deployed files for the local packages. Re-observed for the remote entries under 0.38.0 on 2026-11-23: the download's lock, written by `apm lock`, has 26 remote entries, each with `resolved_commit` and `content_hash`, none with `deployed_files`; a plain offline install from it deploys 177 skills per tree and records `deployed_files` for all 26; `apm install --frozen` with those 26 entries as `apm lock` wrote them (local entries taken from the plain install) fails with "apm.lock.yaml does not record everything this install deploys" and 102 "deployed by this install but not recorded" lines (`logs/apm-verify-f5f6-038-20261123-151020.log`). The assumption holds.

#### Scenario: the lock shape changes

- **WHEN** the pinned apm leaves 0.38.x before this evidence is re-run, or its `apm lock` output gains deployed files or loses commits or content hashes
- **THEN** this assumption is void, and the `third-party-plugin-dependency` requirements `Remote apm dependencies are downloaded in one guarded fixed-output derivation` and `The composition installs remote apm dependencies offline from the download` lose their discharge

### Requirement: A141 — GitHub serves a shallow, blobless fetch of a commit by its SHA

It is true of GitHub that `git fetch --depth 1 --filter=blob:none <url> <sha>` retrieves that commit's tree without a branch or tag naming it.
Any requirement relying on this SHALL name it and SHALL lose its discharge once the condition below is observed.

**Evidence**: to be observed by this change's first task inside the fixed-output sandbox; apm's own full-SHA fetches succeeded there (R1, R2).

#### Scenario: GitHub refuses a fetch by SHA

- **WHEN** the download's superpowers-list step fails to fetch the declared commit while GitHub is reachable
- **THEN** this assumption is void, and `third-party-plugin-dependency` requirement `superpowers and agency are consumed per skill directory` loses the discharge of its upstream-list scenario

### Requirement: A167 — Context and skills written by the setup step reach a cloud session's first prompt

It is true of a cloud session, independent of what this fleet builds, that a user context file the setup step writes at `/root/.claude/CLAUDE.md` and a skill it writes under `/root/.claude/skills/` are shown and listed in the first prompt.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Measured on 2026-11-21

- **WHEN** a setup step writes a marker into the user context file and a marker skill, and a cloud session starts
- **THEN** the session reports both markers in its first context; observed in probe session 1 (file written 19:12:47.145, session state created 19:12:47.8) and in probe session 2's children A, A2, B and B2, each of which also loaded the skill on use

#### Scenario: Setup-written context or skills stop reaching the first prompt

- **WHEN** a cloud session started after such a setup step does not show that context or list that skill in its first prompt
- **THEN** this assumption is void, and the `claude-sandbox-bootstrap` requirement `Context and skills from the first prompt` loses its discharge

### Requirement: A168 — A later cloud session starts from the environment snapshot without running the setup step

It is true of a cloud environment, independent of what this fleet builds, that once its setup step has succeeded, a later cloud session on it starts from the environment snapshot, with that run's files, without running the setup step again.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Measured on 2026-11-21

- **WHEN** a second cloud session is created on an unchanged cloud environment after a successful setup step
- **THEN** it runs within about 10 seconds with no new setup run; observed for child A2 (booted 19:23:32, one setup run 19:22:17–19:22:52) and child B2 (booted 19:32:44, one run 19:25:26–19:31:27)

#### Scenario: A later session re-runs the setup step

- **WHEN** a cloud session started on an unchanged cloud environment whose setup step already succeeded runs it again, or lacks the files it wrote
- **THEN** this assumption is void, and the `claude-sandbox-bootstrap` requirements `Context and skills from the first prompt` and `Setup finishes within the snapshot window` lose their discharge

### Requirement: A169 — A 360-second setup step completes and is snapshotted

It is true of a cloud environment, independent of what this fleet builds, that a 360-second setup step is neither cut off nor left uncached, contrary to the documented five-minute bound; the actual ceiling is unknown.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Measured on 2026-11-21

- **WHEN** a setup step sleeps until it has run for 360 seconds
- **THEN** the session waits for it and later sessions start from its snapshot; observed for child B (`nix_run_rc=0 secs=360`, 19:25:26–19:31:26, agent at 19:31:35) and child B2

#### Scenario: A setup step of 360 seconds or less is cut off or not cached

- **WHEN** a setup step of at most 360 seconds is terminated before it finishes, or the next session on the unchanged cloud environment runs it again
- **THEN** this assumption is void, and the `claude-sandbox-bootstrap` requirement `Setup finishes within the snapshot window` loses its discharge

### Requirement: A170 — A setup step that exits non-zero prevents the cloud session from starting

It is true of a cloud environment, independent of what this fleet builds, that a setup step exiting non-zero leaves the cloud session unable to start or recover, whatever `CCR_SETUP_SCRIPT_FAILURE_CONTINUES` holds.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Measured on 2026-11-21

- **WHEN** a setup step exits 3 on purpose
- **THEN** the session never starts its model; observed for child D: exit 3 at 19:34:36, `last_init_error` "Setup script failed" with `recoverable=false`, still pending at 19:35:42, `num_turns=0`, with `CCR_SETUP_SCRIPT_FAILURE_CONTINUES` present in the setup step's environment

#### Scenario: A failed setup step no longer blocks the session

- **WHEN** a cloud session whose setup step exited non-zero starts its model anyway
- **THEN** this assumption is void, and the `claude-sandbox-bootstrap` requirement `Setup never prevents a session from starting` loses the reason it rests on, though not its discharge

### Requirement: A171 — The setup step runs twice on a cloud environment's first use

It is true of a cloud environment, independent of what this fleet builds, that the first session after a setup script change runs the setup step twice: in the session's container and in one that builds the environment snapshot.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Measured on 2026-11-21

- **WHEN** a cloud session is created right after a setup script change
- **THEN** two runs occur; observed for child A, whose run ended 19:22:40 while the run in A2's snapshot started the same second and ended 19:22:52, and the platform logged "Saving setup for next time" with `setup_source=building_checkpoint` for A and for D

#### Scenario: The setup step runs a different number of times

- **WHEN** a setup script change is followed by more than two runs before a later session starts from a snapshot, or the two runs share a container
- **THEN** this assumption is void, and the `claude-sandbox-bootstrap` requirement `Idempotent setup without external side effects` must be re-argued against the observed runs

### Requirement: A172 — The setup step runs as root after attached repositories are cloned, without the environment's variables or secrets

It is true of a cloud environment, independent of what this fleet builds, that the setup step runs as root in `/home/user` after the attached repositories are cloned there, and cannot read the environment's variables or secrets.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Measured on 2026-11-21

- **WHEN** a setup step logs its identity, directory and the repositories present
- **THEN** probe session 1 recorded `id=root pwd=/home/user repos=/home/user/vanixiets/` and no session identifier among the variable names; the platform's `update_environment` description states "The script cannot read the environment's saved variables or secrets"

#### Scenario: The setup step's identity, order or inputs change

- **WHEN** the setup step runs as another account, before the attached repositories are cloned, or with the environment's variables or secrets readable
- **THEN** this assumption is void, and the `claude-sandbox-bootstrap` requirements `Context and skills from the first prompt`, `No secret at rest` and `Attached repositories get their repository context` lose their discharge

### Requirement: A173 — The agent's shell inherits neither login profiles nor setup-step exports

It is true of a cloud session, independent of what this fleet builds, that the agent's shell is a non-login bash from a saved shell snapshot that `/etc/profile.d` and `.bashrc` do not reach, with `CLAUDE_ENV_FILE` unset outside hooks.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Measured on 2026-11-21

- **WHEN** a setup step writes exports to `/etc/profile.d` and `/root/.bashrc` and the agent's shell prints its environment
- **THEN** probe session 1 (P4) found both exports unset, `login_shell` off, `CLAUDE_ENV_FILE` unset, `NIX_PROFILES`, `NIX_SSL_CERT_FILE`, `HOME` and `PATH` set, and `USER` unset

#### Scenario: The agent's shell environment changes

- **WHEN** the agent's shell starts as a login shell, picks up profile or bashrc exports, or loses `NIX_PROFILES`
- **THEN** this assumption is void, and the `claude-sandbox-bootstrap` requirement `Required tools present` must be re-argued against how tools then reach the shell

### Requirement: A174 — A cloud session's container has one filesystem with about 64 GB free

It is true of a cloud session's container, independent of what this fleet builds, that `/`, `/nix`, `/home` and `/tmp` share one filesystem with about 64 GB free, more than the documented 30 GB.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Measured on 2026-11-21

- **WHEN** the agent's shell measures free space and writes a large file
- **THEN** probe session 1 (P9) measured 64,375,160,832 bytes available on `/dev/vda` and `fallocate -l 35G` succeeded; no quota mechanism was observed

#### Scenario: Available disk shrinks

- **WHEN** a fresh container has less free space than the bootstrap's closure needs, or a write within the measured size fails
- **THEN** this assumption is void, and the `claude-sandbox-bootstrap` requirements `Context and skills from the first prompt` and `Required tools present` lose their discharge for closures larger than the space available

### Requirement: A175 — The GitHub gate refuses unattached repositories' archives while channels, allowlisted caches and anonymous git reads are served

It is true of the operator's limited-network cloud environments, independent of what this fleet builds, that the GitHub gate refuses `github:` flake inputs, while anonymous git reads, `channels.nixos.org` and the allowlisted binary caches are served.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Measured on 2026-11-21

- **WHEN** a cloud session fetches an unattached repository's archive, the same repository over git, the registry's `nixpkgs`, and the binary caches
- **THEN** the archive got 403 "GitHub access to this repository is not enabled for this session", `nix flake prefetch git+https://github.com/vic/import-tree` succeeded, `nix path-info --store` answered from `cache.nixos.org` and `cache.scientistexperience.net` (V11, V12, V22), and `nixpkgs` resolved to `https://channels.nixos.org/nixpkgs-unstable/nixexprs.tar.zst` with no 403 (probe session 1, P8)

#### Scenario: The gate or the allowlist changes

- **WHEN** anonymous git reads of public repositories are refused, the channels or an allowlisted cache stop answering, or the gate stops refusing archives
- **THEN** this assumption is void, and the `claude-sandbox-bootstrap` requirements `One closure defines the environment` and `Attached repositories get their repository context` lose their discharge, or in the last case gain simpler designs

### Requirement: A176 — A pinned remote `git+https` sub-flake runs from the setup step in about 23 seconds

It is true of a cloud environment, independent of what this fleet builds, that its setup step can `nix run` a pinned `git+https` sub-flake of this repository whose only input is a `channels.nixos.org` tarball, in about 23 seconds.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Measured on 2026-11-21

- **WHEN** the setup step runs `nix run "git+https://github.com/cameronraysmith/vanixiets?rev=7fffbd2c2464f7663348fde7882541b430507714&shallow=1&dir=bootstrap/claude-sandbox"` (branch `claude-sandbox-dev`)
- **THEN** child A's setup log records the fetch, 50 paths (30.6 MiB) from `cache.nixos.org`, the build of `claude-sandbox-probe`, and `nix_run_rc=0 secs=23`

#### Scenario: The pinned remote run fails or slows

- **WHEN** a pinned `git+https` run of a channels-only sub-flake fails from the setup step, or takes long enough that the bootstrap exceeds the measured setup bound
- **THEN** this assumption is void; since Q91 (2026-11-21) the setup step names a closure instead of running a sub-flake, so no `claude-sandbox-bootstrap` requirement rests on it

### Requirement: A177 — Nix is preinstalled single-user, with root trusted and only cache.nixos.org configured

It is true of a cloud session's base image, independent of what this fleet builds, that Nix 2.34.6 is preinstalled without a daemon, on a local store, trusting root, with only `cache.nixos.org` configured and flakes enabled.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Measured on 2026-11-21

- **WHEN** a cloud session reads Nix's version, configuration and install receipt
- **THEN** it finds the NixOS nix-installer's receipt, no `nix-daemon`, `Store URL: local`, `trusted-users = root`, `substituters` and `trusted-public-keys` naming only `cache.nixos.org`, and `accept-flake-config = false` (V8, V13, V14), and probe session 1 recorded `nix (Nix) 2.34.6`; reports from 2026-03 to 2026-09 describe other installers, so the image has changed before

#### Scenario: The base image's Nix changes

- **WHEN** a fresh container's Nix version, installer, store, trusted users or configured caches differ from the above
- **THEN** this assumption is void, and the `claude-sandbox-bootstrap` requirements `One closure defines the environment` and `Setup finishes within the snapshot window` must be re-checked against the new base image

### Requirement: A178 — The platform owns part of `/root/.claude` and leaves setup-written files beside it

It is true of a cloud session, independent of what this fleet builds, that the platform writes and manages its own files under `/root/.claude`, and that files the setup step writes beside them survive into the session.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Measured on 2026-11-21

- **WHEN** a cloud session lists `/root/.claude` and edits the platform's files
- **THEN** it finds `launcher-settings.json` (an edit "was blocked by a deny rule"), `session-start-setup-script-failure.sh`, `stop-hook-git-check.sh`, `environment-manager/` and `skills/{session-start-hook,synced}` (V6, C18); in A2, `skills/synced` was rewritten at 19:23:38, after the snapshot, while the setup-written skill kept its 19:22:52 time

#### Scenario: The platform rewrites setup-written files

- **WHEN** a file the setup step wrote under `/root/.claude` is missing or replaced when the session starts, or the platform claims a path the bootstrap writes
- **THEN** this assumption is void, and the `claude-sandbox-bootstrap` requirements `Context and skills from the first prompt` and `Additive to harness-owned state` lose their discharge

### Requirement: A179 — A controller session can start cloud sessions, change the setup step, and read what they push

It is true of a cloud session, independent of what this fleet builds, that it can create cloud sessions on its cloud environment, replace that environment's setup script behind one approval card per change, and read new branches of any name they push.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Measured on 2026-11-21

- **WHEN** a controller session runs `create_session`, `update_environment`, `get_session` and `git fetch`
- **THEN** probe session 2's controller created children A, A2, B, B2 and D, made four `update_environment` calls each answered `"setup_script_replaced":true` after one approval card, and read reports from `claude/sandbox-reports-s2A`, `-s2A2`, `-s2B` and `-s2B2`; probe session 1 pushed the new branches `claude/sandbox-reports` and `sandbox-reports-plain`

#### Scenario: Session control or pushing is withdrawn

- **WHEN** a cloud session can no longer create sessions, change its environment's setup script, or push a new branch, or each change needs more than one approval card
- **THEN** this assumption is void, and the `claude-sandbox-bootstrap` requirements `One operator action per development iteration` and `Every bootstrap run reports` lose their discharge

### Requirement: A180 — Packages activated as root reach the agent's shell through the image's default Nix profile

It is true of a cloud session's base image, independent of what this fleet builds, that home-manager activated as root installs its packages into `/nix/var/nix/profiles/default`, whose `bin` is on the agent's shell `PATH`, and that the image's Nix, in the same profile, still runs afterwards.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Measured on 2026-11-21

- **WHEN** session 3's children C1 and C2 start on a setup step that activated `claude-sandbox`'s activation package, and their agent's shell prints `PATH` and runs `command -v` on 18 tools
- **THEN** `PATH` is the platform's `rm-guard` directory, then `/nix/var/nix/profiles/default/bin`, then system directories; all 18 tools (openspec, linear, jj, git, gh, ghq, mergify, jq, jaq, rg, fd, duckdb, just, uv, pandoc, sops, age, wt) resolve under `/nix/var/nix/profiles/default/bin`; `/root/.nix-profile` points at `per-user/root/profile` and `/root/.local/state/nix/profiles` does not exist; and the setup step read `nix=2.34.6` after activating, which is indirect evidence that Nix survived

#### Scenario: The base image's Nix layout changes

- **WHEN** a fresh container's Nix installer, default profile or harness `PATH` differ from the above (PA3: they changed between 2026-03 and 2026-09), a required tool no longer resolves under `/nix/var/nix/profiles/default/bin`, or `command -v nix` fails after activation
- **THEN** this assumption is void, and the `claude-sandbox-bootstrap` requirement `Required tools present` loses its discharge and needs a `PATH` route of its own (a `CLAUDE_ENV_FILE` line from a SessionStart hook, or links into `/usr/local/bin`)

### Requirement: A181 — The setup step runs when a container is claimed for a session, not when it boots

It is true of a cloud environment, independent of what this fleet builds, that the platform keeps pre-warmed containers and runs the setup step when one is claimed for a session, using the setup script current at that moment.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Measured on 2026-11-21

- **WHEN** session 4's controller created children E1, E3 and E4 and swapped the setup script between E2's and E4's creation
- **THEN** E1, E3 and E4 each reported an `uptime -s` earlier than their `create_session` (E1 booted 22:06:32, created 22:08:28); E4 booted at 22:10:30 while the real script was installed, yet its only `setup.log` line is the broken script's run at 22:12:28Z, after its creation at 22:12:22

#### Scenario: Setup runs at boot

- **WHEN** a container's `setup.log` holds a run of a setup script that was replaced before the container was claimed
- **THEN** this assumption is void, and the `claude-sandbox-bootstrap` requirement `One closure defines the environment` loses its discharge, because a session could start on a superseded closure

### Requirement: A182 — A snapshot can come from a sibling container, not the cold session's own

It is true of a cloud environment, independent of what this fleet builds, that the environment snapshot later sessions start from can be taken from a sibling container that ran the setup step alongside the cold session, rather than from the cold session's own container.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Measured on 2026-11-21

- **WHEN** a snapshot-started session reads its `setup.log` and compares it with the cold session's
- **THEN** session 4's E2 holds one line stamped 22:09:04Z with `activate=0/3s`, while E1's is 22:09:03Z with `activate=0/2s`; session 3's C2 holds 21:19:26Z, `realise=0/16s activate=0/4s`, while C1's is 21:19:25Z, `0/17s`, `0/3s`

#### Scenario: The snapshot depends on the cold session's own run

- **WHEN** a snapshot-started session holds only the cold session's own setup run, or a failure in a sibling's run leaves a snapshot the cold session never had
- **THEN** this assumption is void, and the `claude-sandbox-bootstrap` requirement `Idempotent setup without external side effects` must be re-argued, since it relies on every run of the same script ending in the same state

### Requirement: A183 — The workspace directory is not the session account's home

It is true of a cloud session, independent of what this fleet builds, that `/home/user`, where the setup step starts and attached repositories are cloned, belongs to no account: no passwd entry `user` exists, `/home/user` is `root:root` 755, and the session runs as root with home `/root`.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Measured on 2026-11-21

- **WHEN** task 7.2's child session on the Default cloud environment runs `getent passwd user`, `stat /home/user` and `id`
- **THEN** they print "no passwd entry named user", `root:root 755 /home/user` and `uid=0(root) gid=0(root) groups=0(root)`

#### Scenario: The workspace gains its own account or moves

- **WHEN** a cloud session runs as an account whose home is `/home/user`, or attached repositories are cloned elsewhere
- **THEN** this assumption is void, and the `claude-sandbox-bootstrap` requirement `Attached repositories get their repository context` loses its discharge until the workspace directory the profile names is re-measured

### Requirement: A184 — A cloud session evaluates the main branch from the caches without the GitHub gate

It is true of a cloud session on the operator's limited-network cloud environments, independent of what this fleet builds, that it can evaluate this repository's `main` over anonymous git with every input source it needs substituted from the fleet's binary cache or `cache.nixos.org`, in under a minute and about 1 GiB.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Measured on 2026-11-22

- **WHEN** a session on the Default environment evaluated `claude-sandbox@x86_64-linux`'s activation package path from `git+https://github.com/cameronraysmith/vanixiets?ref=main&shallow=1` at `5967d3ab41d4`, with the two caches passed as a bash array
- **THEN** it printed `d96f192x7b6r0gwahpdy877nsv2a6ad9-home-manager-generation` with rc=0 in 46 s at 964,788 kB peak, copying 19 sources (18 from `cache.scientistexperience.net`, 1 from `cache.nixos.org`), with no 403 and no other GitHub fetch

#### Scenario: Evaluation needs the GitHub gate or slows

- **WHEN** evaluating `main` in a cloud session fetches an input source from GitHub, fails with 403, or exceeds the setup step's time budget with every source cached
- **THEN** this assumption is void, and the `claude-sandbox-bootstrap` requirement `One closure defines the environment` loses its discharge for a cloud environment that is not pinned

### Requirement: A185 — The platform documents that it rebuilds an environment snapshot after about seven days

It is documented by Anthropic, and assumed here without measurement, that a cloud environment's snapshot is rebuilt when its setup script or allowed hosts change and after about seven days, and otherwise reused.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Documented, not yet measured

- **WHEN** the platform's documentation on environment caching is read (record C12 of the session of 2026-11-21)
- **THEN** it says the setup script "runs again to rebuild the cache when you change the environment's setup script or allowed network hosts, and when the cache reaches its expiry after roughly seven days"; the expiry has not been observed

#### Scenario: A snapshot outlives or undercuts seven days

- **WHEN** a session started more than about seven days after its snapshot's setup run still starts from that snapshot, or a snapshot is rebuilt with no change and well within seven days
- **THEN** this assumption is void, and the `claude-sandbox-bootstrap` requirement `Sessions report how far behind the main branch they are` must be re-read against the measured expiry, since it is how the operator learns a refresh is due

### Requirement: A186 — The harness applies its own git configuration beside the profile's

It is true of a cloud session, independent of what this fleet builds, that the harness writes `/root/.gitconfig` after the setup step and injects `GIT_CONFIG_COUNT` with three `GIT_CONFIG_KEY_n`/`GIT_CONFIG_VALUE_n` overrides, while the profile's `/root/.config/git/config` still applies for every key the harness does not set.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Measured on 2026-11-22

- **WHEN** the Q97 probe session listed the git environment variable names and the git configuration files, and asked git where `ghq.root` comes from
- **THEN** it found `GIT_CONFIG_COUNT` and `GIT_CONFIG_KEY_0`–`_2` and `GIT_CONFIG_VALUE_0`–`_2`, `/root/.gitconfig` written at 22:48 after the 22:47 activation, and `file:/root/.config/git/config	/home/user/ghq`

#### Scenario: The harness overrides a key the profile relies on

- **WHEN** a key the profile sets in `/root/.config/git/config` is shadowed by the harness's file or its environment overrides
- **THEN** this assumption is void for that key, and the `claude-sandbox-bootstrap` requirement `One source for agent context and skills` must be re-checked for any instruction that depends on it

### Requirement: A187 — The platform refuses a setup-script line wider than 200 columns

It is true of a cloud environment, independent of what this fleet builds, that the platform refuses a setup script holding any line wider than 200 columns, a tab counting 8, before an approval card is shown, so the script never changes.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Measured on 2026-11-22

- **WHEN** task 5.3's controller sent Default a setup script whose line 2 was 402 columns
- **THEN** `update_environment` answered `setup_script line 2 is 402 columns wide (a tab counts 8); keep each line to at most 200 (split long commands with "\" continuations) so the person approving can read all of it`, and nothing was changed

#### Scenario: The platform's limit changes

- **WHEN** the platform accepts a wider line, or refuses one of 200 columns or fewer
- **THEN** this assumption is void, and the `claude-sandbox-interface` requirement `The setup box holds a fixed bootstrap` and the `claude-sandbox-setup-script` check's 200-column limit must be revised to the observed limit

### Requirement: A105 — omnigent refuses a login grant's refresh once its age reaches a lifetime fixed at server start, and later purges it

It is true of omnigent 0.22.0, independent of what this fleet builds, that the server refuses to refresh a login grant once the time since its approval reaches the grant lifetime it read at start, and that a later refresh deletes every redeemed or revoked grant of that age.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation condition below is observed.

**Evidence**: `omnigent/server/routes/device_auth.py:522-525` returns `expired_token` once `now - approved_at` reaches the lifetime; `:123-156` make the lifetime `OMNIGENT_GRANT_MAX_LIFETIME_DAYS` whole days when that is a positive integer and 30 days otherwise; `:408` reads it once when the token router is mounted; `:288` and `omnigent/server/device_grant_store.py:586-640` purge aged grants at most every 300 s on a refresh; `device_auth.py:529-545` keeps a login grant's refresh token for its whole life; `:118` makes access tokens last 3,600 s, so workers refresh hourly.

#### Scenario: An upgrade changes the lifetime's rule

- **WHEN** an omnigent upgrade changes how the lifetime is computed, read or enforced, or stops purging aged grants
- **THEN** this assumption is void, and the 90-day lifetime and the purge-first deploy of this change must be re-derived from the new source

#### Scenario: The server is restarted with a longer lifetime

- **WHEN** the server starts with a lifetime longer than the age of a grant it has not yet purged
- **THEN** that grant becomes refreshable again, which is why every superseded grant is purged before the lifetime is raised

### Requirement: A106 — A login grant is revocable only by presenting its own token

It is true of omnigent 0.22.0, independent of what this fleet builds, that a login grant can be revoked only by presenting its refresh token or an access token naming it, so a grant whose tokens no holder keeps ends only at its lifetime.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation condition below is observed.

**Evidence**: `omnigent/server/routes/device_auth.py:582-610` is the only revocation route; the server has no administrative revocation, and the 0.22.0 CLI never calls `/oauth/revoke`, read on magnetite on 2026-11-14.

#### Scenario: omnigent gains administrative revocation

- **WHEN** an omnigent release lets an administrator revoke a grant by owner or by identifier
- **THEN** this assumption is void, and superseded grants can be revoked rather than purged before the lifetime is raised

### Requirement: A213 — apm deploys a package's `.apm/skills` children flat whatever plugin manifest sits beside them

It is true of apm 0.38.0 that a package whose `apm.yml` sits beside an `.apm/` directory is typed `apm_package` before any plugin-manifest rule applies, and that at project scope each child of its `.apm/skills/` is deployed flat under each target's skills root, with or without a root `plugin.json`.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: apm `models/format_detection.py:455-497` (an "eligible" `apm.yml` wins, read at the 0.38 checkout); on 2026-11-23 the composition built from a scratch copy of this repository with all 22 root `plugin.json` files removed emitted 177 skill directories in each tree, with `nix hash path` `sha256-YI99ZQcB/QhiCWYZqs1OMcs0yPuNkiLJTKT8ue+B8F0=` for both, equal to the composition with the files; a third-party consumer of the same tree received `nix-build-operations` and `planning-and-development` flat and byte-identical to their sources.

#### Scenario: Observed on 2026-11-23

- **WHEN** the composition and a third-party consumer install ran with apm 0.38.0 over groups that carry no plugin manifest
- **THEN** every first-party skill was deployed flat and byte-identical to its source

#### Scenario: apm changes its package typing or deployment

- **WHEN** an apm release types such a package otherwise, deploys it whole into `.agents/plugins/`, or deploys fewer than all children of `.apm/skills/`
- **THEN** this assumption is void, and the `first-party-skill-distribution` requirement `Build-time apm composition of first-party skills` and the `skill-marketplace-publication` requirement `An apm consumer installs every published plugin group` lose their discharge until the composition's tree comparison passes again

### Requirement: A214 — apm deploys a Claude-plugin dependency flat when the dependency selects its skills

It is true of apm 0.38.0 that, at project scope with the `claude` target, a dependency typed as a marketplace plugin with a `.claude-plugin/plugin.json` is deployed whole into `.agents/plugins/` unless its entry carries a `skills:` selection, which deploys the selected skills flat; and that the selection `["*"]` matches no skill.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: apm `claude_plugins/admission.py:465-511` (`plan_native_claude_plugin` returns no plan at project scope when a skill subset is set); on 2026-11-23 mattpocock/skills without a selection was deployed to `.agents/plugins/` and `tdd` was missing from `.claude/skills`; with its 25 skills listed the composition was byte-identical to apm 0.36.0's; `skills: ["*"]` failed with "Skill selection matched no available skills".

#### Scenario: Observed on 2026-11-23

- **WHEN** the composition ran with apm 0.38.0 and mattpocock/skills listed by skill name
- **THEN** its 25 skills were deployed flat and nothing was written under `.agents/plugins/`

#### Scenario: apm deploys a selected plugin whole, or accepts the wildcard

- **WHEN** an apm release deploys a dependency with a `skills:` selection into `.agents/plugins/`, or `["*"]` starts selecting every skill
- **THEN** this assumption is void, and the `third-party-plugin-dependency` requirement `A whole-plugin upstream is consumed through a skill list equal to its plugin manifest` loses its discharge (for the wildcard case, the explicit list may be replaced)

### Requirement: A215 — apm requires a version in every package manifest and inherits it into its marketplace files

It is true of apm 0.38.0 that installing a package whose `apm.yml` has no `version` fails ("Missing required field 'version'"), and that `apm pack` fills a local marketplace entry's version and description from the package's own `apm.yml` when the marketplace entry omits them, and omits `version` only when the package has none.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: on 2026-11-23 the composition with every group's `version: 0.0.0` removed failed for `agent-orchestration-and-meta-tooling` with that message; `apm pack --offline` over the root manifest with `packages[].version` removed wrote a file identical (`jq -S`) to the committed one; apm `marketplace/output_mappers.py` (`_apply_field_with_precedence` for local entries).

#### Scenario: Observed on 2026-11-23

- **WHEN** the composition and `apm pack` ran with apm 0.38.0 over the manifests described above
- **THEN** the version-free group failed to install and the version-free marketplace entries inherited `0.0.0`

#### Scenario: apm drops the requirement or stops inheriting

- **WHEN** an apm release installs a version-free package, or stops filling marketplace entries from the package manifest
- **THEN** this assumption is void, and the `skill-marketplace-publication-interface` requirement `Each fact about a plugin group is authored once` is re-examined: the group version may become removable, or the published list may need its descriptions back

### Requirement: A216 — apm's marketplace client reads the first of three marketplace files and accepts Claude-only fields

It is true of apm 0.38.0 and 0.36.0 that `apm marketplace add` reads `marketplace.json`, then `.github/plugin/marketplace.json`, then `.claude-plugin/marketplace.json`, the first present; that it reads both the Claude and the Copilot formats; and that it ignores the entry fields `skills` and `strict` and a missing `version`.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: apm `marketplace/client.py:97-101`; on 2026-11-23 a served copy of this repository holding only the Claude-ready `.claude-plugin/marketplace.json` registered 18 plugins and installed `nix-build-operations` and `planning-and-development` flat and byte-identical, and a copy also holding a Copilot-profile `.github/plugin/marketplace.json` registered 22 and installed those two and `agent-context-core`, under apm 0.38.0 and 0.36.0 (served through a `url.insteadOf` rewrite of an `https://` URL; apm refuses `file://` marketplace sources' relative paths).

#### Scenario: Observed on 2026-11-23

- **WHEN** a third-party consumer registered each served copy and installed from it
- **THEN** registration and installs succeeded as described

#### Scenario: apm changes its probe order or rejects the fields

- **WHEN** an apm release prefers `.claude-plugin/marketplace.json`, stops reading the Copilot format, or rejects an entry with `skills`, `strict` or no `version`
- **THEN** this assumption is void, and the `skill-marketplace-publication` requirement `An apm consumer installs every published plugin group` loses its discharge until the consumer checks pass again

### Requirement: A217 — Claude Code installs a manifest-free marketplace entry whose skills sit in a hidden directory

It is true of Claude Code 2.1.330 that a marketplace entry with a relative `source`, no `.claude-plugin/plugin.json` in that directory, `strict: false` and `skills: ["./.apm/skills"]` validates, installs, and lists each child of `.apm/skills/` as a skill of the plugin, from a local directory marketplace and offline.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: Claude's documentation describes a manifest-free entry as the plugin's manifest (`plugins/marketplace-reference.md:105`) and requires `skills` paths to start with `./` (`plugins-reference.md:392-394`), but neither allows nor forbids a hidden directory there; this assumption is an observation, not a documented promise.

**Evidence**: on 2026-11-23, with an isolated configuration directory, all 18 entries of the generated marketplace installed and listed 126 skills, each plugin's names equal to its `.apm/skills` children; the same install-and-count ran inside a Linux build sandbox on magnetite with no network.

#### Scenario: Observed on 2026-11-23

- **WHEN** Claude Code 2.1.330 installed every entry of the generated marketplace
- **THEN** every plugin listed exactly its group's skills

#### Scenario: Claude Code stops honouring the entry

- **WHEN** a Claude Code release rejects a hidden `skills` path or a manifest-free entry, or installs such a plugin with fewer skills than its directory holds
- **THEN** this assumption is void, and the `skill-marketplace-publication` requirement `A Claude user installs every skill group with all its first-party skills` loses its discharge until the skills move to the documented `skills/` layout

### Requirement: A218 — The Claude desktop app installs the same entries as Claude Code

It is true of the Claude desktop app as the operator used it on 2026-11-23 that its Add marketplace dialog, given a public GitHub repository name, lists, installs and shows every skill of a plugin laid out as in A217, at `modules/home/ai/plugins/<group>` depth.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: the desktop documentation names `skills/<name>/SKILL.md` and a `.claude-plugin/plugin.json` manifest for Chat and Cowork (`plugins/build.md:21,39,56`); this assumption is an observation, not a documented promise.

**Evidence**: the operator's test of `cameronraysmith/skills-marketplace-test` (commit 2542b08) on 2026-11-23: all three layouts tested, including the manifest-free entry with `skills: ["./.apm/skills"]` and `strict: false`, listed, installed and showed five skills. On the real repository with Claude 6.28899.6 (2f5fc5, 2026-11-20T22:01:14Z) on 2026-11-23, the operator added `cameronraysmith/vanixiets` (`main` 43a4ac7d): the dialog listed exactly 18 plugins, none `agent-context-*`, and the installed `nix-build-operations` and `planning-and-development` showed 5 and 16 skills, every skill of their `.apm/skills`. After those installs, on stibnite, `~/.claude/plugins/installed_plugins.json` and `enabledPlugins` in `~/.claude/settings.json` held no vanixiets entry: the desktop installs did not appear in Claude Code's plugin state on that machine (observed, not explained).

#### Scenario: Observed on 2026-11-23

- **WHEN** the operator added the test marketplace in the desktop app and installed each layout's plugin
- **THEN** each showed all five skills

#### Scenario: The desktop app stops honouring the entry

- **WHEN** a desktop release, re-tested by hand with the fixture repository `cameronraysmith/skills-marketplace-test` (add it as a marketplace, install each layout's plugin, count its skills), lists fewer skills than the plugin directory holds or refuses the entry
- **THEN** this assumption is void, and the `skill-marketplace-publication` requirement `A Claude user installs every skill group with all its first-party skills` loses its discharge for the desktop app

### Requirement: A219 — Claude versions a plugin without a declared version by its commit

It is true of Claude Code that a plugin's version comes from its plugin manifest, else its marketplace entry, else the commit of the marketplace's git source (`plugins/marketplace-reference.md`), so a plugin with no version anywhere installs at, and updates to, the marketplace's current commit, while `0.0.0` pins it.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: Claude Code 2.1.330 on 2026-11-23: a git marketplace without versions installed at `6832a512c2fe`, a local git checkout at `9b57e72a448b`, an entry with `0.0.0` at `0.0.0`, and an entry without version beside a root `plugin.json` with `0.0.0` at `0.0.0` (the root manifest was read although the documentation names only `.claude-plugin/plugin.json`). The desktop app, Claude 6.28899.6 (2f5fc5) on 2026-11-23: the `but` rename (#4188) reached `main` after the operator added `cameronraysmith/vanixiets`, and the version-free `version-control-and-forge` entry then offered "v2 · current" and "v1" in its Files tab, v2 holding `/.apm/skills/but/SKILL.md` (21 files): the app took a content change without any version change and numbered the versions itself (screenshot seen by the orchestrator). The "Version 0.0.0" on that page is the `but` skill's own frontmatter, not a marketplace version.

#### Scenario: Observed on 2026-11-23

- **WHEN** Claude Code installed plugins from marketplaces with and without versions
- **THEN** the installed versions were as listed

#### Scenario: Claude stops following commits

- **WHEN** a Claude release installs a version-free plugin as `unknown` from a git marketplace, or, re-tested by hand with `cameronraysmith/skills-marketplace-test` (push a skill edit without a version change, then check for updates), does not offer the newer commit as an update
- **THEN** this assumption is void, and the `skill-marketplace-publication` requirement `A Claude user follows the published skills without versions` loses its discharge

### Requirement: A220 — The skills CLI finds skills in the directories a root skills.sh.json lists

It is true of the skills CLI 1.9.0 that it walks each directory listed in the `paths` of a repository's root `skills.sh.json` three levels deep and lists every skill found there by its frontmatter `name`.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: the vercel-labs/skills 57217cf source (`src/skills.ts:261-319`, `src/constants.ts:6`, `src/skills-sh-config.ts:20-61`: the search root at depth 1, the default containers, and the `skills.sh.json` paths to depth 3) and the 2026-11-23 runs (`logs/s5-npx-skills-proof-*`).

#### Scenario: Observed on 2026-11-23

- **WHEN** skills 1.9.0 listed this repository at `main` c8b35ddb, which has no `skills.sh.json`, then a copy with the generated file listing the 18 `.apm/skills` directories, then a copy whose file lists only `./modules/home/ai/plugins`
- **THEN** it found no skills, then the 126 first-party skills and none of the remote ones (`--skill openspec-explore` installed that skill alone), then no skills

#### Scenario: The skills CLI stops reading skills.sh.json

- **WHEN** a skills release pinned by `llm-agents` lists fewer skills than the first-party directories in the `skills-cli-discovery` check, or `npx skills add cameronraysmith/vanixiets --list` from GitHub does
- **THEN** this assumption is void, and the `skill-marketplace-publication` requirement `A skills CLI user installs each first-party skill` loses its discharge

### Requirement: A243 — Perses 0.55.1 answers whoami only from a stored user record that carries no permission

It is true of Perses 0.55.1, independent of what this fleet builds, that a sign-in writes a user record under `users/`, that `whoami` answers 401 without it, and that a record holds no permission: only guest permissions, role bindings, global role bindings and claim mappings grant one.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

**Evidence**: read at v0.55.1: `internal/api/impl/auth/service.go:94-129` writes the record at sign-in; `internal/api/impl/v1/user/endpoint.go:96-104` and `internal/api/authorization/native/native.go:184-196` answer `whoami` from it; `pkg/model/api/v1/user.go:43-48` holds names, a native password hash and provider identities; `internal/api/authorization/native/permissions.go:106-144` grants permissions through role bindings and global role bindings only; the container runtime test's subtest "4: after a restart a planted view is gone and a sign-in record is kept" is its monitor.

#### Scenario: A Perses upgrade changes where a session's user comes from

- **WHEN** the container runtime test finds a session whose user record was kept answered 401 by `whoami` after a restart, or a Perses release adds a permission to the user record
- **THEN** this assumption is void for that version, and the `fleet-dashboard-interface` requirement `Committed files are the only source of views and datasources` loses its discharge until the wipe or the assumption is restated

### Requirement: A300 — clan's ZeroTier controller authorises its external members in the order its settings list them

It is true of clan-core's ZeroTier service at the revision this repository locks, independent of what this fleet builds, that the controller writes its `allowedIps` setting, in list order and ahead of the clan-managed members' addresses, into the script that authorises members; the set decides who is admitted, the order only the script's text.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: clan-core `clanServices/zerotier/default.nix:173` declares `allowedIps`; `:241` sets `allHostIPs = settings.allowedIps ++ networkIps`; `:338` maps `allHostIPs` into the script text (read 2026-11-26 in the store copies of clan-core present on stibnite; the locked revision is `78d5de23`, to be re-read at apply).

#### Scenario: Read at the source on 2026-11-26

- **WHEN** the lines above were read on 2026-11-26
- **THEN** the setting, its concatenation and its rendering in list order were as stated

#### Scenario: clan changes how the controller uses the list

- **WHEN** a clan-core update stops rendering `allowedIps` into the controller's script, sorts it, or admits members by some other setting
- **THEN** this assumption is void; the `fleet-host-registry` requirement `The overlay network controller admits exactly the externally joined members` loses its discharge until the derivation of the list is restated against the new service

### Requirement: A301 — The module system's type errors and lib.assertMsg fail with a catchable throw

It is true of nixpkgs' `lib` at the revision this repository locks, independent of what this fleet builds, that a definition not matching its option's type and a failed `lib.assertMsg` both fail by `builtins.throw`, which `builtins.tryEval` catches, rather than by `abort` or a bare `assert`, which it does not.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: nixpkgs `lib/modules.nix` raises "A definition for option … is not of type …" with `throw` (`:1434`, `:1443` at the locked revision `bd5b7d01`, read 2026-11-27); `lib.assertMsg pred msg` is `pred || builtins.throw msg`.

#### Scenario: Read at the source on 2026-11-26

- **WHEN** the definitions above were read on 2026-11-26
- **THEN** both failures were `throw`

#### Scenario: nixpkgs changes how a type error fails

- **WHEN** a nixpkgs update makes a type error or `assertMsg` fail by `abort` or an uncatchable error, which the `unclassifiedIets` mutant of `checks.x86_64-linux.nix-eval-jobs-iets` shows by failing evaluation instead of being reported
- **THEN** this assumption is void; the `fleet-host-registry` requirement `A host whose memory cannot be read is reported, never silently classified` loses its discharge until the report reads memory without relying on `tryEval`

### Requirement: A302 — clan's inventory makes a machine a member of a service role when it is named in the role or carries one of its tags, and the tag all matches every machine

It is true of clan-core's inventory at the revision this repository locks, independent of what this fleet runs, that an instance's role has as members the machines named under its `machines` and every inventory machine carrying any tag listed under its `tags`, with the tag `all` matching every inventory machine.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: clan-core's own inventory tests declare `roles.peer.tags.all = { }` to place every machine in a role (`lib/inventory/distributed-service/tests/default.nix:267,321`, read 2026-11-26); `modules/lib/fleet-topology.nix:89-98` restates the rule and its committed topology files agree with the deployed roles. clan-core resolves each role with `clanLib.inventory.resolveTags` (`lib/inventory/default.nix:15`), called from `modules/clan/distributed-services.nix:46` at the locked revision `78d5de23`, which unions the role's named machines with the inventory machines carrying each of its tags. `checks.x86_64-linux.inventory-members-agree` compares that resolution with the repository's restatement for every inventory instance and role, and is this assumption's monitor.

#### Scenario: Read on 2026-11-26

- **WHEN** clan-core's inventory tests and fleet-topology's rule were read on 2026-11-26
- **THEN** both agreed with the rule as stated

#### Scenario: clan changes role resolution

- **WHEN** a clan-core update adds a membership source (for example tags matched by pattern), drops `all`, or lets a role exclude a tagged machine
- **THEN** this assumption is void; the `fleet-host-registry` requirement `Membership in a service role is decided by one rule` loses its discharge until the resolver is restated against clan's new rule

#### Scenario: the equivalence check fails on the fleet

- **WHEN** `checks.x86_64-linux.inventory-members-agree` reports a mismatch in its `fleet` case after a clan-core update, with the repository's restatement unchanged
- **THEN** this assumption is void for the new revision; the `fleet-host-registry` requirement `Membership in a service role is decided by one rule` loses its discharge until the restatement agrees with clan's resolution again

### Requirement: A303 — Each cloud machine type the fleet uses has a fixed memory

It is true of Hetzner Cloud and Google Compute Engine, independent of what this fleet builds, that a server of a given machine type has a fixed amount of memory: `cx43` 16 GiB, `ccx23` 16 GiB, `cx53` 32 GiB, `e2-standard-8` 32 GiB, `n1-standard-8` 30 GiB.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: the memory each host's registry entry carried on 2026-11-26 beside its type (`modules/lib/hosts.nix:168-172`), which for cinnabar and magnetite was read on the running server, and the providers' published type tables.

#### Scenario: Recorded on 2026-11-26

- **WHEN** the registry's figures and the providers' tables were compared on 2026-11-26
- **THEN** each type had the memory stated

#### Scenario: A provider changes a type, or a host reports other memory

- **WHEN** a provider redefines a type's memory, or a cloud host's measured total memory differs from its type's figure by more than rounding
- **THEN** this assumption is void; the `fleet-host-registry` requirement `A cloud host's memory follows from its cloud machine type` loses its discharge until the table is corrected

### Requirement: A304 — A clan machine key exists in the repository exactly for the hosts enrolled with clan

It is true of this repository as clan manages it, independent of what this change builds, that clan writes a host's machine key under `sops/machines/<name>` when the host is enrolled and that no other step writes there, so the directory's presence tells whether a machine has taken the name.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: on 2026-11-26 `sops/machines/` held every NixOS and darwin host except blackphos, plus `gcp-vm`, which is not a fleet host; blackphos's tincr peer and collector rows already treat it as a reserved name with no machine; `modules/lib/commit-signing.nix:183` tests the same directory.

#### Scenario: Read on 2026-11-26

- **WHEN** `sops/machines/` was listed on 2026-11-26
- **THEN** it held the hosts stated

#### Scenario: clan moves or stops writing machine keys

- **WHEN** a clan-core update stores machine keys elsewhere, or a host gets a key without being enrolled (or the reverse)
- **THEN** this assumption is void; the `fleet-host-registry` requirement `Enrolment and cloud server are independent, and a host whose server exists is built` loses its discharge for the enrolled fact until it is read from clan's new location

### Requirement: A305 — A configuration's result depends on its option values, not on which module defines them

It is true of the NixOS and nix-darwin module systems, independent of what this fleet builds, that moving a definition of an option, at the same priority and with the same value, from one module of a configuration to another leaves the evaluated configuration and its derivation unchanged.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: the module system merges definitions by priority and value; a definition's file is used only in error messages and `options.<o>.files`, which no system derivation reads. The before/after drvPath diff of this change's commits observes it for `nixpkgs.hostPlatform`.

#### Scenario: Observed by the drvPath diff

- **WHEN** the before/after drvPath diff runs over a commit that moves `nixpkgs.hostPlatform` from host modules to the module that composes them
- **THEN** no NixOS or darwin system drvPath differs

#### Scenario: A derivation reads where an option was defined

- **WHEN** the diff shows a system drvPath difference after a move that changed no value, for example because a manual or a declaration list built into the system records definition files
- **THEN** this assumption is void; the `fleet-host-registry` requirement `Each fact about a fleet host is recorded once` keeps its discharge only after the difference is explained and declared

### Requirement: A310 — A derivation path names its build recipe, and the same recipe builds the same thing only where builds are sandboxed

It is true of Nix, independent of this fleet, that a derivation's path is computed from its builder, arguments, environment and inputs, so the same derivation path describes the same build; and that a build reproduces from it only as far as its sandbox keeps it from reading anything else, which darwin's default does not.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Reason**: input-addressed derivations are named by a hash of the derivation's contents; fixed-output derivations also carry their expected output hash; nix-darwin hosts build with the sandbox off unless `sandbox = true` is set.

**Evidence**: the Nix reference manual's store-path and derivation chapters; `nix config show sandbox` on a darwin host of the fleet, to be read at apply time and recorded in the baselines note.

#### Scenario: Read on 2026-11-26

- **WHEN** the Nix manual's derivation chapter was read on 2026-11-26
- **THEN** the store path of a derivation was a function of its contents as stated

#### Scenario: A derivation path stops naming the build

- **WHEN** the fleet adopts impure derivations, a Nix release names derivations by something other than their contents, or a darwin host is found building a derivation whose output differs between two builds of the same path
- **THEN** this assumption is void; the `refactor-identity-oracle` requirement `A refactor changes no derivation it did not declare` no longer shows that an unchanged derivation means an unchanged build, for the affected derivations

### Requirement: A311 — A commit-pinned flake reference evaluates exactly the committed tree

It is true of Nix's `git+file` flake fetcher that a reference with `?rev=<commit>` evaluates the tree recorded in that commit, with its `flake.lock`, and nothing from the working copy, and that pure evaluation denies the evaluation access to the environment, the current system and files outside the flake.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: the Nix manual's flake reference section (`git` fetcher, `rev` attribute); `modules/apps/nix-eval-jobs-identity.sh:53`, which evaluates `git+file://$repo?rev=$rev`.

#### Scenario: Read on 2026-11-26

- **WHEN** the flake reference documentation and the existing identity app were read on 2026-11-26
- **THEN** a `rev`-pinned `git+file` reference fetched only the committed tree

#### Scenario: Working-copy state leaks in

- **WHEN** an evaluation of a `rev`-pinned reference is observed to depend on an uncommitted file, an environment variable or the evaluating host's system, for example through `--impure` or a default of `builtins.currentSystem` being reached
- **THEN** this assumption is void; the `refactor-identity-oracle` requirements lose their discharge for the attributes so affected, since their derivations depend on more than the two commits

### Requirement: A312 — Stock Nix's work counts are reproducible for one expression and evaluator; its time is not

It is true of stock Nix's evaluation statistics that, for the same expression, commit and evaluator binary, the thunk count is identical between runs and the total allocation nearly so, while CPU and wall time vary with the host's other load, its caches and the store's state.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: `logs/cross-host-eval-cost-b-20261126-174313.stats.json` and `-b2-20261126-174337.stats.json`, the stibnite toplevel evaluated twice on 2026-11-26: `nrThunks` 24,376,302 in both, `gc.totalBytes` 3,148,532,208 and 3,148,547,760, `cpuTime` 10.97 s and 10.70 s.

#### Scenario: The two stibnite runs

- **WHEN** the two runs above were compared
- **THEN** thunks were equal, allocation differed by under 0.001 %, and CPU time by 2.5 %

#### Scenario: Work counts drift between identical runs

- **WHEN** two cost measurements of the same expression, commit and evaluator binary differ in thunk count
- **THEN** this assumption is void; the `refactor-identity-oracle` requirement `An evaluation-cost claim rests on alternating cost measurements against a recorded baseline` must rest on more than two cost measurements per commit before work counts alone separate the commits

### Requirement: A313 — The command name `nix` can resolve to an alternative evaluator

It is true of this fleet's hosts that the command a person or agent types as `nix` can be iets' classic mode, which evaluates some subcommands itself and hands the rest to the real Nix, while the real Nix stays reachable as `nix-stock`; and that `nix-eval-jobs` can be iets with the stock tool beside it as `nix-eval-jobs-stock`.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: `modules/README.md` (the iets and classic-mode paragraphs, read 2026-11-26); `justfile:4-6` (`nix_stock`); `modules/apps/nix-eval-jobs-identity.sh:38-41`.

#### Scenario: Read on 2026-11-26

- **WHEN** the README and the recipes were read on 2026-11-26
- **THEN** `nix` on stibnite could be classic mode and `nix-eval-jobs` could be iets, with the stock tools under their `-stock` names

#### Scenario: The names move

- **WHEN** a host's PATH changes which program answers to `nix`, `nix-stock`, `nix-eval-jobs` or `nix-eval-jobs-stock`
- **THEN** this assumption is void; cost measurements and comparisons recorded before and after the move are not comparable until the evaluator they used is re-established from the recorded binary path

### Requirement: A320 — clan reads a public var's value as the committed file, untrimmed, at a path fixed by machine, generator and file

It is true of clan-core at the locked revision 78d5de23, independent of what this fleet builds, that an `in_repo` public vars file's value is the untrimmed contents of `<directory>/vars/per-machine/<machine>/<generator>/<file>/value`, or of `<directory>/vars/shared/<generator>/<file>/value` for a shared generator.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: clan-core 78d5de23, `nixosModules/clanCore/vars/public/in_repo.nix:14-21` (`flakePath = settings.directory + "/vars/${rel_dir}/${name}/value"`; `value = readFile flakePath` when the file exists). The value of each NixOS host's `openssh` public key, forced on 2026-11-26, ends in `" \n"` (`logs/cross-host-eval-cost-c-20261126-174313.log`), and each committed `vars/per-machine/<h>/openssh/ssh.id_ed25519.pub/value` ends in a newline.

#### Scenario: Read at the source and forced on 2026-11-26

- **WHEN** the file above was read and the six NixOS hosts' `openssh` public values were forced on 2026-11-26
- **THEN** the path form and the untrimmed read were as stated, and each value equalled its committed file byte for byte

#### Scenario: Secret files and recipients share the layout

- **WHEN** the committed tree of a secret vars file is read at that revision
- **THEN** its encrypted contents sit at the same location with `secret` in place of `value`, and its recipients at `machines/<m>`, `users/<u>` and `groups/<g>` beside it

#### Scenario: clan changes the public store

- **WHEN** a clan-core update moves the public value file, renames `rel_dir`'s form, trims the value, or makes `in_repo` no longer the public store; the own-host host-key obligation failing on every NixOS host at once is how this shows
- **THEN** this assumption is void; the `host-configuration-independence` requirement `Each host takes other hosts' host keys from the keys the fleet pins` and the `host-configuration-independence-interface` requirements on `flake.lib.vars` and `flake.lib.hostKeys` lose their discharge until the accessor is restated against the new layout

### Requirement: A321 — The sshd service's host key generator is per machine and its public half is public

It is true of clan-core's sshd service at the locked revision, independent of what this fleet builds, that it declares a vars generator `openssh` with a secret file `ssh.id_ed25519` and a public file `ssh.id_ed25519.pub`, without `share`, produced by `ssh-keygen -t ed25519 -N "" -C ""`, and that the host's sshd presents that key.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: clan-core 78d5de23, `clanServices/sshd/default.nix:29-31` (the host key path) and `:41-51` (the generator).

#### Scenario: Read at the source on 2026-11-26

- **WHEN** the sshd service was read on 2026-11-26
- **THEN** the generator's name, files, absence of `share` and key type were as stated

#### Scenario: The sshd service changes its generator

- **WHEN** a clan-core update renames the generator or its files, shares it across machines, or makes sshd present a different key
- **THEN** this assumption is void; `flake.lib.hostKeys` may read a file sshd no longer presents, and the `host-configuration-independence` requirement `A NixOS host whose configuration presents a host key other than its pinned one fails before deploy` loses its discharge until the obligation is restated against the new generator

### Requirement: A322 — A committed file reads the same through a repository path and through the flake source string

It is true of Nix as this fleet evaluates it that `readFile`, `pathExists` and `hashFile` on a file of this repository give the same result whether it is named by a path relative to a module file or by the string `"${self}/<relative path>"`, and that interpolating such a path into a string copies only that file into the store.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: observed 2026-11-27. The flake source is a store path without references, so neither form carries a string context; `just drv-diff 390f72f0c809 bbb7c5ccc978` (`logs/drv-diff-390f72f0c809-bbb7c5ccc978-20261127T033555Z`, re-judged `report.20261127T035524Z`, exit 0) found every system, home and vm-test drvPath unchanged across six readers that moved from the string form to the path form.

#### Scenario: The drvPath diff is taken

- **WHEN** the before/after drvPath diff of every system, home and check output is taken across a change that switches readers between the two forms
- **THEN** an empty diff confirms this assumption for the forms that change used

#### Scenario: The two forms diverge

- **WHEN** a drvPath moves at a site whose only change was the form of the name, or a Nix update gives `readFile` of a source-tree string a store context
- **THEN** this assumption is void; the `host-configuration-independence-interface` requirement `Every reader of the committed vars tree uses one accessor and keeps its read` loses its discharge for that site until the site is restored to its previous form

### Requirement: A323 — The evaluation cost of other hosts' configurations on stibnite, measured 2026-11-26

It is true of the fleet at revision 53c949b30, measured on stibnite on 2026-11-26 with one fresh evaluation per figure, independent of this change, that the four evaluations in the scenario below cost the CPU time, thunks and bytes allocated stated there.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: `logs/cross-host-eval-cost-{b,b2,base-host,c,d}-20261126-*.stats.json` (`cpuTime`, `nrThunks`, `gc.totalBytes`). Differences between these figures are upper bounds on any saving, because the parts of the work may overlap.

#### Scenario: Measured on 2026-11-26

- **WHEN** the five stats files were read on 2026-11-26
- **THEN** they gave:
  - stibnite's toplevel derivation: 10.97 s of CPU, 24,376,302 thunks, 3,148,532,208 bytes (a repeat gave 10.70 s with the same thunk count);
  - stibnite's host-only baseline: 0.39 s, 681,965 thunks, 138,745,408 bytes;
  - forcing stibnite's `programs.ssh.knownHosts`: 1.37 s, 4,402,939 thunks, 562,100,704 bytes;
  - forcing magnetite's `stibnite-agent-session` public value alone: 0.57 s, 1,182,490 thunks, 176,070,096 bytes.

#### Scenario: The baseline moves before the after-measurement

- **WHEN** the before-measurement this change takes at its parent revision differs from these figures by more than run-to-run variance
- **THEN** this assumption is void as the comparison point; the `host-configuration-independence-interface` requirement `The evaluation saving is measured, not inferred` is discharged against the parent-revision measurement instead

### Requirement: A330 — In the locked nixpkgs, allowUnfree and permittedInsecurePackages only decide whether evaluating a marked package throws

It is true of nixpkgs at the locked revision that `allowUnfree` and `permittedInsecurePackages` are read only by the meta check, which throws on a rejected package and returns an accepted one unchanged. Neither enters a derivation's inputs, so instances differing only in them give equal derivations for every package both accept.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: nixpkgs `2074cc672349f14240fb7ea90d509e0b643e9dd4`, read 2026-11-26. `pkgs/stdenv/generic/check-meta.nix:78` reads `allowUnfree`; `:211-214` turns `permittedInsecurePackages` into `allowInsecurePredicate`; `:622-650` (`handle`) either throws `Refusing to evaluate package …`, calls `handleEvalIssue`, or passes, and returns nothing that `make-derivation.nix` adds to the derivation's attributes.

#### Scenario: Read at the source on 2026-11-26

- **WHEN** the files above were read at the locked revision on 2026-11-26
- **THEN** the two keys fed only the validity check and its error path

#### Scenario: nixpkgs makes either key affect a derivation

- **WHEN** a nixpkgs update makes `allowUnfree` or `permittedInsecurePackages` change a derivation's attributes (for example by selecting a different source or build flag), which the cross-revision identity oracle shows as a difference in a `vmTests` or check attribute whose only change is its package set
- **THEN** this assumption is void; every `fleet-package-set-interface` requirement that names A330 loses its claim that the attributes moved to the fleet package set keep their derivations, and each differing attribute is re-examined

### Requirement: A331 — An attribute nothing reads is never evaluated, so an import of a derivation's output bound to it is never built

It is true of the Nix language, in stock Nix and the alternative evaluator alike, that an attribute's value is computed only when demanded. An `import` of a derivation's output bound to an overlay attribute nothing reads therefore triggers no build during evaluation, and removing that attribute changes no other attribute's derivation.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: the Nix reference manual's description of lazy evaluation and of import from derivation, which happens "when the result is needed"; `modules/nixpkgs/overlays/channels.nix:41-45` binds `patched = import (prev.applyPatches { … }) …`, and `rg '\.patched\b' modules pkgs` found no reader on 2026-11-26.

#### Scenario: Read on 2026-11-26

- **WHEN** the overlay and its readers were searched on 2026-11-26
- **THEN** no expression in `modules/` or `pkgs/` read `patched`

#### Scenario: An evaluator forces overlay attributes eagerly

- **WHEN** an evaluator, or a tool run over the flake, such as one that walks every `legacyPackages` attribute, forces `patched` and builds its source during evaluation
- **THEN** this assumption is void; the `fleet-package-set-interface` requirement "The channels overlay offers no patched channel" no longer rests on removing dead code alone, and the removal's drvPath neutrality is re-checked

### Requirement: A332 — An evaluation-time assertion leaves the asserted value's derivation unchanged

It is true of the Nix language that `assert c; e` evaluates to `e` when `c` holds, and fails evaluation otherwise. `lib.assertMsg` returns `true` or throws. A derivation guarded by passing assertions therefore has the same derivation path as the unguarded one.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: the Nix reference manual's language section on assertions; `nixpkgs/lib/asserts.nix` (`assertMsg = pred: msg: pred || throw msg`) at the locked revision.

#### Scenario: Read on 2026-11-26

- **WHEN** the manual and `lib/asserts.nix` were read on 2026-11-26
- **THEN** an assertion returned its body unchanged

#### Scenario: Wiring changes a derivation

- **WHEN** the cross-revision identity oracle shows a machine check or a judge fixture check whose drvPath changed in a revision that changed only how its assertions are wired
- **THEN** this assumption is void for that construction; the `fleet-obligation-registry-interface` requirements "Every machine check asserts every judge registered for its class" and "A judge-over-fixtures check reports each wrong case" lose their unchanged-derivation discharge until the cause is found

### Requirement: A231 — OmniGraph admits one writer process per cluster and serves no read replicas

It is true of OmniGraph 0.16.0, independent of what this fleet builds, that one mutation-capable writer process may hold a cluster at a time, that read replicas and overlapping writers are not a supported topology, and that a cluster may live on a local filesystem, on S3-compatible object storage, or on Azure in preview.
Any requirement relying on this SHALL name it and SHALL lose its discharge once the condition below is observed.

**Evidence**: OmniGraph `docs/user/deployment.md` at v0.16.0, "Writer topology" and introduction.

#### Scenario: the assumption drifts
- **WHEN** a release supports read replicas or several writers
- **THEN** this assumption is void, and `graph-store` requirement `Graph data lives on the disk of the host that serves it` loses its discharge

### Requirement: A232 — A local OmniGraph cluster lock is a file that outlives a crash and that force-unlock removes by id alone

It is true of OmniGraph 0.16.0, independent of what this fleet builds, that a local root's lock file `__cluster/lock.json` records `version`, `lock_id`, `operation`, `created_at` and `pid` and nothing of host or boot, survives a kill, blocks every start and is never taken over, and that `cluster force-unlock <id>` removes it on a matching id without checking its holder.
Any requirement relying on this SHALL name it and SHALL lose its discharge once the condition below is observed.

**Evidence**: Crash probe on stibnite against the packaged 0.16.0 binary (2026-11-26): kill left the lock naming the dead pid, restart refused with `state_lock_held` in about 0.17 s, `force-unlock` with a live server's id removed its lock; leases apply only to S3 roots; the file is created only if absent; source `state_lock.rs:83-90,330`, `store.rs:1303`, `admission.rs:624`; `docs/user/operations/storage-failures.md:120-126`.

#### Scenario: the assumption drifts
- **WHEN** a release takes over a stale local lock itself, adds or removes a field of the record, or checks the holder in `force-unlock`
- **THEN** this assumption is void, and `graph-store` requirements `The graph store recovers from its own crash without a person`, `The graph store refuses to clear a writer claim it cannot prove stale` and `Graph data can be restored to identical answers` lose their discharge

### Requirement: A233 — An OmniGraph commit is whole or absent after a kill

It is true of OmniGraph 0.16.0 on a local root, independent of what this fleet builds, that a server killed during writes leaves each load either wholly committed or absent, and that the next start serves the committed state.
Any requirement relying on this SHALL name it and SHALL lose its discharge once the condition below is observed.

**Evidence**: Crash probe trials 1-5 (2026-11-26): five kills during concurrent loads; counts above baseline were always whole batches; one acknowledged-reply loss counted one extra committed row.

#### Scenario: the assumption drifts
- **WHEN** a restarted server serves a partial load, or fails to open a graph after a kill
- **THEN** this assumption is void, and `graph-store` requirement `The graph store recovers from its own crash without a person` loses its discharge

### Requirement: A234 — A file-by-file copy of a live OmniGraph root may not open, and every copy carries the lock

It is true of OmniGraph 0.16.0, independent of what this fleet builds, that a copy of a local root taken file by file while its server writes may reference files the copy lacks and fail to open, that a copy of a frozen state opens consistently, and that any copy carries the lock of the server it was taken from.
Any requirement relying on this SHALL name it and SHALL lose its discharge once the condition below is observed.

**Evidence**: Crash probe experiment 6 (2026-11-26): `cp -a` under write load opened 2 times of 8; copies with the server stopped by SIGSTOP opened 8 of 8; every copy carried `lock.json`. OmniGraph `docs/user/deployment.md`, "Upgrade and backup": back up the whole root.

#### Scenario: the assumption drifts
- **WHEN** a release documents a consistent online copy of a live root
- **THEN** this assumption is void, and the reason given by `graph-store` requirement `Graph data is copied off its host every night from an instant image` for forbidding file copies is void, and that requirement is reviewed

### Requirement: A235 — A ZFS snapshot is an instant read-only image that lives on its pool

It is true of OpenZFS, independent of what this fleet builds, that a snapshot captures a dataset atomically at one instant, is read-only and reachable under the dataset's `.zfs/snapshot/<name>`, and lives on the same pool and disks as the dataset, so it is lost with them.
Any requirement relying on this SHALL name it and SHALL lose its discharge once the condition below is observed.

**Evidence**: zfs-snapshot(8); magnetite's single disk (`modules/machines/nixos/magnetite/disko.nix`).

#### Scenario: the assumption drifts
- **WHEN** a graph backup made from a snapshot fails to open after restore while the frozen-copy case of A234 holds
- **THEN** this assumption is void, and `graph-store` requirements `Graph data is copied off its host every night from an instant image`, `Graph data can be restored to identical answers` and `Local snapshots stay available` lose their discharge

### Requirement: A236 — An R2 bucket's location is fixed when its name is first created

It is true of Cloudflare R2, independent of what this fleet builds, that a bucket's location hint applies only when the bucket is first created and cannot be changed later, so `sciexp` stays in eastern North America (`location = "enam"`).
Any requirement relying on this SHALL name it and SHALL lose its discharge once the condition below is observed.

**Evidence**: https://developers.cloudflare.com/r2/reference/data-location; `modules/terranix/cloudflare.nix`.

#### Scenario: the assumption drifts
- **WHEN** R2 offers moving an existing bucket
- **THEN** this assumption is void, and the latency reason in `graph-store` requirement `Graph data lives on the disk of the host that serves it` is reviewed

### Requirement: A237 — Hetzner Object Storage does not document conditional writes on unversioned buckets

It is true of Hetzner Object Storage as documented on 2026-11-26, independent of what this fleet builds, that conditional PUT and DELETE on versioned buckets are listed as unsupported, that unversioned buckets are not addressed, that storage is HDD-backed, and that its FAQ advises against many objects under 1 MB, frequent small reads and writes, and latency-sensitive use.
Any requirement relying on this SHALL name it and SHALL lose its discharge once the condition below is observed.

**Evidence**: https://docs.hetzner.com/storage/object-storage/supported-actions/ and …/faq/general/.

#### Scenario: the assumption drifts
- **WHEN** Hetzner documents `If-None-Match` and `If-Match` PUT on unversioned buckets and an SSD tier
- **THEN** this assumption is void, and the rejection of Hetzner Object Storage recorded with `graph-store` requirement `Graph data lives on the disk of the host that serves it` is reviewed

### Requirement: A238 — OmniGraph exposes readiness publicly and per-graph state only to a bearer token, and no metrics

It is true of OmniGraph 0.16.0, independent of what this fleet builds, that it serves no metrics endpoint, that `GET /readyz` needs no token and reports readiness and graph counts by state without graph names, and that `GET /graphs/{id}/snapshot` needs a bearer token and reports a graph's entity counts, manifest version and storage format.
Any requirement relying on this SHALL name it and SHALL lose its discharge once the condition below is observed.

**Evidence**: OmniGraph `crates/omnigraph-server/src/http_operations.rs:196-222`, `handlers.rs:62-226`, `omnigraph-api-types/src/lib.rs:447-468,2396-2440` (read on `main` after v0.16.0); `/readyz` answers 200 also when degraded, so a reader must use the counts; `modules/lib/omnigraph-readiness.nix` parses `/readyz`.

#### Scenario: the assumption drifts
- **WHEN** a release renames a readiness field, adds a metrics endpoint, or moves the snapshot read behind another action
- **THEN** this assumption is void, and `graph-store` requirements `The operator learns when the graph store is not serving` and `The graph store's state is visible on a dashboard` lose their discharge

### Requirement: A239 — OmniGraph's trace exporter trusts only public certificate authorities

It is true of OmniGraph 0.16.0, independent of what this fleet builds, that it exports OpenTelemetry traces only, over OTLP HTTP with `reqwest-rustls-webpki-roots`, so an HTTPS collector signed by a private authority fails verification.
Any requirement relying on this SHALL name it and SHALL lose its discharge once the condition below is observed.

**Evidence**: OmniGraph `crates/omnigraph-server/Cargo.toml:36-40`; `docs/user/operations/observability.md`.

#### Scenario: the assumption drifts
- **WHEN** a release accepts a configured certificate authority
- **THEN** this assumption is void, and the reason this fleet exports no OmniGraph traces is void and is reviewed

### Requirement: A240 — omnigraph cleanup runs only directly against storage

It is true of OmniGraph 0.16.0, independent of what this fleet builds, that `omnigraph cleanup` runs only as a direct writer, needs the cluster's lock and so the server stopped, and is destructive.
Any requirement relying on this SHALL name it and SHALL lose its discharge once the condition below is observed.

**Evidence**: OmniGraph `docs/user/operations/maintenance.md`, `docs/user/operations/recorded-operations.md:60-66`.

#### Scenario: the assumption drifts
- **WHEN** a release runs cleanup through the server
- **THEN** this assumption is void, and the reason this fleet schedules no cleanup is void and is reviewed

### Requirement: A241 — systemd 262 id-maps a DynamicUser state directory and hands a static user's root-owned one to that user

It is true of systemd 262, independent of what this fleet builds, that a `DynamicUser` unit's state directory is moved into `/var/lib/private` behind a symlink and, owned by root or `nobody`, id-mapped, which fails with a mount below it, and that a static-user unit moves it back out and chowns a root-owned one to that user at start.
Any requirement relying on this SHALL name it and SHALL lose its discharge once the condition below is observed.

**Evidence**: systemd.exec(5), `StateDirectory=`; systemd v262 `src/core/exec-invoke.c` `setup_exec_directory` (the private migration, the `nobody` and root-owned id-mapping branch, `path_chown_recursive`) and `src/core/namespace.c`; observed on magnetite 2026-11-26: `/var/lib/omnigraph -> private/omnigraph`; runtime test 2026-11-26: every omnigraph unit failed with `Failed to create an id-mapped mount: Device or resource busy` while a dataset was mounted at `/var/lib/private/omnigraph/clusters`; `vmTests.x86_64-linux.omnigraph-state-directory-transitions` (2026-11-26): the private directory moved back out at the first static-user start and stayed `65534:65534` behind an id-mapped mount, a root-owned dataset at `/var/lib/omnigraph` was chowned to the static user, and a `DynamicUser` start with that dataset mounted failed with status 238/STATE_DIRECTORY.

#### Scenario: the assumption drifts
- **WHEN** a systemd release leaves the state directory of a static-user unit behind the `/var/lib/private` symlink, leaves a root-owned one owned by root, or id-maps it
- **THEN** this assumption is void, and `graph-store` requirements `Graph data lives on the disk of the host that serves it` and `The storage location is chosen per host, and switching back serves what the bucket held` lose their discharge

### Requirement: A242 — omnigraph optimize run directly against a local root leaves its admission lock behind

It is true of OmniGraph 0.16.0, independent of what this fleet builds, that `omnigraph optimize` run directly against a local root exits with its cluster admission lock still in `__cluster/lock.json`, so that every later writer and server start meets `state_lock_held` until `cluster force-unlock` of that id.
Any requirement relying on this SHALL name it and SHALL lose its discharge once the condition below is observed.

**Evidence**: runtime test of 2026-11-26 against the packaged 0.16.0 binary: `omnigraph optimize --graph <first>` logged `cluster admission retained … use exact-ID cluster force-unlock; command completion alone does not release this lock`, and the next `omnigraph` command on the root failed with `[state_lock_held]`.

#### Scenario: the assumption drifts
- **WHEN** a release releases the admission lock when a direct `optimize` completes
- **THEN** this assumption is void, and the reason `graph-store-interface` requirement `Optimize is not enabled on a local root` forbids the optimize timer is void and is reviewed

### Requirement: A340 — home-manager gives every home of a host one shallowly merged set of special arguments

It is true of home-manager at the revision this repository locks, independent of what this fleet builds, that `home-manager.extraSpecialArgs` is typed `attrs`, merged by shallow update with the later definition winning, and passed to every home-manager user of the host.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: the `extraSpecialArgs` option in home-manager's `nixos/common.nix`, and `types.attrs`' merge in nixpkgs `lib/types.nix`; both are read at the locked revisions at apply (task 1.4) and cited there with their lines. The two writers on stibnite, blackphos, argentum and rosegold (design Context) are why the value there is order-dependent.

#### Scenario: Read at the source at apply

- **WHEN** the option and the type's merge are read at the locked revisions
- **THEN** the option is host-wide and the merge is a shallow update, later definition winning

#### Scenario: home-manager makes special arguments per user

- **WHEN** a home-manager update lets each `home-manager.users.<name>` carry special arguments of its own, or changes the merge of `extraSpecialArgs`
- **THEN** this assumption is void; the `host-user-attachment` requirements `A person's home configuration does not depend on the order a host's settings are read` and `An Omnigent worker's home configuration cannot read any person's private settings or whole home configuration` lose their discharge until the per-home argument is restated against the new interface

### Requirement: A341 — A special argument shadows a module argument of the same name, and a module argument cannot feed imports

It is true of the nixpkgs module system at the locked revision, independent of what this fleet builds, that a module given one name both as a special argument and in `_module.args` receives the special argument, and that a `_module.args` value cannot be read while `imports` are collected.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: `evalModules` in nixpkgs `lib/modules.nix` applies each module to its special arguments together with `config._module.args`; the precedence and the infinite recursion an `imports` list reading a `_module.args` value causes are read and cited at apply (task 1.4).

#### Scenario: Read at the source at apply

- **WHEN** `evalModules` is read at the locked revision
- **THEN** a special argument takes precedence and `_module.args` is defined by the collected modules

#### Scenario: The precedence changes

- **WHEN** a nixpkgs update gives `_module.args` precedence over a special argument, which `checks.x86_64-linux.omnigent-worker-scope`'s `noShadow` case would no longer need the aspect's assertion to guard
- **THEN** this assumption is void; the `host-user-attachment` requirement `An Omnigent worker's home configuration cannot read any person's private settings or whole home configuration` keeps its discharge only after the assertion and the case are restated

### Requirement: A342 — No vendored module set reads a module argument named flake

It is true of every module set a host or home imports from outside the repository (nixpkgs, nix-darwin, home-manager, clan-core, srvos, sops-nix and the rest) at the locked revisions, independent of what this fleet builds, that none reads a module argument named `flake`.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: a search of the locked inputs' module sources for a `flake` formal, run at apply (task 1.4); and the drvPath diff of this change's commit, which removes the nine host modules' `_module.args.flake` definitions (ten hosts: `darwin/laptop.nix` serves argentum and rosegold) and finds every NixOS and darwin toplevel unchanged.

#### Scenario: Observed by the drvPath diff

- **WHEN** the drvPath diff runs over the commit that removes every host `_module.args.flake`
- **THEN** every host configuration evaluates and no toplevel differs

#### Scenario: An input starts reading flake

- **WHEN** an input update adds a module that reads a `flake` argument, so a host or home fails to evaluate for want of it, or a drvPath differs where only the argument was removed
- **THEN** this assumption is void; the `host-user-attachment` requirement `A person's home configuration does not depend on the order a host's settings are read` loses its discharge until that module's argument is supplied explicitly

### Requirement: A343 — clan's users service creates its account only on the NixOS machines its role names

It is true of clan-core's `users` service at the revision this repository locks, independent of what this fleet builds, that an instance's account is created, with the instance's settings, on each NixOS machine named in its role and on no other machine, and that on a nix-darwin machine only the instance's `extraModules` apply.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: the comments at `modules/clan/inventory/services/users/cameron.nix:2` and `crs58.nix:2`, and the darwin bodies, which declare their accounts themselves; clan-core's `clanServices/users` is read and cited at apply (task 4.1).

#### Scenario: Observed at apply

- **WHEN** the generated instance machine lists are evaluated and each host's `users.users` names are compared with the parent revision
- **THEN** every attached account exists on its host and no other account appears

#### Scenario: clan changes where the account is created

- **WHEN** a clan-core update makes the users service create accounts on nix-darwin, or select machines other than those named in its role
- **THEN** this assumption is void; the `host-user-attachment` requirements `Each account a person holds on a host is declared once` and `A host provides exactly its declared accounts, home configurations and secret access` lose their discharge until the generator is restated against the new service

### Requirement: A344 — A list option's definitions merge in reverse breadth-first module order

It is true of nixpkgs' module system at the revision the fleet evaluates with that modules are collected breadth-first and equal-priority list definitions merge in reverse of that order: deeper modules' definitions come first, a module's own follow only its direct imports', and only an order priority overrides import depth.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: the root flake's nixpkgs input, `bd5b7d01`, the one hosts and homes evaluate with: `lib/modules.nix:600-614` (`filterModules` collects modules with `genericClosure` at `:602`, which works through its list first in, first out: the start set, then their imports, then the imports' imports), `:278` (`merged = mergeModules prefix (reverseList (doCollect { }).modules)`, which reverses that list before merging), `:1652-1668` (`sortProperties` then orders only by `mkOrder` priority, stably) and `lib/types.nix:1034-1046` (`listOf` concatenates the definitions in that order). Observed 2026-11-27, against two earlier statements of this assumption (first with the order the other way round, then as "a module's own definitions after its imports'" in general): at the parent, stibnite's host module defined crs58's home inline, so that definition was one of the home evaluation's top-level modules and the last of the home's 168 `home.packages` definitions. Generated by the integration aspect, the same definitions sit in the pair's `overrides`, a direct import of the generated home module and so one level deeper; without an order priority they came 101st of 168. This change relies on `lib.mkAfter` on those definitions in stibnite's crs58 `overrides` (`modules/lib/host-users.nix`), which puts them last of 168 again, not on where `overrides` is imported. The drvPath diff of this change's commit observes the result for every attached home.

#### Scenario: Observed by the drvPath diff

- **WHEN** the drvPath diff runs over the commit that generates each host's home entries
- **THEN** no home's activation package differs

#### Scenario: A home's list changes order

- **WHEN** the diff shows an attached home's activation package differing where only definitions moved
- **THEN** this assumption is void as applied; the `host-user-attachment` requirement `A host provides exactly its declared accounts, home configurations and secret access` keeps its discharge only after the entry's order is changed to restore the home, or the difference is explained and declared

### Requirement: A345 — nix-darwin's system.primaryUser names the account that runs its per-user activation

It is true of nix-darwin at the revision this repository locks, independent of what this fleet builds, that `system.primaryUser` names the one account under which nix-darwin runs the activation steps that act for a user (Homebrew, user defaults), and that nothing in nix-darwin relates it to who uses the Mac.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: the option's declaration and readers in nix-darwin, read and cited at apply (task 1.4); `modules/darwin/laptop.nix:72-73`'s "cameron is the admin user and manages homebrew".

#### Scenario: Read at the source at apply

- **WHEN** the option and its readers are read at the locked revision
- **THEN** it is the account per-user activation runs as

#### Scenario: nix-darwin changes the option's meaning

- **WHEN** a nix-darwin update removes the option, or derives it from another setting
- **THEN** this assumption is void; the `host-user-attachment` requirement `A darwin host's admin account is declared separately from its primary user` loses its discharge until the admin account is mapped onto the new setting

### Requirement: A346 — nix-darwin skips, with a warning, a managed account whose existing uid differs from the declared one

It is true of nix-darwin at the revision this repository locks, independent of what this fleet builds, that activating a configuration whose `users.users.<name>.uid` differs from an existing managed account's uid warns, skips that account and completes.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: nix-darwin `modules/users/default.nix:285-288` and `:197-198` (task 1.4).

#### Scenario: Read at the source at apply

- **WHEN** the users module's activation is read at the locked revision
- **THEN** a uid mismatch on an existing managed account prints a warning, skips the account, and activation succeeds

#### Scenario: nix-darwin starts refusing or changing uids

- **WHEN** a nix-darwin update refuses to activate on a uid mismatch, or changes an existing account's uid to the declared one
- **THEN** this assumption is void; the `host-user-attachment-interface` trust boundary's statement that a wrong recorded uid goes undetected is revised, and if nix-darwin changes uids, a darwin attachment's uid must be checked against the machine before a deploy

### Requirement: A347 — builtins.tryEval catches a throw but not a missing attribute

It is true of the Nix evaluator this repository uses, independent of what this fleet builds, that `builtins.tryEval` returns `success = false` for an evaluation that fails by `throw` or a failed `assert`, and does not catch other evaluation errors, among them selecting an attribute a set does not have.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: the documentation of `builtins.tryEval`, read at apply (task 1.4); `checks.x86_64-linux.omnigent-worker-scope`'s `reachUsers` and `reachContentPrivate` cases observe it for the two `throw` bindings.

#### Scenario: Observed by the mutant check

- **WHEN** `checks.x86_64-linux.omnigent-worker-scope` is built
- **THEN** both reaches return `success = false` under `tryEval`

#### Scenario: The evaluator changes what tryEval catches

- **WHEN** an evaluator update stops catching `throw`, or starts catching every error
- **THEN** this assumption is void; the `host-user-attachment` requirement `An Omnigent worker's home configuration cannot read any person's private settings or whole home configuration` keeps its discharge only after the mutant check is restated

### Requirement: A348 — A flake's self outputs are the flake-parts flake values

It is true of flake-parts and Nix at the locked revisions, independent of what this fleet builds, that a flake's `self` holds the flake-parts `config.flake` values plus the attributes Nix adds (`outPath`, `sourceInfo`, `outputs`, `_type`, revision fields), so the two `flake` values this change unifies agree on every name they share.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: flake-parts' `mkFlake` returns `config.flake` as the flake's outputs, read and cited at apply (task 1.4); the drvPath diff of this change's commit observes it for every home that changes from the first value to the second.

#### Scenario: Observed by the drvPath diff

- **WHEN** the drvPath diff runs over the commit that gives every NixOS home `config.flake // { inherit inputs; }` in place of `inputs.self // { inherit inputs; }`
- **THEN** no home or host configuration differs

#### Scenario: The two values diverge

- **WHEN** flake-parts or Nix starts transforming outputs between `config.flake` and `self`, so a home reading the same name gets a different value
- **THEN** this assumption is void; the `host-user-attachment` requirement `A person's home configuration does not depend on the order a host's settings are read` keeps its discharge only after the differing derivations are traced and declared

### Requirement: A350 — nix-darwin concatenates postActivation snippets by order priority, stably within a priority

It is true of nix-darwin at the locked revision, independent of what this fleet builds, that `postActivation.text` definitions are ordered by `mkOrder` priority, keeping merge order within a priority, and that `postActivation` runs after every other snippet and before `/run/current-system` is relinked.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: nix-darwin `663d8b962a11` `modules/system/activation-scripts.nix:114-151` (the activate script splices every snippet's `text` in a fixed order, `postActivation` at `:140` after the last of the others at `:138`, then relinks `/run/current-system` at `:146`) and `modules/lib/write-text.nix:25-31` (each snippet's `text` is `types.lines`); nixpkgs `bd5b7d01ccc4` (which nix-darwin follows) `lib/types.nix:794-813` (`lines` joins the merged definitions with `"\n"` in list order) and `lib/modules.nix:1417-1422,1652-1668` (when any definition carries `mkOrder`, definitions are sorted by `builtins.sort` on priority, default `1000`, which keeps merge order among equal priorities).

#### Scenario: Read at the source at apply

- **WHEN** nix-darwin `663d8b96` `modules/system/activation-scripts.nix:114-158` and the `lines` merge in nixpkgs `lib/types.nix` and `lib/modules.nix` are read (task 1.5)
- **THEN** snippets are ordered by priority, then by merge order, and `postActivation` precedes the relink

#### Scenario: nix-darwin reorders activation

- **WHEN** a nix-darwin update moves `postActivation` after the relink, or orders `lines` other than by priority
- **THEN** this assumption is void; the `host-composition` requirement `A darwin host's deploy record is the last thing its activation writes` loses its discharge until the activation order is restated

### Requirement: A351 — The module system applies a module once per key, and a flake-parts module value carries no key

It is true of the nixpkgs module system and flake-parts at the locked revisions, independent of what this fleet builds, that modules are collected once per `key`, that a module given as a value without one gets a key derived from its importer, and that flake-parts' `flake.modules` values carry no `key`, so one imported from two parents applies twice.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: nixpkgs `bd5b7d01ccc4` `lib/modules.nix:543-546` (an imported module gets the fallback key `<importer's key>:anon-<index>`), `:765,783` (a module's own `key` replaces the fallback), `:463-468` (a path import's key is its path) and `:594-614` (`filterModules` keeps one module per key through `builtins.genericClosure`); flake-parts `ea2630b74709` `extras/modules.nix:12-28,72` (every non-`generic` `flake.modules` value is wrapped in a function returning `_class`, `_file` and `imports`, with `# TODO: set key?` at `:24` and no `key`); nixpkgs `lib/types.nix:1992-1998` (a `deferredModule` merges to `{ imports = [ … ]; }`, with no `key`).

#### Scenario: Read at the source at apply

- **WHEN** nixpkgs `lib/modules.nix:602-611` and its anonymous-key assignment, and flake-parts `extras/modules.nix:24-26` (`# TODO: set key?`), are read (task 1.5)
- **THEN** collection is keyed and the flake-parts values set `_class` and `_file` but no `key`

#### Scenario: Observed by the drvPath diff

- **WHEN** the commit that keys the dual-exported home modules is compared with its parent
- **THEN** every home's derivation is identical, the modules that stop applying twice having set only booleans

#### Scenario: flake-parts starts keying module values

- **WHEN** a flake-parts update sets a `key` on `flake.modules` values
- **THEN** this assumption is void; `exportAs`'s keys and the rule that no server aspect imports another are restated, and the `host-composition` requirement `Each host's deployed system is unchanged apart from declared differences` is rechecked by a drvPath diff

### Requirement: A352 — The module system merges definitions in breadth-first import order

It is true of the nixpkgs module system at the locked revision, independent of what this fleet builds, that a configuration's modules are collected breadth-first over the import tree and that definitions merge in that order, so a definition's place in a list option depends on its import depth as well as on its order among its siblings.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: nixpkgs `bd5b7d01ccc4` `lib/modules.nix:594-614` (`filterModules` returns the modules in `builtins.genericClosure` order, starting from the top-level imports and expanding each module's `modules`) and `lib/types.nix:1992-1998` (`deferredModuleWith` merges its definitions into one `imports` list in definition order); the breadth-first order is the evaluator's, not nixpkgs': Nix 2.35.6 returns `a b c d` for `genericClosure` over `a → [b c]`, `b → [d]` (evaluated 2026-11-27).

#### Scenario: Measured on this fleet

- **WHEN** `darwin.base`, `nixos.base` and `homeManager.ai` were rewritten on 2026-11-27 as named import lists in path order, which puts each part one or more import levels deeper
- **THEN** argentum's system packages and every home importing `ai` changed; a key added by wrapping a module (`{ key; imports = [ m ]; }`) changed the claude-sandbox and ubuntu homes, and the same key set on the module itself changed nothing

#### Scenario: Observed by the drvPath diff

- **WHEN** a commit that moves definitions between a host module and its imports, or turns an aggregate into a named import list, is compared with its parent
- **THEN** a host or home derivation changes wherever a moved list definition now sits at a different import depth, and is identical otherwise

#### Scenario: The merge order changes

- **WHEN** a nixpkgs update changes the order in which modules are collected or a deferred module's definitions merge
- **THEN** this assumption is void; the `host-composition` requirement `Each host's deployed system is unchanged apart from declared differences` loses its discharge until every commit relying on today's order is re-measured

### Requirement: A353 — nix-darwin writes a list nix setting as one space-joined line, keeping duplicates

It is true of nix-darwin at the locked revision, independent of what this fleet builds, that `nix.settings.substituters` and `trusted-public-keys` are `listOf str`, that every definition's elements are kept, duplicates included, and that `/etc/nix/nix.conf` renders each list as one line of space-joined values.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: nix-darwin `663d8b962a11` `modules/nix/default.nix:38-50` (`mkValueString` renders a list with `toString`), `:622-657` (the two options), `:947-949` (nix-darwin's own cache.nixos.org entries).

#### Scenario: Observed at apply

- **WHEN** each Mac's `nix.settings.substituters` is evaluated before and after the duplicate writer is removed
- **THEN** before it holds each of the ten caches twice and after once

#### Scenario: nix-darwin deduplicates

- **WHEN** a nix-darwin update removes duplicate list entries itself
- **THEN** this assumption is void, and each Mac's `nix.conf` lists the public nixpkgs cache once; the `host-composition` requirement `Each host consults every binary cache the fleet lists` holds either way

### Requirement: A354 — nix-darwin's activation reloads the Nix daemon when nix.conf changes

It is true of nix-darwin at the locked revision, independent of what this fleet builds, that activation sends `nix-daemon` `HUP` when `/etc/nix/nix.conf` differs from the running system's, so a changed cache list takes effect at the deploy.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: nix-darwin `663d8b962a11` `modules/nix/default.nix:935` (the `diff` of `/etc/nix/nix.conf` against the running system's), `:937` (`launchctl kill HUP system/org.nixos.nix-daemon`).

#### Scenario: Observed at deploy

- **WHEN** a Mac is deployed with the single-copy `nix.conf`
- **THEN** its activation output says it is reloading nix-daemon, and the deployed `nix.conf` lists each cache once

#### Scenario: The daemon is not reloaded

- **WHEN** a deploy's activation does not reload the daemon after `nix.conf` changed
- **THEN** this assumption is void; the `host-composition` requirement `Each host consults every binary cache the fleet lists` is discharged on a Mac only after the daemon restarts

### Requirement: A355 — Neither srvos nor clan-core forces the darwin documentation options or GRUB's enable

It is true of srvos and clan-core at the locked revisions, independent of what this fleet builds, that neither the srvos modules this fleet imports nor clan-core's `clanCore` defaults sets the darwin documentation options, `programs.{info,man}.enable` or `boot.loader.grub.enable` above `mkDefault` priority, so a plain host value wins.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: the srvos modules this fleet imports are `server` (NixOS and darwin), `mixins-nginx`, `hardware-hetzner-cloud` and, in pyrite, the file `shared/common/well-known-hosts.nix` (`rg -n srvos modules lib`, 2026-11-27); of every srvos file those import, at srvos `e151e24ac800`, only these set an option named here: `shared/server.nix:26-29` (`documentation.{enable,doc.enable,info.enable,man.enable}` set with `mkDefault`), `darwin/server/default.nix:14-15` (`programs.{info,man}.enable` set with `mkDefault`); `nixos/hardware/hetzner-cloud/default.nix:16` sets `boot.loader.grub.devices` with `mkDefault`, not `grub.enable`, and `shared/common/well-known-hosts.nix` sets only `programs.ssh.knownHosts`. clan-core `78d5de23bd56` `nixosModules/clanCore/defaults.nix:38-45` (`documentation.{doc,info}.enable = mkDefault false` in a NixOS module, under `enableRecommendedDefaults`).

#### Scenario: Read at the source at apply

- **WHEN** srvos `e151e24a` `shared/server.nix:26-29`, `darwin/server/default.nix:14-15` and `nixos/hardware/hetzner-cloud/default.nix:16`, and clan-core `78d5de23` `nixosModules/clanCore/defaults.nix:42,45`, are read (task 1.5)
- **THEN** srvos sets those options with `mkDefault`, its Hetzner module sets `grub.devices` and not `grub.enable`, and clan-core's `mkDefault false` documentation settings are a NixOS-only module

#### Scenario: Observed by evaluation

- **WHEN** the documentation options are written plainly once and GRUB's enable without `mkForce`
- **THEN** every Mac's documentation options and each of electrum's, galena's and scheelite's `boot.loader.grub.enable` evaluate to their values before the change

#### Scenario: An input starts forcing them

- **WHEN** an srvos or clan-core update sets one of these options with a priority above a plain definition
- **THEN** this assumption is void; evaluation fails with conflicting definitions, or the drvPath diff shows the host changed, and the `host-composition` requirement `A capability several hosts run is declared once` is restated for that option

### Requirement: A356 — import-tree skips paths with an underscore-prefixed component

It is true of import-tree at the locked revision, independent of what this fleet builds, that a file whose path under the imported directory has a component beginning with `_` is not imported as a module.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: import-tree `eb1b52eaecc5` `default.nix:64-68,83-87` (the default filter keeps `.nix` files whose path relative to the imported directory has no `/_` infix, unless the caller replaces the initial filter); `modules/_disabled/` relies on it today.

#### Scenario: Observed at apply

- **WHEN** the flake is evaluated with `clan/services/otel-collector/_shared.nix` present
- **THEN** it is not evaluated as a flake-parts module, and only the three files that import it read it

#### Scenario: import-tree changes its filter

- **WHEN** an import-tree update imports underscore-prefixed paths
- **THEN** this assumption is void; evaluation fails on `_shared.nix`'s arguments, and the shared file is moved out of the tree

### Requirement: A357 — Setting a ZFS property to its current value changes nothing

It is true of ZFS, independent of what this fleet builds, that `zfs set <property>=<value> <dataset>` succeeds and changes nothing when the dataset already has that value, and that disko applies dataset options only when it creates the dataset.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: the comment above magnetite's oneshots (`machines/nixos/magnetite/default.nix:152-161` on main at `31d1365a10c3`; `machines/nixos/magnetite/default.nix:222-228` at `ccc1a8db1932`), the table's header (`lib/zfs-boot-invariants.nix:9-12`), and the oneshots' runs at each boot, which succeed.

#### Scenario: A boot oneshot fails on an unchanged value

- **WHEN** a `zfs-set-*` or `zfs-assert-*` oneshot fails on a boot where the dataset already held the value
- **THEN** this assumption is void; the `host-composition` requirement `magnetite's boot-enforced dataset properties are stated once` keeps its statement but its boot enforcement must be restated

### Requirement: A358 — Each Mac's recorded state version is the one it was first set up with

It is true of argentum, blackphos, rosegold and stibnite, independent of what this repository declares, that each was first activated with nix-darwin state version 4, which fixed defaults (among them the `nixbld` group id) that existing state depends on.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: the registry's values (`modules/lib/hosts.nix:396,416,436,456` on main at `31d1365a10c3`), which replaced the three `mkForce 4` lines this change removed; `darwin/base-essentials.nix:44-54`'s note that every host was installed with the 350 `nixbld` gid.

#### Scenario: A Mac is reinstalled

- **WHEN** a Mac is reinstalled or replaced, so its first-setup version is no longer 4
- **THEN** this assumption is void for that host; its registry value is changed in the same commit, and the `host-composition` requirement `A Mac's state version is declared once` holds again only after that edit

### Requirement: A359 — The cloud servers run at the providers the registry records

It is true of the fleet, independent of what this repository declares, that cinnabar, electrum and magnetite run on Hetzner Cloud and galena and scheelite on Google Cloud, and that each provider names its servers' uplink interfaces so that `en*` (Hetzner) and `en* eth*` (Google) match them.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: `flake.lib.cloudMachines` (`lib/cloud-machines.nix:19`, galena and scheelite under `gcp` at `:53-70`) and the registry's derived `cloud.provider` (`lib/hosts.nix:28-38`), which `gcp-cloud`'s assertion (`nixos/gcp-cloud.nix:24-31`) and `hetzner-cloud`'s compare with the import; the hosts' working uplinks. The import comments once cited here were removed by `1bc9415a6` (pull request 4453).

#### Scenario: A server moves provider

- **WHEN** a cloud server is moved to another provider, or a provider renames its interfaces
- **THEN** this assumption is void; the `host-composition` requirement `A cloud server takes its provider's shape from one declaration` holds only after the registry, the host's provider aspect and, if needed, the aspect's match are changed together

### Requirement: A360 — clan-core is in maintenance mode

It is true, as the operator stated on 2026-11-26 and independent of what this fleet builds, that clan-core receives maintenance but no further feature development, so that the fleet should expect to replace its secret backend or put another composition layer in front of it.
Any requirement whose motivation depends on this fact SHALL name it explicitly, and SHALL be re-examined once the violation below is observed.

**Evidence**: the operator's statement on 2026-11-26, recorded in this change's brainstorm. The repository holds no record of it, and nothing in the repository observes it.

#### Scenario: Recorded on 2026-11-26

- **WHEN** the operator opened the secret seam work on 2026-11-26
- **THEN** the operator stated that clan-core is in maintenance mode

#### Scenario: clan-core resumes development or the operator withdraws the statement

- **WHEN** clan-core announces new feature development, or the operator withdraws the statement at a change's close-out
- **THEN** this assumption is void; the `secret-consumption-seam` requirement `Replacing the secret backend changes only the seam` loses its motivation, though not its discharge, which rests on the confinement check

### Requirement: A361 — clan's sops backend installs each secret var under the sops name vars/<rel_dir>/<file>, at that sops secret's path

It is true of clan-core at the locked revision 78d5de23, independent of what this fleet builds, that its sops backend installs each secret file as the sops secret `vars/<rel_dir>/<file>`, `rel_dir` being `shared/<generator>` or `per-machine/<machine>/<generator>`, and that the file's evaluated `path` is that secret's path.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: read on 2026-11-27 from a clan-core source in the local Nix store, whose revision was not confirmed against 78d5de23: `nixosModules/clanCore/vars/interface.nix:74-80` (`rel_dir`), `nixosModules/clanCore/vars/secret/sops/default.nix:36` (`path = config.sops.secrets."vars/${rel_dir}/${name}".path`). `modules/home/ai/omnigent/credentials.nix:127,186-195` relies on the same naming. The read is repeated at the locked revision before the first delivery step. Read on 2026-11-28 from sops-nix at the locked revision d5abe5e53200 (`nix-stock eval --raw .#inputs.sops-nix.outPath`): `modules/sops/templates/default.nix:116-127` declares `sops.placeholder` with default `{ }`, and `:130-134` sets `sops.placeholder = mapAttrs (…) config.sops.secrets` under `lib.mkIf (config.sops.templates != { })`; `modules/nix-darwin/templates/default.nix:95-106,109-113` does the same for darwin.

#### Scenario: Read at the source

- **WHEN** the files above are read at the locked revisions
- **THEN** the sops name and the path are formed as stated, and sops-nix defines the placeholder `sops.placeholder.<name>` of each sops secret `<name>` only on a host with `sops.templates`; elsewhere `sops.placeholder` is `{ }`

#### Scenario: clan changes the sops naming

- **WHEN** a clan-core update changes `rel_dir`'s form, the sops secret name, or where a secret file's `path` comes from, or a sops-nix update changes when or under which name it defines a placeholder; the omnigent credential assertions failing on every host with a worker is how this shows
- **THEN** this assumption is void; the `secret-consumption-seam-interface` requirement `Read-only fields come from the backend` loses its discharge for `placeholder` and `path` until the seam is restated against the new naming

### Requirement: A362 — Declaring a first-party option changes no system or home derivation

It is true of nixpkgs, nix-darwin and home-manager at their locked revisions, independent of what this fleet builds, that their option manuals document only their own modules, so declaring a first-party option that no other option reads changes no system or home derivation.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: NixOS documents first-party options only when `documentation.nixos.includeAllModules` is set, which a search of `modules/` on main found no module setting; nix-darwin's manual evaluates its own `eval-config.nix` with only its arguments module (`modules/documentation/default.nix:24-45`); home-manager's evaluates its own `modules/modules.nix` (`modules/manual.nix:12-15`, `docs/default.nix:206`). Read on 2026-11-27 from sources in the local Nix store, revisions not confirmed. compose-hosts-from-cohesive-aspects' proposal states the same for the NixOS manual.

#### Scenario: Observed by the first delivery step's comparison

- **WHEN** the first delivery step, which declares `vanixiets.secrets` on every host and in every home, is compared with its parent
- **THEN** no NixOS, darwin or home toplevel differs, which confirms this assumption for those options

#### Scenario: A manual starts documenting first-party options

- **WHEN** a module sets `documentation.nixos.includeAllModules`, or a nix-darwin or home-manager update builds its manual from the evaluated configuration's options
- **THEN** this assumption is void; the `secret-consumption-seam` requirement `Moving a feature behind the seam changes no delivered secret` loses its discharge for every toplevel whose manual changes, until those toplevels are declared differences

### Requirement: A363 — A clan generator's result depends only on the definitions it receives, merging list fields in definition order

It is true of the nixpkgs module system and clan-core's generator submodule at the locked revisions, independent of what this fleet builds, that a generator's evaluated fields, `finalScript` and file paths included, depend only on the definitions it receives, not on which module wrote them, and that list fields merge in module order.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: clan-core `modules/clan/export-modules/generic-generator.nix:79-325` (the generator's options, `finalScript` at `:304,325`), read on 2026-11-27 from a clan-core source in the local Nix store whose revision was not confirmed; nixpkgs `lib/modules.nix` merges a definition list in module order. The drvPath diff of every delivery step is its monitor.

#### Scenario: Observed by each delivery step's comparison

- **WHEN** a delivery step moves a generator's definitions into the seam and the comparison is taken
- **THEN** an unchanged toplevel for every host that declares it confirms this assumption for that generator

#### Scenario: A moved generator changes

- **WHEN** a toplevel differs after a step whose only change to a generator was where its definitions are written, or a generator's list field is found reordered
- **THEN** this assumption is void for that generator; the `secret-consumption-seam` requirement `Moving a feature behind the seam changes no delivered secret` loses its discharge for that step until every definition of the generator is moved together in its original order

### Requirement: A364 — clan-core's own services declare generators the fleet reads

It is true of clan-core at the locked revision 78d5de23, independent of what this fleet builds, that its own services declare generators first-party modules read but do not declare: sshd's `openssh` and, with certificates enabled, its shared `openssh-ca`; and ZeroTier's `zerotier-network-<instance>`.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: read on 2026-11-27 from a clan-core source in the local Nix store whose revision was not confirmed: `clanServices/sshd/default.nix:57` (`openssh-ca`), `clanServices/zerotier/default.nix:222` (`zerotier-network-${instanceName}`, whose public `network-id` the controller sets). The `openssh` generator is the one world assumption `A321 — The sshd service's host key generator is per machine and its public half is public` records. On main, `modules/machines/nixos/cinnabar/zt-dns.nix:99,121` reads `zerotier-network-zerotier` and `modules/lib/host-keys.nix:39-40` reads `openssh`. The read is repeated at the locked revision before the first delivery step.

#### Scenario: Read at the source

- **WHEN** the two service files are read at the locked revision
- **THEN** the generators are declared as stated

#### Scenario: clan renames or stops declaring one of them

- **WHEN** a clan-core update renames `openssh`, `openssh-ca` or `zerotier-network-<instance>`, or stops declaring it
- **THEN** this assumption is void; the `secret-consumption-seam-interface` requirement `A generator clan's own service declares is read as a provided entry` loses its discharge for that generator, and its provided entry fails when read

### Requirement: A370 — nix-darwin's activation runs its pre-activation step first, and stops at the first failing step

It is true of nix-darwin at the revision this repository locks, independent of what this fleet builds, that `activate` runs `preActivation`, `checks`, then the rest, under `set -e`, and that its own `preActivation` text, removing a leftover `/var/lib/linux-builder`, has the default priority, so a step failing earlier ends it before any change.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: nix-darwin `modules/system/activation-scripts.nix:88-89` (`set -e`, `set -o pipefail`) and `:114-140` (the step order), and `modules/nix/linux-builder.nix:163-166` (the removal when the builder is disabled), read at the locked revision; each darwin host's rendered `preActivation`, evaluated at verify, holds nothing else that changes the Mac (a `/run/current-system` read, the uid comparison, the removal, a closure diff).

#### Scenario: Read at the source at apply

- **WHEN** the activation script's template is read at the locked revision
- **THEN** `preActivation` precedes `checks`, which precede every later step, all under `set -e`, and nix-darwin's own `preActivation` text is the default-priority removal of a leftover `/var/lib/linux-builder`

#### Scenario: nix-darwin reorders activation or drops set -e

- **WHEN** a nix-darwin update runs a step that changes the system before `preActivation`, or stops aborting on a failing step
- **THEN** this assumption is void; the `darwin-account-uid-agreement` requirement `A host is not deployed while an attached account has a uid other than its recorded uid` and the `darwin-account-uid-agreement-interface` requirement `The comparison runs in pre-activation and fails the activation` lose their discharge

### Requirement: A371 — darwin-rebuild sets the system profile before it activates, and clan deploys darwin with it

It is true of nix-darwin and clan-core at the revisions this repository locks, independent of what this fleet builds, that `darwin-rebuild switch` sets `/nix/var/nix/profiles/system` to the new generation and then runs that generation's `activate`, and that clan-core deploys a nix-darwin machine by running `darwin-rebuild switch` on it.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: nix-darwin `pkgs/nix-tools/darwin-rebuild.sh:218-224`; clan-core `pkgs/clan-cli/clan_lib/machines/update.py:713-725` (`_build_darwin_rebuild_cmd`), read at the locked revisions.

#### Scenario: Read at the source at apply

- **WHEN** `darwin-rebuild.sh` and clan-core's darwin update are read at the locked revisions
- **THEN** the profile is set before `activate` runs, and clan's darwin deploy invokes `darwin-rebuild switch`

#### Scenario: The deploy path changes

- **WHEN** clan-core deploys darwin without `darwin-rebuild` or without running `activate`, or `darwin-rebuild` activates before setting the profile
- **THEN** this assumption is void; the `darwin-account-uid-agreement` requirement `A host is not deployed while an attached account has a uid other than its recorded uid` loses its discharge for that path, and the design's stated state after a failed deploy no longer holds

### Requirement: A372 — nix-darwin's boot-time activation does not run the pre-activation step

It is true of nix-darwin at the revision this repository locks, independent of what this fleet builds, that the `activate-system` launchd daemon, which runs at load, links `/run/current-system` to the system profile and runs only the `checks`, `etc` and `keyboard` activation steps, not `preActivation`.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: nix-darwin `modules/services/activate-system/default.nix:61-70`, read at the locked revision.

#### Scenario: Read at the source at apply

- **WHEN** the daemon's script is read at the locked revision
- **THEN** it runs `checks`, `etc` and `keyboard` and not `preActivation`

#### Scenario: The boot daemon starts running pre-activation

- **WHEN** a nix-darwin update adds `preActivation` to the boot daemon's script
- **THEN** this assumption is void; the `darwin-account-uid-agreement-interface` requirement `The comparison runs in pre-activation and fails the activation` loses its discharge for the scenario `A host boots`, because a mismatch would then also stop the boot-time steps

### Requirement: A373 — darwin-rebuild check runs the whole activation without setting the system profile

It is true of nix-darwin at the revision this repository locks, independent of what this fleet builds, that `darwin-rebuild check` runs only as root, builds the configuration, does not set the system profile, and runs `activate`, whose `env -i` line drops the `checkActivation=1` it exports, so every step runs.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: nix-darwin `663d8b96` (`nix-darwin_2` in `flake.lock`, the darwin systems' input): `pkgs/nix-tools/darwin-rebuild.sh:149-152` (root only), `:192-202` (the build), `:218-220` (only `switch` sets the profile), `:230-233` (`check` exports `checkActivation=1` and runs `activate`); `modules/system/activation-scripts.nix:84` (`activate` starts `#!/usr/bin/env -i`); `modules/system/checks.nix:320-323` (the exit the variable would select). Observed on stibnite 2026-11-27: after `check` alone, `/run/current-system` pointed at the new closure and a deploy-record entry had been written, with no `ok` line (`logs/stibnite-darwin-rebuild-check-20261127-171145.log`, `logs/stibnite-post-activation-supplement-20261127-171547.log`).

#### Scenario: Read at the source at apply

- **WHEN** the three files are read at the locked revision
- **THEN** `check` runs `activate` without setting the profile, and `activate` starts with an empty environment, so `checkActivation` is unset and the exit after `checks` is not taken

#### Scenario: check changes what it runs

- **WHEN** a nix-darwin update makes `darwin-rebuild check` set the profile, skip `preActivation`, or stop after `checks`
- **THEN** this assumption is void; the `darwin-account-uid-agreement` requirement `The operator can run the comparison before a deploy, and a disagreement stops it before the host changes` loses its discharge

### Requirement: A374 — macOS reports an account's identifier through id, and fails for an absent account

It is true of macOS on the fleet's nix-darwin hosts, independent of what this fleet builds, that `id -u <name>` prints the numeric uid that Directory Services holds for the local account `<name>` and exits non-zero when no such account exists, and that nix-darwin decides whether an existing account's uid matches by the same lookup.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: nix-darwin `modules/users/default.nix:285-288` and `:197-198` use `id -u` for the comparison it warns on (A346); observed on each host at apply with `id -u <account>` against `dscl . -read /Users/<account> UniqueID`.

#### Scenario: Read and observed at apply

- **WHEN** `id -u` and `dscl . -read /Users/<account> UniqueID` are run for each attached account on a host
- **THEN** they print the same number

#### Scenario: The lookup resolves elsewhere

- **WHEN** an attached account is resolved from a network directory, or nix-darwin stops using `id -u` for its own comparison
- **THEN** this assumption is void; the `darwin-account-uid-agreement` requirement `A host is not deployed while an attached account has a uid other than its recorded uid` loses its discharge for that account until the comparison is restated against the lookup nix-darwin uses

### Requirement: A375 — A module assigned into a deferred-module option is imported through two module levels

It is true of the nixpkgs module system and flake-parts at the locked revisions, independent of what this fleet builds, that a `deferredModule` option's value imports each definition through one location wrapper, two levels below the value, and that flake-parts' `modules` output wraps that value in one more function.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: nixpkgs `bd5b7d01` `lib/types.nix:1992-1997` (`deferredModuleWith`'s merge: `imports = staticModules ++ map (def: lib.setDefaultModuleLocation "${def.file}, via option ${showOption loc}" def.value) defs`) and `lib/modules.nix:660-663` (`setDefaultModuleLocation = file: m: { _file = file; imports = [ m ]; }`); flake-parts `ea2630b7` `extras/modules.nix:12-27` (`addInfo`). Observed 2026-11-27: the `modules` output's `nixos.base` applied to `{ }` imports one merged value holding 33 location wrappers, one per contributing file (`logs/ntp-0-inventory-20261127-181533.log`).

#### Scenario: Read at the source at apply

- **WHEN** the two nixpkgs lines and the flake-parts `addInfo` are read at the locked revisions
- **THEN** the merge wraps each definition in one location wrapper, and the output wraps the merged value in one function

#### Scenario: The merge stops wrapping, or wraps twice

- **WHEN** a nixpkgs or flake-parts update changes how many levels a definition sits below an option value or the output
- **THEN** this assumption is void; the depth of a part no longer predicts which lists reorder when it is listed, the `aspect-parts` requirement `Restating the base settings or the agent tooling changes nothing delivered beyond declared order` keeps its discharge only through its derivation comparison, and the `aspect-parts-interface` requirement `A file adding to base, ai or an existing part, or an unlisted part, fails a small check` loses its discharge until the check's reading of `_file` is re-read

### Requirement: A376 — buildEnv keeps the first of two equal-priority members providing one path

It is true of nixpkgs, nix-darwin and home-manager at the locked revisions, independent of what this fleet builds, that `buildEnv` links each path to the first equal-priority member providing it, `system-path` dropping a colliding later member and `home-manager-path` accepting only identical ones.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: nixpkgs `bd5b7d01` `pkgs/build-support/buildenv/builder.pl:154-211` (first-in wins at equal priority; `ignoreCollisions` returns without linking; `checkCollisionContents` accepts identical contents; otherwise it dies); nix-darwin `663d8b96` `modules/config/system-path.nix:133-137` (`ignoreCollisions = true`); home-manager `b56bcd04` `modules/home-environment.nix:985-991` (no `ignoreCollisions`). So reordering a profile's members changes what it links only where a moved member shares a path with another member of equal priority. Observed 2026-11-27 on stibnite: no subpath of `mosh` or `dnscrypt-pin-dns` is provided by another of stibnite's or argentum's system packages, and none of the eleven agent packages shares a subpath with another of `crs58@aarch64-darwin`'s 320 home packages (`logs/ntp-4-collisions-20261127-181533.log`).

#### Scenario: Read at the source at apply

- **WHEN** `builder.pl` and the two profile definitions are read at the locked revisions
- **THEN** equal-priority collisions keep the first member, `system-path` ignores collisions and `home-manager-path` requires identical contents

#### Scenario: A realized profile differs after a reorder

- **WHEN** a host's realized `system-path` or a home's `home-manager-path`, built after a change that only reorders its members, links a subpath to a different target than before
- **THEN** this assumption is void for that profile; the `aspect-parts` requirement `Restating the base settings or the agent tooling changes nothing delivered beyond declared order` loses its discharge for that host or home until the difference is explained

### Requirement: A377 — nix-darwin deletes a known account or group that the configuration no longer declares

It is true of nix-darwin at the locked revision, independent of what this fleet builds, that activation creates or updates each account and group named in `users.knownUsers` and `users.knownGroups` that the configuration declares, and deletes each named there that it does not.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: nix-darwin `663d8b96` `modules/users/default.nix:20-26` (`uids`, `gids`, `deletedUsers`, `deletedGroups` computed from the known lists), `:236-276` (groups activation, `deleting group`) and `:278-330` (users activation, `deleting user`), read 2026-11-27.

#### Scenario: Read at the source at apply

- **WHEN** nix-darwin's users module is read at the locked revision
- **THEN** a known name absent from `users.users` or `users.groups` is deleted at activation, and a declared one is created or updated

#### Scenario: nix-darwin changes what it deletes

- **WHEN** a nix-darwin update deletes accounts or groups outside the known lists, or stops deleting undeclared known ones
- **THEN** this assumption is void; the `aspect-parts` requirement `Restating the base settings or the agent tooling changes nothing delivered beyond declared order` must compare the accounts and groups nix-darwin then manages, not the known lists, before a Mac is deployed

### Requirement: A383 — A definition made through flake.modules keeps the option name in its file string

It is true of the nixpkgs module system and flake-parts at the locked revisions, independent of what this fleet builds, that a module assigned into `flake.modules.<class>.<name>` reaches a configuration with the file `"<file>, via option flake.modules.<class>.<name>"`, which `definitionsWithLocations` reports for its definitions.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Read at the source at apply

- **WHEN** nixpkgs `lib/types.nix` (the deferred-module merge's `setDefaultModuleLocation "${def.file}, via option ${showOption loc}"`, line 1996 in store copy `xl9r82h0f4mvaqiv566fd8v37ma5xy5h-source`) and `lib/modules.nix:1260,1327` (`definitionsWithLocations = res.defsFinal`) are read at the locked revision
- **THEN** the merge prefixes each definition's file with `, via option` and the option path, `definitionsWithLocations` reports it for each final definition, and `modules/checks/structure/aspect-parts.nix` reads the same string (A375)

#### Scenario: The file string changes form

- **WHEN** a nixpkgs update changes the location string or stops propagating it to definitions inside the module
- **THEN** this assumption is void; the `repository-shape-interface` requirement `A named module arriving by an unknown route kind fails the machine check` and the `repository-shape` requirement `Each configuration's composition can be stated on request and its routes are known` lose their discharge until the check's parsing is re-read

### Requirement: A384 — An upstream list option can be re-declared with apply alone

It is true of the nixpkgs module system at the locked revision, independent of what this fleet builds, that a second declaration of an option merges with the first when only one of them sets `apply`, and that `environment.systemPackages` (NixOS, nix-darwin) and `home.packages` (home-manager) set no `apply` upstream.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Read at the source at apply

- **WHEN** nixpkgs `lib/modules.nix:1157-1166`, NixOS `nixos/modules/config/system-path.nix:74-87`, nix-darwin `modules/config/system-path.nix:39-52` and home-manager `modules/home-environment.nix:402-406` are read at the locked revisions (read 2026-11-27 from the store and ghq copies, revisions not confirmed against the lock)
- **THEN** the merge throws only when both declarations set `default`, `example`, `description` or `apply`, and none of the three upstream declarations sets `apply`

#### Scenario: Upstream adds an apply

- **WHEN** an update of nixpkgs, nix-darwin or home-manager gives one of the three options an `apply`, or makes the merge reject a second declaration
- **THEN** this assumption is void; evaluation fails at the fleet's sort module, and the `repository-shape` requirement `Restructuring delivers nothing but its declared differences` loses its discharge for every later step until a new mechanism is chosen, since list order would again follow import depth (A344)

### Requirement: A385 — A clan service's per-machine module reaches every machine of any of its instances

It is true of clan-core at the locked revision, independent of what this fleet builds, that a clan service's `perMachine` module is evaluated once for every machine that holds any role in any instance of the service, and that a role's `perInstance` module reaches only the machines of that role.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: clan-core `lib/inventory/distributed-service/service-module.nix:714-745` ("Per-machine configuration of the service … once, if any service-instance is used") and `:830-840` ("'perMachine' maps over all machines of a service"), read from the ghq copy, revision not confirmed against the lock. Observed in this fleet: `modules/clan/services/omnigent/flake-module.nix:20-23` imports `nixos.omnigent` into magnetite, whose host module does not import it.

#### Scenario: Read at the source at apply

- **WHEN** the service module's `perMachine` and `perInstance` are read at the locked clan-core revision
- **THEN** `perMachine` maps over every machine of the service and `perInstance` over a role's machines

#### Scenario: clan changes the scope of perMachine

- **WHEN** a clan-core update evaluates `perMachine` for a different set of machines
- **THEN** this assumption is void; the clan-service route kind is misattributed for the affected machines, and the `repository-shape` requirement `Each configuration's composition can be stated on request and its routes are known` loses its discharge for them until the judge is re-read

### Requirement: A386 — An evaluated configuration records its import tree

It is true of the nixpkgs module system at the locked revision, independent of what this fleet builds, that an evaluation's result carries `graph`, one node per collected module with `key`, `file`, `imports` and `disabled`, and that NixOS, nix-darwin and standalone home-manager configurations keep it.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Read at the source at apply

- **WHEN** nixpkgs `lib/modules.nix:410` and `:616-645` (store copy `xl9r82h0f4mvaqiv566fd8v37ma5xy5h-source`), `nixos/lib/eval-config.nix`'s `withExtraAttrs`, nix-darwin's `eval-config.nix` and home-manager's `modules/default.nix` are read at the locked revisions
- **THEN** the evaluation result carries `graph` with those four fields per node, and each of the three wrappers returns the result merged with `//`, not a new attribute set

#### Scenario: graph is removed or reshaped

- **WHEN** an update removes `graph`, changes its node fields, or a wrapper stops returning it
- **THEN** this assumption is void; the `repository-shape-interface` requirements `A command prints any configuration's composition from its import tree` and `A named module arriving by an unknown route kind fails the machine check` lose their discharge for the affected class until re-read

### Requirement: Designations for the shape of the fleet description

The corpus SHALL provide one designation record for each term the `repository-shape` requirements introduce, recording the term, the phenomenon it denotes and whether that phenomenon is world-only, shared or machine-only, in addition to the records of the requirement `Grounded vocabulary for behavioral requirements`.

#### Scenario: The added designation records are read

- **WHEN** the designation records this requirement adds are read
- **THEN** they are the rows of this table

| Term | Sense | Phenomenon it denotes | Status |
|---|---|---|---|
| part | fleet description | one named unit of the fleet description that a host's configuration or a home configuration takes as a whole | shared |
| guarded part | — | a part that changes a configuration only when a host fact or a setting holds | shared |
| route | — | the way a part reaches a configuration: the host's own list, a shared list, another part, a service's assignment of hosts, or a host fact | shared |
| composition | host | the parts a host's configuration or a home configuration takes, each with its route | shared |
| composition statement | — | the statement of one composition that the documented command prints on request | shared |
| host list | — | a place in the fleet description, outside the host registry and the host's own directory, where a host's name or one of its facts is written | shared |
| host directory | — | the part of the fleet description kept for one host: its configuration module and its disk layout | shared |
| entry-point document | — | the one document that states the fleet description's kinds and its placement rules | world-only |
| placement rule | — | a documented statement of where one kind of addition to the fleet description is written and under what name | world-only |
| fleet-wide setting | — | a setting every host of a host kind takes; distinct from `policy` (fleet), the organisation's decision about acceptable mutations | shared |
| hand-entered secret | — | a secret a person types once rather than the fleet generating it | world-only |
| Mac application | — | a program installed on darwin hosts for people to use | world-only |
| installed packages | — | the packages a configuration places on a host's or home's search path | shared |
| review binding | — | one key binding of the pull-request dashboard that starts a review action | shared |
| reader measure | — | the committed tasks, keys, protocol and grading by which fresh agents' answers about the repository are scored | world-only |
| lookup task | — | a reader-measure task asking where something is or what decides it | world-only |
| placement task | — | a reader-measure task asking where a new addition goes | world-only |
| enumeration task | — | a reader-measure task asking for everything of a kind that a host or the fleet has | world-only |
| impact task | — | a reader-measure task asking what changes when one file changes | world-only |
| priority step | — | the restructuring step that fixes, by explicit priority, which package provides a file wherever two equal-priority packages provide differing files | shared |
| order step | — | the restructuring step that makes the order of installed packages and review bindings irrelevant to every configuration | shared |

#### Scenario: A term resolves to two phenomena

- **WHEN** a term in this table is found to denote two phenomena in the repository's vocabulary
- **THEN** it is split into two rows with senses, as the requirement `Grounded vocabulary for behavioral requirements` requires

### Requirement: A380 — A depth fetch marks the commits at its new depth as boundaries, held or not

It is true of git at the version the fleet installs (2.56.0), independent of what this fleet builds, that a `--depth` or `--deepen` fetch into a shallow repository lists in `.git/shallow` exactly the commits at the new depth, even those whose parents the repository holds, hiding the history below them, and no commit at a smaller depth.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: git-fetch(1) at 2.56.0: `--depth` deepens or shortens "to the specified number of commits", from the tip of each fetched ref; `--deepen` counts "from the current shallow boundary". Observed on stibnite on 2026-11-27: `logs/cam140-plan-heal-scratch-20261127-190204.log` (`--deepen=3` leaves `master` reaching 1 of its 34 commits and another remote-tracking branch 5 of its 23; `--depth=6` marks two held commits) and the copy of `github.com/nixos/nixos-hardware` (`logs/cam140-stuck-copy-nixos-hardware-20261127-183759/before-restore.txt`, 11 of 2,941 commits hidden after `--deepen 2`); a depth fetch whose depth equals a root commit's distance from the tip marks the root (`verify.md`, the fourth verification).

#### Scenario: Observed by the boundary handler cases

- **WHEN** the boundary script deepens by 2 a clone holding `master`'s whole history below a commit fetched by id
- **THEN** `master`'s commit reaches fewer commits than before

#### Scenario: git stops marking held commits

- **WHEN** a git release leaves a commit whose parents the repository holds out of `.git/shallow` after a depth fetch
- **THEN** this assumption is void; the warning in the `shared-reference-tree-interface` requirement `The writer's reply names a shallow boundary between a failed update's branch and its upstream`, `ghq-sync`'s usage text and the skill `dependency-source-acquisition` are re-examined, a sized deepen then being safe

### Requirement: A381 — A shallow boundary hides a commit's parents from a fast-forward

It is true of git, independent of what this fleet builds, that a commit listed in `.git/shallow` is read as having no parents by every history walk, merge bases included, so `git pull --ff-only` refuses to fast-forward a branch its upstream reaches only through a boundary, and a fetch with no depth leaves that boundary in place.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: gitrepository-layout(5) at 2.56.0, `shallow` ("similar to info/grafts but is internally used and maintained by shallow clone mechanism"); observed on stibnite on 2026-11-27 in `logs/cam136-shallow-boundary-ff-scratch-20261127-163055.log` (`fatal: Not possible to fast-forward, aborting.`, exit 128, again after one more upstream commit) and in the writer's replies for `github.com/Mic92/sops-nix` and `github.com/nixos/nixos-hardware` (`logs/cam140-stuck-copy-{sops-nix,nixos-hardware}-20261127-183759/reproduce-ghq-sync-u.txt`).

#### Scenario: Observed by the failing-first handler cases

- **WHEN** the boundary script's blocked updates run against the handler without the report
- **THEN** each update exits 1 with git's fast-forward refusal

#### Scenario: git fetches through a boundary

- **WHEN** a git release, fetching a branch with no depth into a shallow repository, removes a boundary the fetched history reaches or fetches its parents
- **THEN** this assumption is void; the `shared-reference-tree-interface` requirement `The writer's reply names a shallow boundary between a failed update's branch and its upstream` stops being reached, and its condition is re-examined

### Requirement: A382 — No reference repository's history runs 1,000,000 commits below a boundary

It is true of the repositories the shared tree holds, independent of what this fleet builds, that from any commit no path of parents to a root commit is as long as 1,000,000 commits, so a deepen of 1,000,000 below the boundaries of the branches it fetches reaches their roots and leaves no boundary on them.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: measured on stibnite on 2026-11-27 in scratch treeless clones (`logs/agent-reports-20261126/Cam140Plan.md`, "Depth to the roots"): a deepen to the roots needs depth 7,237 for home-manager, 3,903 for BAML, 10,240 for dfinity/ic and 7,667 for nixpkgs, whose 1,131,790 commits are the most of any copy measured; `ghq-sync --deepen 793` reached the roots of `nixos-hardware`.

#### Scenario: Observed by the boundary handler cases

- **WHEN** the boundary script runs the named deepen on a clone holding a root commit
- **THEN** the clone has no boundary left

#### Scenario: A copy deeper than the named depth

- **WHEN** a reference repository's history from a boundary to a root is found to run 1,000,000 commits or more, as an update whose reply still names a shallow boundary after the named deepen printed `deepened: <path>` shows
- **THEN** this assumption is void; the repair the `shared-reference-tree-interface` requirement `The writer's reply names a shallow boundary between a failed update's branch and its upstream` names may leave a boundary on held history, that copy is repaired with `ghq-sync --full`, as `ghq-sync`'s usage text tells the reader, and the named depth is re-examined
