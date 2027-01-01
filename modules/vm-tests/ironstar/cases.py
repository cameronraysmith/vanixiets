# The cases of modules/vm-tests/ironstar.nix, which puts the functions they use
# (browse, link, name_admin, restart, …) before them. `browse` evaluates an
# expression over the people of people.py.

MAIN = "https://ironstar.example.org"
TRIAL = "https://ironstar.example.internal"
NOTICE = "This is the staging copy, with invented data. What is entered here can be deleted at any time."
DATASETS = ("chemostat", "algae", "disturb")

with subtest("0. a trial copy does not start with the system, and a missing build is no failure"):
    server.succeed("systemctl is-active ironstar-trial-follow.timer", "systemctl start ironstar-trial-follow")
    assert trial_pid() == "0", "the trial copy runs without a build"
    follow(BUILD)

with subtest("1. the page comes over https under each name, and only the trial copy says that it is one"):
    for address in (MAIN, TRIAL):
        status, page = ask(f"{address}/sign-in")
        assert status == 200 and "Sign in to see the datasets" in page, f"{status}: {page}"
        assert (NOTICE in page) == (address == TRIAL), page
        status, page = ask(f"{address}/runs/none", "-H 'Accept: text/html'")
        assert status == 401 and "Sign in to see the datasets" in page, f"{status}: {page}"
        status, _ = ask(f"{address}/todos")
        assert status == 401, f"a program that has not signed in gets the list: {status}"

with subtest("2. nothing reaches it past nginx or under another name"):
    for name in ("localhost", "127.0.0.1", "other.example.org", "ironstar.example.org.example.net"):
        status, _ = ask(f"{MAIN}/sign-in", f"-H 'Host: {name}'")
        assert status == 421, f"nginx answers {name} with {status}"
    status, _ = ask(f"{MAIN}/health")
    assert status == 404, f"others learn which version runs: {status}"
    for unit, port in (("ironstar-example", 8170), ("ironstar-trial", 8172)):
        direct_connection_is_refused(port)
        listens_only_on_its_port(unit, port)

with subtest("3. somebody signs in with a passkey and has no right yet"):
    assert browse(f"root.passkey_from_link({link('root@example.org')!r})") == 201
    browse("root.sign_in()")
    new_account("ben@example.org")
    # Rauthy knows this browser already, so it asks for nothing more.
    page = browse("root.enter(press=None)")
    assert "Nobody has given you the right" in page, page
    assert browse("root.status()") == 401
    number, account = browse("root.codes()")
    name_admin("ironstar-example", account)
    assert browse("root.status()") == 200, "the account in the settings has no right"
    assert browse("root.codes()")[0] == number, "the right makes another person of somebody"

with subtest("4. the datasets that come with ironstar are there after the first start"):
    # ironstar answers before it has brought them in.
    listed = ""
    for _attempt in range(60):
        listed = browse("root.read('/data')")
        if all(name in listed for name in DATASETS):
            break
        time.sleep(2)
    assert all(name in listed for name in DATASETS), listed
    assert browse("root.charts()") > 20, "the dashboard lacks charts"

with subtest("5. an open page shows a new entry at once"):
    browse("root.open_list()")
    browse("root.watch_list()")
    # ironstar looks into the log by itself after 15 quiet seconds, and a proxy
    # that holds answers back shows an entry no sooner than its next one.
    for n in range(3):
        waited = browse(f"root.add_and_watch('entry {n}')")
        print(f"entry {n} was seen after {waited:.2f} s")
        assert waited < 3, f"an open page showed entry {n} after {waited:.2f} s"

with subtest("6. giving a right asks for the passkey anew, and Rauthy's token proves it"):
    assert browse(f"ben.passkey_from_link({link('ben@example.org')!r})") == 201
    browse("ben.enter()")
    number = browse("ben.codes()")[0]
    # root is signed in at both, and is asked all the same.
    browse(f"root.ask_to_give({number!r})")
    assert browse("ben.status()") == 401, "the right was given before the passkey was used"
    browse("root.prove()")
    assert browse("ben.status()") == 200, "the right was not given"
    assert "entry 0" not in browse("ben.list()"), "somebody sees another's entries"
    # What ironstar demands of the token: a passkey, and a sign-in not older than the question.
    asked = int(time.time())
    answer = browse("root.code_for_ironstar()")
    claims = token_for(answer)
    print(f"asked at {asked}: {claims}")
    assert claims["nonce"] == answer["nonce"] and claims["sub"] == account, claims
    assert "mfa" in claims["amr"] and claims["auth_time"] >= asked, f"asked at {asked}: {claims}"

with subtest("7. the trial copy behind a proxy on another host has people, entries and cookies of its own"):
    page = browse(f"root.enter(press=None, at={TRIAL!r})")
    assert "Nobody has given you the right" in page and NOTICE in page, page
    name_admin("ironstar-trial", browse(f"root.codes(at={TRIAL!r})")[1])
    # Rauthy lets people in also where the client may not have all the scopes that ironstar asks for.
    assert "root@example.org" in browse("root.called()"), "the menu does not say who is signed in"
    called = browse(f"root.called(at={TRIAL!r})")
    assert "Number" in called and "@" not in called, called
    browse(f"root.open_list(at={TRIAL!r})")
    browse(f"root.watch_list(at={TRIAL!r})")
    waited = browse("root.add_and_watch('on trial')")
    assert waited < 3, f"behind the proxy an open page showed an entry after {waited:.2f} s"
    listed = browse(f"root.list(at={TRIAL!r})")
    assert "on trial" in listed and "entry 0" not in listed, listed
    assert "on trial" not in browse("root.list()")
    listed = browse(f"root.read('/data', at={TRIAL!r})")
    assert all(name in listed for name in DATASETS), listed
    assert browse(f"ben.status(at={TRIAL!r})") == 401, "a right counts at the other ironstar"
    # A cookie that is sent to other names of its domain has a leading dot. The name of
    # somebody is kept only where Rauthy has given it.
    cookies = sorted(cookie for cookie in browse("root.cookies()") if "ironstar" in cookie[0])
    assert cookies == [
        ["__Host-ironstar-called", "ironstar.example.org"],
        ["__Host-ironstar-session", "ironstar.example.internal"],
        ["__Host-ironstar-session", "ironstar.example.org"],
    ], cookies

with subtest("8. signing out of an ironstar ends the session there, and at Rauthy at both"):
    assert browse("ben.status()") == 200
    browse("ben.sign_out()")
    signed_out("ben", MAIN)
    assert browse("root.status()") == 200, "somebody else was signed out too"
    # ironstar's own button ends the session there, and the page after it leads to Rauthy's.
    browse("root.sign_out_here()")
    signed_out("root", MAIN)
    assert browse(f"root.status(at={TRIAL!r})") == 200, "signing out of one ironstar ended the other's session"
    browse("root.sign_out_there()")
    signed_out("root", TRIAL)
    browse("root.enter()")

with subtest("9. a restart keeps the log and the sessions"):
    restart()
    listed = browse("root.list()")
    assert all(f"entry {n}" in listed for n in range(3)), listed

with subtest("10. a run ends once, although the server is killed while it works"):
    browse("root.run(data='chemostat@1', seconds=8)")
    computed = browse("root.run(data='chemostat@1', program='row-counter')")
    kill_while_it_works()
    ended = wait_for_runs()
    counted = re.findall(r"\b([0-9]+) rows\b", ended)
    assert len(counted) == 1 and int(counted[0]) > 1000 and ended.count("a table with 1 row") == 1, ended
    result = browse(f"root.read('/runs/{computed}')")
    assert "row-counter" in result and counted[0] in result, result

with subtest("11. the nightly copy, the loss of everything, and the way back"):
    only_its_user_asks_it()
    copy = nightly_copy()
    no_copy_without_the_server()
    browse("root.open_list()")
    browse("root.add('after the copy')")
    status, said = restore("/etc/hostname")
    assert status != 0 and "nothing was changed" in said, said
    assert "after the copy" in browse("root.list()"), "a refused restore changed something"
    status, said = restore(with_a_link_of_its_own(copy))
    assert status != 0 and "Permission denied" in said and "nothing was changed" in said, said
    leaves_nothing_behind()
    status, said = restore(database())
    assert status != 0 and "only the server may open" in said, said
    newer = of_a_newer_version(copy)
    status, said = restore(newer)
    assert status != 0 and "It runs again on what it had before" in said, said
    assert "after the copy" in browse("root.list()"), "the former database did not come back"
    leaves_nothing_behind()
    end_next_start()
    status, said = restore(copy)
    assert status != 0 and "It runs again on what it had before" in said, said
    assert browse("root.status()") == 200, "the former database lost a session"
    assert "after the copy" in browse("root.list()"), "the former database did not come back"
    leaves_nothing_behind()
    lose_state()
    status, said = restore(newer)
    assert status != 0 and "the server is stopped" in said, said
    status, said = restore(copy)
    assert status == 0 and "Rights that were taken away since then are back" in said, said
    assert "What was there before" not in said, said
    assert browse("root.status()") == 401, "a session of the copy is still good"
    browse("root.enter(press=None)")
    listed = browse("root.list()")
    assert "entry 2" in listed and "after the copy" not in listed, listed
    # The tables came back with it: the result of the run can be read, and the
    # start did not have to bring a dataset in again.
    assert browse("root.runs()") == ended, "a run is not as it was"
    assert counted[0] in browse(f"root.read('/runs/{computed}')"), "the table of a run is lost"
    assert "chemostat, version 2" not in browse("root.read('/data')")
    # Over what is there, and back again.
    browse("root.open_list()")
    browse("root.add('to be replaced')")
    status, said = restore(copy)
    assert status == 0 and "What was there before" in said, said
    browse("root.enter(press=None)")
    assert "to be replaced" not in browse("root.list()")
    status, said = restore(replaced())
    assert status == 0, said
    browse("root.enter(press=None)")
    assert "to be replaced" in browse("root.list()")
    copy_leaves_nothing_old()

with subtest("12. it stops in time while a page is open, and fits its memory"):
    browse("root.watch_list()")
    stops_within(5)

with subtest("13. the code of a trial copy reaches Rauthy and its collector, and neither the telemetry store, the host's other services nor another host"):
    trial_is_shut_in()

with subtest("14. the trial copy goes on with a new build and its data, and only then starts again"):
    before = trial_pid()
    follow(BUILD)
    assert trial_pid() == before, "the trial copy was restarted on the build it had"
    telemetry_arrives(BUILD)
    follow(NEW_BUILD)
    telemetry_arrives(NEW_BUILD)
    said = server.succeed("journalctl -o cat -u ironstar-trial-follow").splitlines()
    assert [line.split()[-1].split("/bin/")[0] for line in said if " goes to " in line] == [BUILD, NEW_BUILD], said
    browse(f"root.enter(press=None, at={TRIAL!r})")
    assert "on trial" in browse(f"root.list(at={TRIAL!r})")
    # Simulate a unit file change since the last restart.
    before = trial_pid()
    server.succeed("echo /nix/store/older >/run/ironstar-trial-follow/started")
    server.succeed(
        "mkdir -p /run/nixos",
        "flock /run/nixos/switch-to-configuration.lock systemctl start ironstar-trial-follow",
    )
    assert trial_pid() == before, "the trial copy was restarted during a switch"
    follow(NEW_BUILD)
    server.wait_until_succeeds(f"test $(systemctl show -P MainPID ironstar-trial) != {before}", timeout=60)
    follow(NEW_BUILD)
    before = trial_pid()
    follow(NEW_BUILD)
    assert trial_pid() == before, "the trial copy was restarted without a new build or unit file"
