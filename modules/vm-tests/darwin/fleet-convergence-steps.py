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
        f"'git+file://{FORGE}?rev={main}#darwinConfigurations.{HOST}.config.system.build.toplevel'",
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


def log_in_at_start():
    """Let admin be logged in at the desktop from the next start on."""
    machine.succeed(
        as_person(
            "defaults write /Library/Preferences/com.apple.loginwindow autoLoginUser admin && "
            r"printf '\034\355\077\112\274\274\335\352\243\271\037\175' >/etc/kcpassword && chmod 600 /etc/kcpassword"
        )
    )


def activate_first():
    """Activate the test's own system by hand; return what that printed."""
    # What macOS has where nix-darwin installs its own.
    machine.execute(as_person("for f in /etc/zshrc /etc/bashrc /etc/zprofile; do mv $f $f.before-nix-darwin; done"))
    machine.succeed(f"nix-env -p {PROFILE} --set {toplevel}")
    status, out = machine.execute(as_person(f"{toplevel}/activate 2>&1"), timeout=timedelta(minutes=15))
    print(out)
    if status != 0:
        raise RequestedAssertionFailed(f"the first activation ended with {status}")
    assert runs() == toplevel
    return out


def make_source():
    """The repository comin follows, the machine key, and a record that attributes a commit."""
    with machine.nested("the source, the machine key and an attributed commit"):
        machine.succeed(
            f"mkdir -p {FORGE}/sops/machines/{HOST} /var/lib/sops-nix",
            f"install -m 600 {exercised['source']}/key /var/root/release-key",
            f"{exercised['tools']}/bin/age-keygen -o /var/lib/sops-nix/key.txt 2>/dev/null",
            f"printf '[{{\"publickey\":\"%s\",\"type\":\"age\"}}]' $({exercised['tools']}/bin/age-keygen -y /var/lib/sops-nix/key.txt) >{FORGE}/sops/machines/{HOST}/key.json",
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
        line = {"host": HOST, "kind": "hold", "hold": "0123456789ab", "by": "t", "commit": first, "closure": toplevel, "until": "2099-01-01T00:00:00.000Z"}
        for entry in (
            line,
            {"host": HOST, "kind": "activation", "closure": toplevel},
            {"host": HOST, "kind": "release", "release": line["hold"], "by": "t"},
        ):
            machine.succeed(f"/run/current-system/sw/bin/deploy-record-append {shlex.quote(json.dumps(entry))}")


def take_release():
    """Take a release that changes comin's own job; return its system."""
    with machine.nested("a release that changes comin's own job"):
        began = comin_job()
        assert began[0] == began[1], f"comin runs another job than the installed one: {began}"
        main, job = release("job")
        converged = until("the release converges", lambda: newest("converged", main), 6)
        assert converged["closure"] == job == runs() == starts(), (converged, runs(), starts())
        until("comin runs its new job", lambda: comin_job()[0] == comin_job()[1] != began[0], 3)
        until("comin answers", comin_idle, 2)
        log("/var/log/fleet-converge-signers.log")
        return job


def return_from_broken(job):
    """A release that fails its health check is taken back to JOB."""
    with machine.nested("a release that fails its health check"):
        main, broken = release("broken")
        rejected = until("the release is rejected", lambda: newest("rejected", main))
        assert "org.nixos.broken" in rejected["reason"], rejected
        until("the Mac is back", lambda: runs() == job, 3)
        until("the watcher has ended", lambda: not loaded("system/org.vanixiets.fleet-deploy-watch"), 3)
        assert starts() == job, starts()
        assert not loaded("system/org.nixos.broken"), "the rejected release's job stays"
        until("comin answers", comin_idle, 2)
