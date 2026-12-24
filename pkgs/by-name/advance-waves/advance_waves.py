"""advance-waves: move each wave branch forward behind `deploy`.

Usage:
  advance-waves --remote URL --allowed-signers FILE --config FILE
                --observations FILE|- [--now UTC]

The configuration lists the waves in order, each with its branch and hosts
(the first wave's branch is `deploy`), the converging hosts, the laptops, and
in seconds the soak, the silence, the observations' maximum age and the clock skew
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
  - every converging host of wave k-1 that is not skipped for D has a
    convergence line for D at least the soak old;
  - every host that rejected a commit D descends from, ahead of wave k's
    branch, has such a line for D, however long it has been silent.
A host is skipped for D, and reported, only when it is a laptop, has been
silent for at least the silence, and has not reported since the first release
it has no line for: the oldest one up to D that is newer than its newest
convergence line, or, with no line at all, the oldest one ahead of wave k's
branch. Its last report must precede that commit's committer time by more
than the clock skew. A laptop with no report in the observations counts as
silent since ever. Any other silent host halts the waves after it, until a
person starts it, deploys the release to it or takes it out of `enrolled`.
Hosts that do not converge (observe-only or not enrolled) are not waited for.
Waves are judged in order, each from its predecessor's branch as this run
leaves it. A rejection or a silent host that stops a wave is reported as its
halt; it is not an error. Each target must verify against FILE, the allowed-signers file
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
    git,
    is_ancestor,
    named_main,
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


def deploy_line(source):
    """The releases on source's first-parent line, newest first, as (commit,
    Main: commit, committer time), and the commit naming no Main: that ends
    the line, or None."""
    releases = []
    for entry in filter(None, git("log", "-z", "--first-parent", "--format=%H %ct%n%B", source).stdout.split("\0")):
        head, _, message = entry.partition("\n")
        commit, made = head.split()
        main = named_main(message)
        if main is None:
            return releases, commit
        releases.append((commit, main, int(made)))
    return releases, None


def candidates(line, end, target, branch, source_branch):
    """The releases of the line ahead of target, newest first. A target that
    is neither on the line nor its end is refused."""
    found = []
    for release in line:
        if release[0] == target:
            return found
        found.append(release)
    if target not in (None, end):
        raise Refusal(f"{branch} {target[:12]} is not on {source_branch}'s first-parent line; a person must move {branch}")
    return found


def first_without_line(line, ahead, commit, lines):
    """The oldest release up to commit that is newer than the newest one in
    lines, the commits a host has convergence lines for; with none of them on
    the line, the oldest one ahead. None when the host has a line for commit
    or a newer release."""
    commits = [c for c, _, _ in line]
    newest = next((n for n, c in enumerate(commits) if c in lines), len(ahead))
    newer = line[commits.index(commit):newest]
    return newer[-1] if newer else None


def judge(wave, source_wave, source, target, config, observations, now):
    """The commit wave's branch moves to, or None, and the lines that say why."""
    converged, rejected, reporting = observations[:3]
    said = []
    branch = wave["branch"]
    if target is not None and not is_ancestor(target, source):
        raise Refusal(f"{branch} {target[:12]} is not behind {source_wave['branch']} {source[:12]}; a person must move {branch}")
    line, end = deploy_line(source)
    ahead = candidates(line, end, target, branch, source_wave["branch"])
    if not ahead:
        return None, [f"{branch} is at {source_wave['branch']}"]

    def soaked(host, commit):
        return any(c == commit and (now - ts).total_seconds() >= config["soakSeconds"] for c, ts in converged.get(host, []))

    def silence(host):
        last = reporting.get(host)
        return "has never reported" if last is None else f"has not reported since {last.isoformat(timespec='seconds')}"

    def missed(host, commit):
        """The release that lets the silent host be skipped for commit, or None."""
        first = first_without_line(line, ahead, commit, {c for c, _ in converged.get(host, [])})
        if host not in config["laptops"] or first is None:
            return None
        last = reporting.get(host)
        return first if last is None or first[2] - last.timestamp() > config["clockSkewSeconds"] else None

    waited = [h for h in source_wave["hosts"] if h in config["converging"]]
    silent = [h for h in waited if reporting.get(h) is None or (now - reporting[h]).total_seconds() >= config["silentSeconds"]]
    # (host, deploy commit) for each rejection of a commit ahead of target.
    rejections = [(host, c) for host, deploy, named in rejected for c, m, _ in ahead if deploy == c or named == m]
    for commit, main, _ in ahead:
        by = sorted({host for host, c in rejections if c == commit})
        if by:
            said.append(f"{branch} halted at {commit[:12]} (main {main[:12]}): rejected by {', '.join(by)}")
            continue
        rejecters = sorted({host for host, c in rejections if is_ancestor(c, commit)})
        skipped = {h: first for h in silent if (first := missed(h, commit))}
        needed = [h for h in waited if h not in skipped]
        required = sorted(set(needed) | set(rejecters))
        for host in sorted(set(skipped) - set(rejecters)):
            said.append(f"{branch}: skipping {host} for {commit[:12]}: it {silence(host)}, so not since {skipped[host][0][:12]}, the first release it has no line for")
        unsoaked = [h for h in required if not soaked(h, commit)]
        if not unsoaked:
            if not any(c == commit for h in waited for c, _ in converged.get(h, [])):
                said.append(f"{branch}: no host of the wave before has taken {commit[:12]}")
            return commit, said
        for host in unsoaked:
            if host in silent:
                said.append(f"{branch} halted at {commit[:12]} (main {main[:12]}): {host} {silence(host)}; a person must start it, deploy the release to it, or take it out of `enrolled`")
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
