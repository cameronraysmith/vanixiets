# Test sizes: assigning, measuring, and outgrowing a class

- [The classes](#the-classes)
- [Assigning a class](#assigning-a-class)
- [Measuring one run](#measuring-one-run)
- [When a check outgrows its class](#when-a-check-outgrows-its-class)
- [Enforcing a class](#enforcing-a-class)

## The classes

| | small | medium | large | enormous |
|---|---|---|---|---|
| one run takes at most | 1 minute | 5 minutes | 15 minutes | 60 minutes |
| may wait on the passage of time (a sleep, a scrape, export, flush or retry interval) | no | within its limit | within its limit | within its limit |
| reaches anything outside its sandbox or its own VMs and containers | no | no | no | no |
| where it runs | the pull-request gate | the pull-request gate | the gate only with a recorded reason, otherwise on demand | never the gate; a schedule, or on demand |

The idea is Google's [test sizes](https://testing.googleblog.com/2010/12/test-sizes.html), and the limits are the timeouts [Bazel](https://bazel.build/reference/test-encyclopedia) implies for them.

- Set a timeout as tight as it can be without flakiness.
- Before starting a run expected to exceed 5 minutes, state its expected duration, what it proves that a cheaper run cannot, and what waits on its result.
- A tool's own timeout of a few seconds that shows something does not happen, such as a refused connection, is not a wait on time: there is no event to wait for, and the bound is the proof.

## Assigning a class

What the test asserts says which class it should fit.
An assertion about configuration, filtering, routing or a pure function is small or medium.
Only behavior whose point is the passage of time, such as an outage window, backoff or a crash loop, justifies a large or enormous case; a medium test may wait on an interval as a means.

What it measures says which class it has:

- A check's class is the median of the CI runs that built it; report the slowest beside it.
  Leave out a run that fetched the output from a cache, by what CI records of the run and not by a minimum duration: a fetch can take longer than a short build.
- Use the last 30 days when they hold at least three runs, otherwise all recorded runs when there are three, noting their number and dates.
  With fewer, the check is declared medium and marked unmeasured until it has three.
- A run includes the dependencies built only for this check, because a pull request that changes them pays for them.
  Checks that share a costly dependency each show its whole build; where a pair crosses a limit together, cut the shared dependency.
- Where the runs straddle the limit that would take a check off the gate, declare the lower class and mark it as a boundary until fresh runs decide: removing a check is the costlier error.
- A VM or container test takes the class of its test script, the driver's `test script finished in`.
  Building its driver and nodes is build cost and counts toward no class.

## Measuring one run

For a check built by [nixbot](https://github.com/Mic92/nixbot), query its PostgreSQL database:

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
  AND ba.log_size >= octet_length(ba.drv_path) + 34
  AND ba.finished_at > now() - interval '30 days'
GROUP BY ba.system;
```

- The duration starts when the attribute gets a builder slot, so it leaves out the queue and includes dependencies and the upload.
- An attribute already in nixbot's store has status `skipped_local` and no duration.
- An output fetched from a cache is recorded as `succeeded` and usually not `cached`, with a log that holds only the upload's line.
  A build's log opens with Nix's `this derivation will be built:` and the derivation's path, together the path's length and 34 bytes, which the `log_size` condition requires.
- Filter by project, because other repositories have checks of the same name.

Locally, `nix build --rebuild .#checks.<system>.<name>` rebuilds only the check itself once its output exists.

For a VM or container test:

- Run it on the host whose measurement you want: `ssh <host> nix build --builders "''" '<source>#vmTests.x86_64-linux.<name>'`, with the source already there (a checkout, or the store path that `nix flake archive --to ssh-ng://<host>` prints).
  The inner quotes are needed: ssh hands the remote shell one line, in which a bare `''` is gone, and `--builders` then takes the next word as its value.
  Without `--builders ''` the host's daemon may hand the build to another builder.
  `nix build --store ssh-ng://<host> --builders ''` from elsewhere does not prevent that, because the flag does not reach the remote daemon.
- Print a marker at the start of each case, such as `print("=== case <name>", flush=True)`; every driver line carries `[<seconds>s]`, so the log gives the time of each case.
- Keep the times per case.
  One that differs between runs by about one scrape, export or flush interval is waiting on its phase, which is a defect in the test.

## When a check outgrows its class

Report it as a defect, with median, slowest run, source and date, and propose one of these:

- Split it into cases that each fit their class, as separate attributes.
- Move the cases that must wait out real time into a test of the larger class.
- Remove time the purpose does not need: poll for a condition instead of sleeping, shorten intervals in the test's configuration, start what a case observes before the event that samples it, or batch many driver calls into one command.

A case whose time varies with its phase against its own timers is fixed first; neither a looser timeout nor a larger class absorbs it.
Raising the class is a decision recorded beside the definition, with its reason.

For example, a container test of a telemetry pipeline runs for more than half an hour, most of it in outage cases and in scans that send one query per column.
Split it into two attributes built from one container definition: filtering, routing and refusal, with each scan as one command inside the container, become a medium test, and the outage and timer cases an enormous one.
Have the driver check how many columns each scan covered, so that a scan that skips some fails.
If a remaining case takes 10 s or 66 s, by where its process lands against a 60 s scrape, start the process before the collectors restart.

## Enforcing a class

- Declare the class beside the check's or test's definition, with a reason for a large one.
- Put the measurement behind it in the commit message, not in a comment, where it goes stale.
- Set each runtime test's `globalTimeout` to its class limit.
  It covers the script only.
- A gate check fails on a check without an entry, an entry that names no check, an enormous check, and a large one without a reason.
  It reads names and literal entries only, so it forces no check's derivation.
- Judge drift and staleness on recorded runs, never on one, except for the absolute cap of an hour.
  Flag:
  - a check whose median over at least three runs in 30 days exceeds its limit;
  - an unmeasured one that now has three runs;
  - a runtime test whose newest three runs' median exceeds the older ones' by more than a tenth of its limit, or whose range is wider than its margin; and
  - an enormous test with no passing or already-built result within its schedule period plus a margin.
- CI's records hold only finished CI builds: no local build, and no runtime test run outside CI.
