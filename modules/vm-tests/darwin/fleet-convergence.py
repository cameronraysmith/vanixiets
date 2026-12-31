with machine.nested("the first activation, with nobody logged in"):
    machine.succeed(
        "dscl . -create /Users/other UniqueID 502",
        "dscl . -create /Users/other PrimaryGroupID 20",
        "dscl . -create /Users/other NFSHomeDirectory /Users/other",
        "dscl . -create /Users/other UserShell /bin/zsh",
        "install -d -o other -g staff /Users/other",
    )
    assert "admin has no desktop session" in activate_first(), "the agents left out are not named"
    machine.succeed("test -f /Users/admin/Library/LaunchAgents/org.nixos.fixture.plist")
    for uid in (501, 502):
        assert loaded(f"user/{uid}/org.nix-community.home.fixture"), f"the home of {uid} is not activated"

with machine.nested("comin's nix keeps the Mac awake until it ends"):
    path = machine.succeed(
        "plutil -extract EnvironmentVariables.PATH raw /Library/LaunchDaemons/com.github.nlewo.comin.plist"
    ).strip()
    awake = "pmset -g assertions | grep 'caffeinate.*PreventSystemSleep' >/dev/null"
    machine.succeed(
        f"! {awake}",
        f"(sleep 5; echo 1) | PATH={path} nix eval -f - >/tmp/evaluated & sleep 2; {awake} && wait",
        "grep -qx 1 /tmp/evaluated && sleep 2",
        f"! {awake}",
    )

make_source()
job = take_release()
return_from_broken(job)

with machine.nested("a restart before the release was confirmed"):
    main, unsettled = release("unsettled")
    until("the release runs", lambda: runs() == unsettled)
    machine.succeed("pmset -g assertions | grep 'caffeinate.*PreventSystemSleep' >/dev/null")
    assert starts() == job, starts()
    log_in_at_start()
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
