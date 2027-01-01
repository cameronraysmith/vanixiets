UNSETTLED = "/var/lib/fleet-converge/unsettled"

with machine.nested("the first activation, with admin logged in"):
    log_in_at_start()
    restart()
    until("admin has a session", lambda: loaded("gui/501"), 5)
    activate_first()
    assert loaded("gui/501/org.nix-community.home.fixture"), "the home's agent is not in the desktop session"
    # What a gate leaves that ended while it started the watcher.
    machine.succeed(f"mkdir -p {UNSETTLED.rsplit('/', 1)[0]} && echo 0123456789ab {toplevel} >{UNSETTLED}")

make_source()
job = take_release()
gate = machine.succeed("cat /var/log/fleet-converge-gate.log")
print(gate)
assert "the release watched by 0123456789ab never became the running system" in gate, "the leftover of an earlier gate stays"
assert "reactivating the system it boots by default" not in gate, "a Mac that did not restart was returned"
# The watcher looks for its confirmation every 5 seconds.
until("the watcher takes the confirmation", lambda: ": confirmed" in machine.succeed("cat /var/log/fleet-deploy-watch.log"), 1)
watch = machine.succeed("cat /var/log/fleet-deploy-watch.log")
print(watch)
assert f"activated {job}" in watch, "the watcher did not watch the release"
return_from_broken(job)
log("/var/log/fleet-deploy-watch.log")
