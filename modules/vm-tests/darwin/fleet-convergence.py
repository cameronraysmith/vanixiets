import json
import shlex
import time
from datetime import timedelta

RECORD = "/var/log/deploy-record.jsonl"
PROFILE = "/nix/var/nix/profiles/system"
GIT = f"PATH={exercised['tools']}/bin:$PATH git -C {FORGE}"


def as_person(command):
    """COMMAND as root through sudo in admin's ssh session, which has the disk
    access that a command of the guest agent lacks."""
    return (
        "/usr/bin/ssh -i /var/db/vanixiets/local-ssh-key -o BatchMode=yes -o StrictHostKeyChecking=no "
        "-o UserKnownHostsFile=/dev/null -o LogLevel=ERROR admin@localhost "
        + shlex.quote(f"sudo -n /bin/sh -c {shlex.quote(command)}")
    )


def log(name, lines=60):
    print(f"--- {name}\n" + machine.execute(f"tail -n {lines} {name}")[1])


def record():
    return [json.loads(line) for line in machine.execute(f"cat {RECORD}")[1].splitlines()]


def newest(kind, commit):
    return next((r for r in reversed(record()) if r.get("kind") == kind and r.get("commit") == commit), None)


def runs():
    return machine.succeed("readlink -f /run/current-system").strip()


def starts():
    return machine.succeed(f"readlink -f {PROFILE}").strip()


def until(what, check, minutes=8):
    """Wait until CHECK gives something true, and return it."""
    deadline = time.monotonic() + minutes * 60
    while True:
        found = check()
        if found:
            return found
        if time.monotonic() > deadline:
            for name in ("/var/log/comin.log", "/var/log/fleet-converge-gate.log", "/var/log/fleet-deploy-watch.log", "/var/log/fleet-converge-signers.log", RECORD):
                log(name)
            raise RequestedAssertionFailed(f"not within {minutes} minutes: {what}")
        time.sleep(3)


def loaded(service):
    return machine.execute(f"launchctl print {service}")[0] == 0


def comin_job():
    """The identity of comin's loaded job and of the installed one."""
    names = "FLEET_CONVERGE_COMIN_UNIT"
    job = machine.execute(f"launchctl print system/com.github.nlewo.comin | sed -n 's/.*{names} => //p'")[1].strip()
    file = machine.succeed(
        f"plutil -extract EnvironmentVariables.{names} raw /Library/LaunchDaemons/com.github.nlewo.comin.plist"
    ).strip()
    return job, file


def comin_idle():
    status, out = machine.execute("/run/current-system/sw/bin/comin status --json")
    return status == 0 and not json.loads(out)["deployer"].get("is_deploying")


def restart():
    """Restart the clone and wait for the next start: its commands may hang
    through the restart rather than fail, so the start is read."""
    booted = machine.succeed("sysctl -n kern.boottime")
    machine.execute("(sleep 1; shutdown -r now) >/dev/null 2>&1 &")

    def back():
        try:
            return machine.succeed("sysctl -n kern.boottime", timeout=timedelta(seconds=30)) != booted
        except RequestedAssertionFailed:
            return False

    until("the clone has restarted", back)
    machine.set_clock()


heads = {}


def release(name, trailer=""):
    """Sign a release of the system NAME: a commit of main, its proposal and
    the head of deploy. Return main's commit and the system."""
    system = json.dumps({"system": exercised[name], "mark": f"{name}{len(heads)}"})
    machine.succeed(f"printf %s {shlex.quote(system)} >{FORGE}/system.json && {GIT} add -A && {GIT} commit -qm {name}")
    main = machine.succeed(f"{GIT} rev-parse HEAD").strip()
    built = machine.succeed(
        f"PATH={exercised['tools']}/bin:$PATH nix --extra-experimental-features 'nix-command flakes' build --no-link --print-out-paths "
        f"'git+file://{FORGE}?rev={main}#darwinConfigurations.argentum.config.system.build.toplevel'",
        timeout=timedelta(minutes=10),
    ).strip()
    for branch in ("deploy-proposed", "deploy"):
        parents = " ".join(f"-p {p}" for p in (heads.get(branch), main) if p)
        sign = "-S" if branch == "deploy" else ""
        heads[branch] = machine.succeed(
            f"{GIT} commit-tree {sign} {main}^{{tree}} {parents} -m 'deploy: main {main}' -m 'Main: {main}'"
        ).strip()
        machine.succeed(f"{GIT} update-ref refs/heads/{branch} {heads[branch]}")
    print(f"released {name}: main {main}, {built}")
    return main, built


with machine.nested("the first activation, with nobody logged in"):
    machine.succeed(
        "dscl . -create /Users/other UniqueID 502",
        "dscl . -create /Users/other PrimaryGroupID 20",
        "dscl . -create /Users/other NFSHomeDirectory /Users/other",
        "dscl . -create /Users/other UserShell /bin/zsh",
        "install -d -o other -g staff /Users/other",
    )
    # What macOS has where nix-darwin installs its own.
    machine.execute(as_person("for f in /etc/zshrc /etc/bashrc /etc/zprofile; do mv $f $f.before-nix-darwin; done"))
    machine.succeed(f"nix-env -p {PROFILE} --set {toplevel}")
    status, out = machine.execute(as_person(f"{toplevel}/activate 2>&1"), timeout=timedelta(minutes=15))
    print(out)
    if status != 0:
        raise RequestedAssertionFailed(f"the activation without a session ended with {status}")
    assert "admin has no desktop session" in out, "the agents left out are not named"
    machine.succeed("test -f /Users/admin/Library/LaunchAgents/org.nixos.fixture.plist")
    for uid in (501, 502):
        assert loaded(f"user/{uid}/org.nix-community.home.fixture"), f"the home of {uid} is not activated"
    assert runs() == toplevel

with machine.nested("the source, the machine key and an attributed commit"):
    machine.succeed(
        f"mkdir -p {FORGE}/sops/machines/argentum /var/lib/sops-nix",
        f"install -m 600 {exercised['source']}/key /var/root/release-key",
        f"{exercised['tools']}/bin/age-keygen -o /var/lib/sops-nix/key.txt 2>/dev/null",
        f"printf '[{{\"publickey\":\"%s\",\"type\":\"age\"}}]' $({exercised['tools']}/bin/age-keygen -y /var/lib/sops-nix/key.txt) >{FORGE}/sops/machines/argentum/key.json",
        f"install -m 644 {exercised['source']}/flake.nix {FORGE}/flake.nix",
        f"{GIT} init -q -b main",
        f"{GIT} config user.email t@example.invalid",
        f"{GIT} config user.name t",
        f"{GIT} config gpg.format ssh",
        f"{GIT} config user.signingkey /var/root/release-key",
        f"printf '{{}}' >{FORGE}/system.json",
        f"{GIT} add -A",
        f"{GIT} commit -qm first",
    )
    first = machine.succeed(f"{GIT} rev-parse HEAD").strip()
    line = {"host": "argentum", "kind": "hold", "hold": "0123456789ab", "by": "t", "commit": first, "closure": toplevel, "until": "2099-01-01T00:00:00.000Z"}
    for entry in (
        line,
        {"host": "argentum", "kind": "activation", "closure": toplevel},
        {"host": "argentum", "kind": "release", "release": line["hold"], "by": "t"},
    ):
        machine.succeed(f"/run/current-system/sw/bin/deploy-record-append {shlex.quote(json.dumps(entry))}")

with machine.nested("a release that changes comin's own job"):
    began = comin_job()
    assert began[0] == began[1], f"comin runs another job than the installed one: {began}"
    main, job = release("job")
    converged = until("the release converges", lambda: newest("converged", main), 6)
    assert converged["closure"] == job == runs() == starts(), (converged, runs(), starts())
    until("comin runs its new job", lambda: comin_job()[0] == comin_job()[1] != began[0], 3)
    until("comin answers", comin_idle, 2)
    log("/var/log/fleet-converge-signers.log")

with machine.nested("a release that fails its health check"):
    main, broken = release("broken")
    rejected = until("the release is rejected", lambda: newest("rejected", main))
    assert "org.nixos.broken" in rejected["reason"], rejected
    until("the Mac is back", lambda: runs() == job, 3)
    until("the watcher has ended", lambda: not loaded("system/org.vanixiets.fleet-deploy-watch"), 3)
    assert starts() == job, starts()
    assert not loaded("system/org.nixos.broken"), "the rejected release's job stays"
    until("comin answers", comin_idle, 2)

with machine.nested("a restart before the release was confirmed"):
    main, unsettled = release("unsettled")
    until("the release runs", lambda: runs() == unsettled)
    machine.succeed("pmset -g assertions | grep 'caffeinate.*PreventSystemSleep' >/dev/null")
    assert starts() == job, starts()
    # admin, logged in at the desktop from this start on.
    machine.succeed(
        as_person(
            "defaults write /Library/Preferences/com.apple.loginwindow autoLoginUser admin && "
            r"printf '\034\355\077\112\274\274\335\352\243\271\037\175' >/etc/kcpassword && chmod 600 /etc/kcpassword"
        )
    )
    restart()
    assert starts() == job, starts()
    # The gate runs at the start.
    until("the release's job is gone", lambda: not loaded("system/org.nixos.unsettled"), 8)
    until("the watcher has ended", lambda: not loaded("system/org.vanixiets.fleet-deploy-watch"), 5)
    assert runs() == job, runs()
    machine.succeed("test ! -e /Library/LaunchDaemons/org.nixos.unsettled.plist")
    log("/var/log/fleet-deploy-watch.log")
    until("comin answers", comin_idle, 3)

with machine.nested("a release that changes an agent, with admin logged in"):
    until("admin has a session", lambda: loaded("gui/501"), 5)
    assert not loaded("gui/502")
    main, agent = release("agent")
    converged = until("the release converges", lambda: newest("converged", main), 10)
    assert converged["closure"] == agent == runs() == starts()
    machine.succeed("launchctl print gui/501/org.nixos.fixture | grep 'run interval = 3600' >/dev/null")

with machine.nested("a release that needs a new file in /etc/pam.d"):
    main, _ = release("pam")
    rejected = until("the release is rejected", lambda: newest("rejected", main))
    print(rejected)
    until("the watcher has ended", lambda: not loaded("system/org.vanixiets.fleet-deploy-watch"), 5)
    assert runs() == starts() == agent, (runs(), starts())
    machine.succeed("test ! -e /etc/pam.d/fixture")
    static = machine.succeed("readlink -f /etc/static").strip()
    assert static == machine.succeed("readlink -f /run/current-system/etc").strip(), f"/etc is the rejected release's: {static}"
    log("/var/log/fleet-deploy-watch.log", 30)

with machine.nested("the store after the releases"):
    # root writes there on a Mac, and a path with a file more than it was built
    # with can no longer be copied to another machine.
    written = machine.execute("ls -d /nix/store/*-fleet-converge-*-module*/__pycache__ 2>/dev/null")[1]
    assert written == "", f"the gate or the health check wrote into the store: {written}"
