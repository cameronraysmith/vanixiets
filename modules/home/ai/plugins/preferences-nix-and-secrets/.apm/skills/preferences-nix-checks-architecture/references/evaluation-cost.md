# Evaluation cost: measurement and refactoring oracle

How to measure what an attribute costs to evaluate, find where the cost comes from, decide whether a change is an improvement, and prove that it changed no output.

- [Recording a measurement](#recording-a-measurement)
- [Cost of one attribute](#cost-of-one-attribute)
- [Cost of the key set alone](#cost-of-the-key-set-alone)
- [Attributing cost within an evaluation](#attributing-cost-within-an-evaluation)
- [Fleet-wide cost](#fleet-wide-cost)
- [A/B/A/B benchmark discipline](#abab-benchmark-discipline)
- [drvPath-identity oracle](#drvpath-identity-oracle)

## Recording a measurement

Every recorded figure names:

- the evaluator and its version, found from the binary the command resolves to (`command -v`, then `readlink -f`), because an alternative such as [iets](https://github.com/numtide/iets) can be installed as `nix-eval-jobs` or behind `nix`;
- the host and its memory;
- the worker count and the memory limit per worker;
- the attributes evaluated;
- whether another evaluation was running on the host.

Compare only figures of the same evaluator; a change of evaluator starts a new baseline.

Where to measure:

- Never on a host that runs CI or other shared services.
  Use one with memory to spare, inside a scope with a memory limit, so that a run past its estimate is stopped before it takes the host's services with it.
- Where a host wraps its evaluator names to take a host-wide lock, run every many-attribute evaluation through the names on `PATH`.
  An evaluator called by its store path, or built from a flake, takes no lock and runs beside CI's evaluation; so does a plain `nix-fast-build`, which puts its own stock nix-eval-jobs first on its `PATH`.
  Give it the host's with `--nix-eval-jobs "$(command -v nix-eval-jobs)"`.
  Evaluating about 300 attributes has needed 14 to 18 GiB, so two at once can take down a 30 GiB host.

## Cost of one attribute

```bash
NIX_SHOW_STATS=1 NIX_SHOW_STATS_PATH=/tmp/x.json \
  nix eval --raw '.#.checks.x86_64-linux.<name>.drvPath'
jaq '{bytes: .gc.totalBytes, cpu: .cpuTime}' /tmp/x.json
```

- `drvPath` forces the whole derivation expression and builds nothing.
- `gc.totalBytes` is the total allocation and `cpuTime` the CPU seconds, both from a cold start, so they include loading the flake and everything strict on the way to the attribute.
- The dot in `.#.` makes the path absolute.
  Without it, `nix eval` first probes `packages.<system>` and `legacyPackages.<system>`, which can force unrelated outputs.
- `NIX_SHOW_STATS` is Nix's own, so where `nix` may be a wrapper around another evaluator, call the real binary.

## Cost of the key set alone

```bash
NIX_SHOW_STATS=1 NIX_SHOW_STATS_PATH=/tmp/keys.json \
  nix eval --json '.#.checks.x86_64-linux' --apply builtins.attrNames
```

- Close to the figure for one attribute: the cost is in the names, which every attribute and worker pays.
  Fix the module whose names depend on more than static data (`SKILL.md`, "Key-set strictness").
- Much smaller: the cost is in that attribute's value, and the question is whether the value is worth it.

To find the module, remove check modules from the import tree one half at a time in a scratch checkout, and measure again.

## Attributing cost within an evaluation

Nix 2.30 and later have a profiler:

```bash
nix eval --raw '.#.checks.x86_64-linux.<name>.drvPath' \
  --option eval-profiler flamegraph \
  --option eval-profile-file /tmp/eval.folded
```

Render the collapsed stacks with `inferno-flamegraph` or `flamegraph.pl`, and read the widest frames below the flake root first.
The usual finding is a `nixosSystem` or `evalModules` frame, a nixpkgs `import`, or a check module that should not be on the way to this attribute.
More frames rooted in `pkgs/top-level` than there are systems mean that a configuration imports nixpkgs again instead of receiving `nixpkgs.pkgs`.

## Fleet-wide cost

nix-eval-jobs prints `stats.allocBytes` and `stats.wallMs` for each attribute; sum them for the total and sort them for the costly ones.

They overstate what removing one check saves: the flake and every strict prefix are charged to whichever attribute a fresh worker evaluates first.
Before removing or restructuring a check for its figure, confirm it with the two measurements above, and count the worker restarts, since the prefix is paid at each.
An evaluator that never restarts its workers, as iets on macOS, pays it once per worker.

## A/B/A/B benchmark discipline

Run baseline, candidate, baseline, candidate at least, on one host with the same evaluator and flags.
One pair cannot tell the change from the state of the caches or from whatever else the host is doing.

For each run record wall time, total allocation, worker restarts and the conditions above, and report every run, not the best.
A result holds when the runs of each arm agree with each other and the arms are apart.
Judge by both time and allocation: a change that allocated 7% less has taken 7 to 9% longer.

## drvPath-identity oracle

A refactor meant only to make evaluation cheaper leaves every derivation path byte-identical.
How many configurations another kind of change has to compare is in `nix-flake-pr-cycle`, "Choosing the derivation comparison".

Record the checks of every system the flake declares, asking the flake for the list:

```bash
for sys in $(nix eval --json '.#.checks' --apply builtins.attrNames | jaq -r '.[]'); do
  nix eval --json ".#.checks.$sys" \
    --apply 'c: builtins.mapAttrs (_: v: v.drvPath) c' > "/tmp/checks-$sys.$label.json"
done
```

Record the configurations too, because how nixpkgs is instantiated affects them directly:

```bash
nix eval --json '.#.nixosConfigurations' \
  --apply 'cs: builtins.mapAttrs (_: c: c.config.system.build.toplevel.drvPath) cs' > "/tmp/nixos.$label.json"
nix eval --json '.#.darwinConfigurations' \
  --apply 'cs: builtins.mapAttrs (_: c: c.config.system.build.toplevel.drvPath) cs' > "/tmp/darwin.$label.json"
nix eval --json '.#.homeConfigurations' \
  --apply 'cs: builtins.mapAttrs (_: c: c.activationPackage.drvPath) cs' > "/tmp/home.$label.json"
```

Adjust the output names so that everything a user deploys is covered.
Run it with `label=before` on the base revision and `label=after` on the candidate, and `diff` each pair.

Every difference must be intended and named in the change description, such as a check removed because it repeated another system's derivation.
An unexplained difference in a toplevel means that the change altered a deployed system.

### Between two evaluators

The same oracle decides whether another evaluator may stand in for the stock one.
Over one commit and attribute set, compare for each attribute the drvPath, system, outputs and whether evaluation failed.
Repeat it on every version bump of that evaluator, and whenever a host or pipeline changes which one it uses.
A difference is a finding: report the attribute and both paths, and do not exclude it, pin around it or rewrite the expression until the two agree.
