# Test sizes: assigning, measuring, and outgrowing a class

This reference is the procedure behind "Test sizes" in the parent skill.
The four classes and the five-minute notice are rules that apply to every check in a repository; this file says how a check or test gets its class, how one run is measured, and what to do when a check outgrows its class.
The figures quoted are measurements from one repository, not targets.

## The classes

A class says two things about a test: what it may touch or wait on, and how long one run may take.
Google's test sizes are defined the same way, by a table of features (network, database, file system, threads, sleep statements, system properties, external systems) of which the time limit is one row of eight, so that a size is a name for measurable criteria a test can be policed on ([Test Sizes](https://testing.googleblog.com/2010/12/test-sizes.html), 2010).
Adapted to a Nix repository, where every check builds in the sandbox and every runtime test runs in its own VMs or containers:

| | small | medium | large | enormous |
|---|---|---|---|---|
| one run takes at most | 1 minute | 5 minutes | 15 minutes | 60 minutes |
| may wait on the passage of time (a sleep, a scrape, export, flush or retry interval) | no | yes, within its limit | yes, within its limit | yes, within its limit |
| reaches anything outside its sandbox or its own VMs and containers | no | no | no | no |
| where it runs | the pull-request gate | the pull-request gate | the gate only with a recorded reason, otherwise on demand | never the gate; a schedule, or on demand |

The limits are the timeouts Bazel implies for its test sizes: short 60 s, moderate 300 s, long 900 s and eternal 3600 s ([test encyclopedia](https://bazel.build/reference/test-encyclopedia)).
Bazel keeps a test's size and its timeout as separate attributes and advises setting the timeout as tight as it can be without incurring flakiness; a test whose time varies with its own timers is fixed in the test, not given a looser timeout or a larger class.
Before any run expected to exceed 5 minutes, that is any large or enormous run, the person or agent starting it states its expected duration, what it proves that a cheaper run cannot, and what waits on its result.

A class constrains three properties, and each has its own regulator.
What a test may wait on is deterministic and is held structurally: a small test waits on no passage of time, and behaviour whose point is the passage of time (an outage window, a queue filling at its real rate, a crash loop) lives in the tests kept for it, by which cases each test contains.
The time of one run is held by a timeout on that run.
Growth over many runs, and a spread wider than the margin under the limit, are statistical and are held on recorded runs, never on one run.

## Assigning a class

A class is a measured property of one cold run on the runner that executes it, not an estimate from the test's design.
A cold run is one in which the check's own output is in no store or cache the runner consults; dependencies built only for this check count toward it, because a pull request that changes them pays for them as well.
A check built by CI takes the class of the median of its recent uncached runs there, with the slowest run reported with it, because concurrent builds on a shared builder lengthen individual runs.
A run is a build that happened: a record that took under a second built nothing, whatever its status says, and is not counted.
The median is over the last 30 days when there are at least three runs, otherwise over every recorded run when there are at least three, noted with their number and dates; with fewer, the check has no measured class yet.
One run is not a class: it may fall on a day when the builder is busy, or on the day a large dependency was rebuilt.
Checks that share a dependency rebuild it together in one build, each waiting on it, so each one's duration holds the whole shared build, which is what a cold build of either alone would take; judge each on its own runs, and treat a pair that crosses a limit together as one cost to cut in the shared dependency.
Where runs straddle the limit whose higher class would take a check off the pull-request gate, the lower class is declared and marked as a boundary until fresh runs decide it, because removing a regulator is the costlier error.
A NixOS VM or container test takes the class of its test script, the driver's `test script finished in`, which is what its timeout enforces; its driver and node builds are build cost, which depends on what the store holds, and are not part of its class.
A test that has never run has no class yet, and its first run is announced if it may exceed 5 minutes.

The class a test needs follows from what it asserts.
An assertion about configuration, filtering, routing, or a pure function is small or medium.
Only behaviour whose point is the passage of time, such as an outage window, retries with backoff or a crash loop, justifies a large or enormous case; a medium test may still wait on a scrape or export interval as a means, within its limit.
A small test waits on no passage of time; a tool's own timeout of a few seconds that shows something does not happen, such as a resolver that does not answer or a connection that is refused, is not such a wait, because no event exists to wait for and the bound is the proof, and the case's time is recorded with each run.

## Measuring one run

For a check built by nixbot, query its PostgreSQL database for the attribute's uncached successful runs:

```sql
SELECT ba.system, count(*) AS runs,
       percentile_cont(0.5) WITHIN GROUP (ORDER BY extract(epoch FROM ba.finished_at - ba.started_at)) AS median_s,
       max(extract(epoch FROM ba.finished_at - ba.started_at)) AS slowest_s,
       max(ba.finished_at) AS latest
FROM build_attributes ba
JOIN builds b ON b.id = ba.build_id
JOIN projects p ON p.id = b.project_id
WHERE p.owner = '<owner>' AND p.name = '<repository>'
  AND ba.attr = 'checks.x86_64-linux.<name>' AND ba.status = 'succeeded' AND NOT ba.cached
  AND ba.finished_at - ba.started_at >= interval '1 second'
  AND ba.finished_at > now() - interval '30 days'
GROUP BY ba.system;
```

nixbot sets `started_at` after the attribute acquires a builder slot, so the duration excludes queue wait and includes the dependencies built for the attribute and the upload that follows.
An attribute whose output was already in nixbot's store has status `skipped_local` and no duration.
Filter by project: nixbot builds other repositories whose checks can share a name (`treefmt`, `gitleaks`), and without the filter their runs count into this one's.

For a check built locally, `nix build --rebuild .#checks.<system>.<name>` rebuilds only the top-level derivation once its output exists, so timing it measures the check's own run without its dependencies.
Capture the run with `tee` into `logs/` as for any long-running command.

For a NixOS VM or container test, the driver prints `test script finished in <seconds>`, and every driver line carries `[<seconds>s]` counted from the driver's start.
A test script that prints a marker at the start of each case, such as `print("=== case <name>", flush=True)`, can be split by case from its log: a case's duration is the timestamp before the next case's marker minus the timestamp before its own.
Record each case's time beside earlier runs: a case whose time differs between runs by about one interval of a scrape, export or flush is waiting on its phase against that interval, which is a defect in the test (see below).
Time the whole `nix build` as well, so that a slow cold build is visible, although build cost is not part of a runtime test's class.
Run a runtime test on the host whose measurement you want, `ssh <host> nix build --builders '' '<source>#vmTests.x86_64-linux.<name>'`, against a source already on that host (a checkout there, or the store path `nix flake archive --to ssh-ng://<host>` prints), so that the measurement is that host's.
`nix build --store ssh-ng://<host> --builders ''` from another host does not keep the build on that host: the flag does not reach the remote daemon, which can hand the build to another of its builders.

## When a check outgrows its class

A check whose measured run exceeds its class, or exceeds what its purpose needs, is a defect to report with the measurement (median, slowest, source, and date) and a proposal.
The proposal takes one of three forms.
Split the check into cases that each fit the class their purpose needs, as separate attributes so that each builds, caches, and fails on its own.
Move the slow part, the cases that wait out real time, into a case of the larger class that runs on that class's cadence.
Remove time the purpose does not need: replace a fixed sleep with polling for the condition, shorten an interval in the test's own configuration, start the thing a case observes before the event that samples it rather than waiting for the next sample, or batch many driver round trips into one command.
A case whose time varies with its phase against its own timers is fixed this way before anything else; the timeout is not loosened and the class not raised to absorb the variation.
Raising the class instead is a decision recorded beside the check's definition with its reason, the same record a large check on the pull-request gate needs.

One measured instance is a container test of a telemetry ingestion pipeline.
Its test script ran 2,115 to 2,200 s across 14 cases.
Four cases that exercise outage and recovery took 1,360 to 1,390 s, most of it fixed sleeps and waits on the collectors' intervals.
Its no-leak scans issued one SQL query per string or JSON column of every table, about 1,550 columns per scan and four scans per run, so about 6,200 queries, each two driver commands, took 280 to 320 s.
Without those scans, the seven cases that assert filtering, routing, and refusal took 185 to 195 s, a medium run; the outage cases alone are an enormous one, and a case whose waits follow an exporter's retry and flush timers belongs with them.
The test was split into two attributes built from one container definition.
The first keeps the eight cases that assert filtering, routing, refusal, the absence of forbidden values, the hand-off cap and the budget.
Each of its scans now runs as one command inside the container, four queries at a time, and the driver checks the scan's column count against its own.
Its script measured 216.61 to 280.74 s in three runs, then reached its 300 s timeout in the first run under it.
Its per-case times showed why: one case took 10 s or 66 s, by where its process landed against the collectors' 60 s process scrape.
The case now starts its process before restarting the collectors, so their first scrape after the restart sees it; it took 5 s, and the script 189.37 s.
The second attribute takes the outage, recovery and exporter-timer cases, an enormous run.

A second test of the same pipeline was split the same way, moving the slow part whole.
Its reconciliation case took about 1,468 s of its 1,690 to 1,701 s, waiting out the receiver's 60 s polls, which is what it proves.
The attribute that keeps the other eight cases measured 229.54 s of script, 246 s for the whole build, a medium run.
The attribute that runs the reconciliation case's readiness precondition, then the case itself, measured 1,490.54 s of script, 1,506 s for the whole build, an enormous run.

## Enforcing a class

Declare each check's and each runtime test's class beside its definition, with the reason for a large one.
Put the measurement behind a class (median, slowest run, run count and where they were read) in the commit message that sets it, not in a comment beside the entry, where it goes stale while the entry still reads as measured.
Set each runtime test driver's `globalTimeout` to its class limit, so a test script that outlasts its class fails the build.
A gate check fails on a check or test with no entry, an entry naming no attribute, an enormous check, or a large check with no reason.
It reads key sets and the literal entries only, so it forces no check's derivation.
A test that no run has measured is declared medium and flagged as unmeasured: a wrong guess fails at 5 minutes, and that run is its measurement.

Judge cost drift and staleness on recorded runs, never on one run; the one exception is an absolute cap, a run over an hour.
A check's cost rule flags a check whose median over at least three uncached runs of at least 1 s in 30 days exceeds its class limit, any run over an hour, and a check flagged unmeasured once it has three such runs, reporting the class they give.
A runtime test's drift rule flags a test whose newest 3 runs' median exceeds the older runs' by more than a tenth of its class limit, or whose margin under the limit is smaller than its range.
A staleness rule flags an enormous test with no passing or already-built result within one schedule period plus a margin (8 days for a weekly run), or with none at all.

The timeout covers the test script only, not the driver and node builds, so a test whose script fits its class can still take longer as a whole cold run; that time is build cost, and no class limit judges it.
A regulator that reads CI's records sees only the builds CI recorded, after they finish: no local build, no runtime test run outside CI, and never one run while it is still going.
