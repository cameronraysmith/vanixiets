# would-build

`would-build` lists the derivations of a commit that would really be built, longest first, with the reason why no cache has each one.
Its last line counts everything else.
`would-build --help` gives the arguments.
It runs on a Mac only: its questions to nixpkgs and to the inputs are evaluations outside the lock of a NixOS host.

## Memory

The program first evaluates the checks with the host's `nix-eval-jobs`, and that takes the most memory (`modules/lib/README.md` §Evaluators).
On a Mac with 8 GiB, name one target or use `--system aarch64-darwin`, because the checks of both systems do not fit there without swapping.

Its own evaluations run one after another, so the largest counts and not the sum.
Peak resident memory on Stibnite on 2026-12-27, stock Nix 2.35.6, asked about 103 Linux packages:

| evaluation | peak |
|---|---|
| the flake's facts | 155 MiB |
| nixpkgs' own packages | 441 MiB |
| the overlays' packages | 471 MiB |
| the inputs' packages | 1,069 MiB |

## What counts as a build

The rule reads each derivation's attributes.
An output with a fixed hash is a download.
For anything else the first line that fits decides:

1. A `buildCommand`, a `text`, or a builder script of its own is a script, a text or links. `runCommand` and the `write*` functions make these. `preferLocalBuild` is one too. With something to unpack, as in bun2nix's packages, it is an unpacking.
2. `dontBuild`, or a `phases` list without `buildPhase`, is an unpacking or a prebuilt program. With a check phase turned on it is a run of tests, which is listed.
3. A `buildPhase` that only moves files is an unpacking. Any other is a build, and so is one that holds a pipe into another program or a command substitution.
4. The default build phase is a build when there are flags for make or configure.
5. The default build phase of a wheel, or beside a hook for prebuilt files such as `autoPatchelfHook`, is an unpacking.
6. Anything left is listed as `tool not recognized`, so that the rule hides nothing it does not understand.

A script or an unpacking is still a build in two cases: a build tool such as cargo's hook, Go, npm's hook or cmake is among its native inputs, or its commands call one, as in `cargo build` or `ninja install`.
The table then says `in a script` or `in an unpacking`.
One limit is known: a script that starts the tool through a program of its own counts as a script.

The recorded times correct the rule in two places.
A script or an unpacking is listed as `long` when each of its last three runs on nixbot took a minute or more.
A derivation whose tool is not recognized, or stands in a script or an unpacking, is left out when its last build took less than a minute.
The last line counts these as `builds under a minute`.

`test_would_build.py` runs in the package's build, over derivations that `package.nix` plants with nixpkgs' own builders.

## Where the times come from

nixbot writes, beside each attribute's log on magnetite, an index of every derivation that run built (`/var/lib/nixbot/logs/<run>/<attribute>.zst.nbl1`).
The time of a derivation is the span from the first line of its log there to the end of its build.

- A time without a mark starts with the builder's own first phase, so it holds no wait for a free slot.
- `<=` marks an upper bound. A line came before the first phase, and it may be the dispatcher's `<host>: building …`, after which the build can still wait for a slot. This is so for almost every build on a Mac. The smallest bound of the last three runs is shown.
- A package's run without any phase built nothing, because it waited for the same build elsewhere or fetched the result. It is not counted.
- Every time is that of a machine that may have been busy with other builds, so the same build can take several times as long on one day as on another.

Two other records are not used, because they count waiting.
nixbot's PostgreSQL times are per attribute and include the attribute's dependencies and the wait for a slot.
nix-output-monitor's times on a workstation include the wait for a slot too.

A new version has a new derivation, so the last build is found by name and system, with the version numbers left out.
Packages that share such a name share a time.
On magnetite the program reads as the user `nixbot` and opens only the `*.nbl1` files.
The first call reads all indexes, and later ones only the newer runs, because `~/.cache/would-build/nixbot.json` keeps the last three builds of each name.

## Where the reasons come from

A derivation that equals the one of the locked nixpkgs without overlays is `nixpkgs, unchanged`, and Hydra is asked for its latest build.
For any other, the program names the package under `pkgs/by-name`, the flake input, or the line under `modules/` that overrides it.
When a changed dependency is the cause, it follows the differing inputs and names that dependency.
These are searches by name: `origin not found` means that no search matched.
