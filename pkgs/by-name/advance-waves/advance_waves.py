"""advance-waves: move each wave branch forward behind `deploy`.

Usage:
  advance-waves --remote URL --allowed-signers FILE --config FILE
                --observations FILE|- [--now UTC]

The configuration lists the waves in order, each with its branch and hosts
(the first wave's branch is `deploy`), the converging hosts, and in seconds
the soak, the silence, the observations' maximum age and the clock skew
allowed. The observations are the deploy record's convergence and rejection
lines of every host, each host's newest report to the telemetry store, and
when they were taken:
  {"asOf": "<ts>",
   "records": [{"host", "kind": "converged", "converged", "commit", "ts"},
               {"host", "kind": "rejected", "rejected", "commit", "ts"}, ...],
   "reporting": {"<host>": "<ts>" or null for never, ...}}
Lines of any other kind are ignored.

Wave k's branch moves to the newest deploy commit D on wave k-1's branch,
ahead of where it is, such that:
  - no host has a rejected line for D or for D's Main: commit;
  - every converging host of wave k-1 that reported within the silence has a
    convergence line for D at least the soak old;
  - every host that rejected a commit D descends from, ahead of wave k's
    branch, has such a line for D, however long it has been silent.
Other converging hosts of wave k-1 silent that long are skipped and reported.
Hosts that do not converge (observe-only or not enrolled) are not waited for.
Waves are judged in order, each from its predecessor's branch as this run
leaves it. A rejection that stops a wave is reported as its halt; it is not
an error. Each target must verify against FILE, the allowed-signers file
comin reads, and every moved branch is pushed in one atomic push without
force. Exit 1, pushing nothing, for: observations older than the maximum age
or ahead of the clock beyond the skew; a waited host missing from
`reporting`; a wave branch beside its predecessor's or off its first-parent
line, which a person must move; an unverified target; unreadable input; a
failed push.
"""

import argparse
import json
import sys
import tempfile
from datetime import datetime, timezone

from deploy_branch import (
    SHA,
    Refusal,
    clone,
    fetch_branch,
    is_ancestor,
    main_of,
    out,
    push,
    remote_heads,
    require_signer,
    require_verified,
)


def parse_ts(value, what):
    if not isinstance(value, str):
        raise Refusal(f"{what} has no timestamp")
    try:
        ts = datetime.fromisoformat(value.replace("Z", "+00:00"))
    except ValueError:
        raise Refusal(f"{what} has an unreadable timestamp {value!r}")
    if ts.tzinfo is None:
        raise Refusal(f"{what} has a timestamp without a zone: {value!r}")
    return ts


def read_observations(data):
    """Convergence lines as host -> [(deploy commit, ts)], rejections as
    [(host, deploy commit or None, Main commit or None)], reporting as
    host -> newest ts or None, and when the observations were taken."""
    if not isinstance(data, dict) or not isinstance(data.get("records"), list) or not isinstance(data.get("reporting"), dict):
        raise Refusal("the observations need a `records` list and a `reporting` object")
    as_of = parse_ts(data.get("asOf"), "the observations' asOf")
    converged, rejected = {}, []
    for n, line in enumerate(data["records"]):
        what = f"record {n}"
        if not isinstance(line, dict) or not isinstance(line.get("host"), str):
            raise Refusal(f"{what} names no host")
        kind = line.get("kind")
        if kind == "converged":
            if not SHA.match(str(line.get("converged"))):
                raise Refusal(f"{what} is a convergence line without its deploy commit")
            converged.setdefault(line["host"], []).append((line["converged"], parse_ts(line.get("ts"), what)))
        elif kind == "rejected":
            named = [line.get(k) if SHA.match(str(line.get(k))) else None for k in ("rejected", "commit")]
            if named == [None, None]:
                raise Refusal(f"{what} is a rejected line naming no commit")
            rejected.append((line["host"], *named))
    reporting = {}
    for host, ts in data["reporting"].items():
        reporting[host] = None if ts is None else parse_ts(ts, f"{host}'s report")
    return converged, rejected, reporting, as_of


def require_current(config, observations, now):
    """Refuses observations an empty or stale store answer could have left,
    since either would empty a wave's waited hosts."""
    reporting, as_of = observations[2], observations[3]
    age = (now - as_of).total_seconds()
    if age > config["maxAgeSeconds"]:
        raise Refusal(f"the observations were taken at {as_of.isoformat()}, more than {config['maxAgeSeconds']} s ago")
    if -age > config["clockSkewSeconds"]:
        raise Refusal(f"the observations were taken at {as_of.isoformat()}, more than {config['clockSkewSeconds']} s ahead of the clock")
    missing = sorted({h for w in config["waves"][:-1] for h in w["hosts"] if h in config["converging"] and h not in reporting})
    if missing:
        raise Refusal(f"the observations do not say when {', '.join(missing)} last reported")


def candidates(source, target, branch, source_branch):
    """The deploy commits on source's first-parent line ahead of target,
    newest first, ending at target or at a commit naming no Main: commit. A
    target the walk does not meet is off the line and refused."""
    found = []
    for commit in out("rev-list", "--first-parent", source).split():
        if commit == target:
            return found
        main = main_of(commit)
        if main is None:
            break
        found.append((commit, main))
    if target is not None:
        raise Refusal(f"{branch} {target[:12]} is not on {source_branch}'s first-parent line; a person must move {branch}")
    return found


def judge(wave, source_wave, source, target, config, observations, now):
    """The commit wave's branch moves to, or None, and the lines that say why."""
    converged, rejected, reporting = observations[:3]
    said = []
    branch = wave["branch"]
    if target is not None and not is_ancestor(target, source):
        raise Refusal(f"{branch} {target[:12]} is not behind {source_wave['branch']} {source[:12]}; a person must move {branch}")
    ahead = candidates(source, target, branch, source_wave["branch"])
    if not ahead:
        return None, [f"{branch} is at {source_wave['branch']}"]

    def soaked(host, commit):
        return any(c == commit and (now - ts).total_seconds() >= config["soakSeconds"] for c, ts in converged.get(host, []))

    waited = [h for h in source_wave["hosts"] if h in config["converging"]]
    silent = [h for h in waited if reporting.get(h) is None or (now - reporting[h]).total_seconds() >= config["silentSeconds"]]
    for host in silent:
        said.append(f"{branch}: skipping {host}, which has not reported for {config['silentSeconds']} s")
    needed = [h for h in waited if h not in silent]
    # (host, deploy commit) for each rejection of a commit ahead of target.
    rejections = [(host, c) for host, deploy, named in rejected for c, m in ahead if deploy == c or named == m]
    for commit, main in ahead:
        by = sorted({host for host, c in rejections if c == commit})
        if by:
            said.append(f"{branch} halted at {commit[:12]} (main {main[:12]}): rejected by {', '.join(by)}")
            continue
        rejecters = sorted({host for host, c in rejections if is_ancestor(c, commit)})
        required = sorted(set(needed) | set(rejecters))
        unsoaked = [h for h in required if not soaked(h, commit)]
        if not unsoaked:
            return commit, said
        why = f"; {', '.join(rejecters)} rejected a commit it descends from" if rejecters else ""
        said.append(f"{branch}: {commit[:12]} waits for {', '.join(unsoaked)} to converge and soak {config['soakSeconds']} s{why}")
    return None, said


def advance(remote, allowed_signers, config, observations, now, private):
    require_signer(allowed_signers)
    waves = config["waves"]
    if not waves or waves[0]["branch"] != "deploy":
        raise Refusal("the first wave's branch must be deploy")
    require_current(config, observations, now)
    remotes = set(remote_heads(remote, *(w["branch"] for w in waves)).values())
    if len(remotes) == 1:
        print(f"advance-waves: {'deploy does not exist' if None in remotes else 'every wave branch is at deploy'}; no wave branch moved")
        return
    clone(remote, private)
    heads = {w["branch"]: fetch_branch(w["branch"]) for w in waves}
    moves = {}
    for k in range(1, len(waves)):
        source = heads[waves[k - 1]["branch"]]
        if source is None:
            print(f"advance-waves: {waves[k - 1]['branch']} does not exist; later waves stay")
            break
        branch = waves[k]["branch"]
        moved, said = judge(waves[k], waves[k - 1], source, heads[branch], config, observations, now)
        for text in said:
            print(f"advance-waves: {text}")
        if moved is not None:
            require_verified(moved, allowed_signers, f"the deploy commit {moved[:12]} for {branch} does not verify against {allowed_signers}")
            heads[branch] = moves[branch] = moved
    if moves:
        push(moves)
        for branch, commit in moves.items():
            print(f"advance-waves: {branch} moved to {commit[:12]}")
    else:
        print("advance-waves: no wave branch moved")


def main():
    parser = argparse.ArgumentParser(prog="advance-waves")
    parser.add_argument("--remote", required=True)
    parser.add_argument("--allowed-signers", required=True)
    parser.add_argument("--config", required=True)
    parser.add_argument("--observations", required=True)
    parser.add_argument("--now")
    args = parser.parse_args()
    try:
        with open(args.config) as f:
            config = json.load(f)
        if args.observations == "-":
            data = json.load(sys.stdin)
        else:
            with open(args.observations) as f:
                data = json.load(f)
        observations = read_observations(data)
        now = parse_ts(args.now, "--now") if args.now else datetime.now(timezone.utc)
        with tempfile.TemporaryDirectory(prefix="advance-waves.") as private:
            advance(args.remote, args.allowed_signers, config, observations, now, private)
    except (OSError, KeyError, TypeError, ValueError, Refusal) as e:
        print(f"advance-waves: {e if isinstance(e, Refusal) else repr(e)}; no wave branch moved", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
