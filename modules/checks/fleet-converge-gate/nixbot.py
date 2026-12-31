"""What the gate does on the build service's host, why a host waits, and how
often the gate judges.

usage: nixbot.py GATE CONFIG CODES

GATE is the program's source, CONFIG the rendered configuration of that host,
CODES the list flake.lib.fleetConvergence.waitCodes.
Every case runs on the gate; every mutant must fail the case it names. The
expected results are written from the requirements "The gate on magnetite holds
a release only for the nixbot work it would cut off" and "Why a host waits is a
metric".
"""

import ast
import contextlib
import http.server
import importlib.util
import io
import json
import os
import stat
import sys
import tempfile
import threading
import time
import types
from datetime import timedelta

SOURCE = open(sys.argv[1]).read()
CONFIG = json.load(open(sys.argv[2]))
CODES = json.load(open(sys.argv[3]))
NEEDS = CONFIG["buildNeeds"]
MAIN, OLD = "2" * 40, "1" * 40
SERIES = "vanixiets_converge_waiting_since_timestamp_seconds"

# What a real release printed, except for the two systems' names. It touches the
# name service, which a build needs.
RELEASE = """\
Not checking switch inhibitors (action = dry-activate)
--- diff to current-system
<<< /nix/store/11111111111111111111111111111111-nixos-system-magnetite
>>> /nix/store/22222222222222222222222222222222-nixos-system-magnetite

PATHS: 3921 -> 3921 (+38, -38)
SIZE: 37.2 GiB -> 37.2 GiB (-11.3 KiB)

NOTE: 1 hidden (--full to show)
---
would stop the following units: dnsmasq.service, omnigraph-server.service, perses.service
would NOT stop the following changed units: fleet-alert.service
would activate the configuration...
would restart the following units: home-manager-cameron.service
would start the following units: dnsmasq.service, omnigraph-server.service, perses.service
"""
QUIET = "would restart the following units: perses.service\nwould activate the configuration...\n"
# A release that changes a secret: sops-install-secrets says what changes and
# hands the units over, which the switch then names among its own.
SECRET = """\
would activate the configuration...
would modify secret: vars/per-machine/magnetite/nixbot-github-webhook-secret/secret
would add secrets: a, b
would remove rendered secret: c
would remove user ‘former’
would restart the following units: nixbot.service
"""
# Every form that touches no system unit.
HARMLESS = QUIET + """\
would NOT stop the following changed units: nixbot.service, nix-daemon.service
would stop the following user units: nixbot.service
would NOT restart the following user units: nixbot.service
would reload the following user units: nixbot.service
would restart the following user units: nixbot.service
would start the following user units: nixbot.service
would restart systemd
would stop swap device: /dev/zd0
would add secret: nixbot.service
would modify rendered secrets: a, nixbot.service
would revive group 'nixbot' with GID 990
would remove group ‘former’
"""


def metrics(builds=None, effects=None, items=None, without=None):
    """nixbot's page. A status that nothing has gets no sample; `without`
    leaves a whole metric out."""
    samples = {
        "nixbot_builds": [(f'status="{s}"', n) for s, n in (builds or {}).items()],
        "nixbot_effects": [(f'owner="build",status="{s}"', n) for s, n in (effects or {}).items()],
        "nixbot_work_queue": [(f'kind="{k}",status="{s}"', n) for (k, s), n in (items or {}).items()],
    }
    lines = ["# HELP nixbot_queue_depth Builds pending or running.", "# TYPE nixbot_queue_depth gauge", "nixbot_queue_depth 14"]
    for name, found in samples.items():
        if name != without:
            lines += [f"# HELP {name} Text.", f"# TYPE {name} gauge"]
            lines += [f"{name}{{{labels}}} {n}" for labels, n in found]
    return "\n".join(lines) + "\n"


ENDED = {"succeeded": 2407, "failed": 311, "cancelled": 88}
IDLE = metrics(ENDED, {"succeeded": 900}, {("effect", "done"): 67048, ("change", "failed"): 1})
QUEUE = metrics({**ENDED, "pending": 13, "evaluating": 1}, {"succeeded": 900}, {("effect", "done"): 67048, ("change", "running"): 14})
BUILDING = metrics({**ENDED, "building": 1})
PENDING = metrics({**ENDED, "pending": 13})
STEP = metrics(ENDED, {"running": 1})


class Host:
    """The gate GATE on a build host of its own directory."""

    def __init__(self, source, directory):
        self.d = directory
        path = f"{directory}/gate.py"
        with open(path, "w") as f:
            f.write(source)
        spec = importlib.util.spec_from_file_location("gate", path)
        self.gate = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(self.gate)
        self.now = self.gate.parse_ts("2026-11-30T12:00:00.000Z")
        self.config = {
            **CONFIG, "host": "magnetite", "log": None, "dryActivateTimeout": 5,
            **{name: f"{directory}/{name}" for name in ("record", "refusal", "waiting", "idle", "afterBuild", "post")},
            "waitingMetric": f"{directory}/textfile/fleet-converge-gate.prom",
        }
        self.generation = {"uuid": "u-1", "deploy": "d" * 40, "message": f"deploy: main {MAIN}\n\nMain: {MAIN}\n"}
        self.facts = {
            "deploying": False, "watchers": [], "headMain": MAIN, "descends": {OLD: True}, "heldKeys": ["age1fixture"],
            "namedKeys": ["age1fixture"], "ownFiles": True, "onMain": True, "proposed": True,
        }
        self.posts = []
        self.gate.send_post = lambda _, title, message, priority: self.posts.append(message)
        os.makedirs(f"{directory}/textfile")
        self.record(self.converged())

    def converged(self):
        return {"host": "magnetite", "kind": "converged", "converged": "c" * 40, "commit": OLD, "closure": "/nix/store/x", "ts": "2026-11-29T08:00:00.000Z"}

    def hold(self):
        return {"host": "magnetite", "kind": "hold", "hold": "0123456789a1", "by": "ada", "commit": OLD, "until": "2099-01-01T00:00:00.000Z",
                "ts": "2026-11-30T10:00:00.000Z"}

    def rejection(self):
        return {"host": "magnetite", "kind": "rejected", "rejected": "d" * 40, "commit": MAIN, "reason": "x", "ts": "2026-11-30T10:00:00.000Z"}

    def record(self, *lines):
        with open(self.config["record"], "w") as f:
            f.writelines(json.dumps(line) + "\n" for line in lines)

    def judge(self, output, page, why=None, minutes=0):
        """One judgement, MINUTES after noon: `accepted`, or the codes of its
        refusals."""
        now = self.now + timedelta(minutes=minutes)
        fixture = {"config": self.config, "generation": self.generation, "now": self.gate.format_ts(now), "record": self.config["record"],
                   "facts": {**self.facts, "nixbot": {"output": output, "metrics": page, "why": why}}}
        with open(f"{self.d}/fixture.json", "w") as f:
            json.dump(fixture, f)
        said = io.StringIO()
        with contextlib.redirect_stdout(said):
            self.gate.judge_fixture(f"{self.d}/fixture.json")
        self.result = json.loads(said.getvalue().splitlines()[-1])
        return "accepted" if self.result["accept"] else ",".join(code for code, _ in self.result["refusals"])

    def series(self):
        """The textfile's samples: [(code, commit, time)], or None without a
        file."""
        try:
            with open(self.config["waitingMetric"]) as f:
                lines = [line for line in f.read().splitlines() if not line.startswith("#")]
        except FileNotFoundError:
            return None
        found = []
        for line in lines:
            labels, value = line.removeprefix(SERIES + "{").split("} ")
            code, commit = (label.split('"')[1] for label in labels.split(","))
            found.append((code, commit, int(value)))
        return found


def expect(what, got, wanted):
    if got != wanted:
        raise AssertionError(f"{what}: {got}, not {wanted}")


CASES = {}


def case(function):
    CASES[function.__name__] = function
    return function


def touching(unit, how="restart"):
    return f"would activate the configuration...\nwould {how} the following units: home-manager-cameron.service, {unit}\n"


@case
def nothing_a_build_needs(host):
    expect("13 pending, one evaluating, perses alone", host.judge(QUIET, QUEUE), "accepted")
    expect("a real release's output without the name service", host.judge(RELEASE.replace("dnsmasq.service, ", ""), QUEUE), "accepted")


@case
def releases_wait_ten_minutes(host):
    """A release waits for running builds for ten minutes at most, also in a
    queue in which one always runs."""
    for uuid, output, touched in (
        ("u-1", RELEASE, "dnsmasq.service"),
        ("u-2", "would activate the configuration...\nwould restart the following units: nginx.service, nixbot.service, perses.service\n",
         "nginx.service, nixbot.service"),
    ):
        host.generation = {**host.generation, "uuid": uuid}
        for minutes in range(10):
            expect(f"{touched} after {minutes} minutes", host.judge(output, QUEUE, minutes=minutes), "nixbot-busy")
            expect("what it would touch", host.result["refusals"][0][1].split("would touch ")[1], touched)
        expect(f"{touched} after ten minutes", host.judge(output, QUEUE, minutes=10), "accepted")


@case
def step(host):
    expect("an effect runs", host.judge(QUIET, metrics(ENDED, {"running": 1})), "nixbot-step")
    expect("an effect waits", host.judge(QUIET, metrics(ENDED, {"pending": 1})), "nixbot-step")
    expect("effects have ended", host.judge(QUIET, metrics(ENDED, {"succeeded": 1, "failed": 1, "skipped": 1})), "accepted")
    expect("a step, whatever failed besides", host.judge("", STEP, why="failed"), "nixbot-step")


@case
def step_items(host):
    for kind in ("effect", "effects", "event-restart", "scheduled"):
        for status in ("pending", "running"):
            expect(f"{kind} {status}", host.judge(QUIET, metrics(ENDED, items={(kind, status): 1})), "nixbot-step")
        expect(f"{kind} done", host.judge(QUIET, metrics(ENDED, items={(kind, "done"): 5, (kind, "failed"): 1})), "accepted")


@case
def other_items(host):
    for kind in ("change", "deliver", "rerun", "refresh-schedules", "report"):
        expect(f"{kind} running", host.judge(QUIET, metrics(ENDED, items={(kind, "running"): 1})), "accepted")


def unit_case(unit):
    def judged(host):
        for how in ("stop", "reload", "restart", "start"):
            expect(f"{how} {unit} with a build running", host.judge(touching(unit, how), BUILDING), "nixbot-busy")
        expect(f"{unit} is named", unit in host.result["refusals"][0][1], True)
        expect(f"{unit} 11 minutes later", host.judge(touching(unit), BUILDING, minutes=11), "accepted")
        expect(f"{unit} with builds pending alone", host.judge(touching(unit), PENDING, minutes=12), "accepted")
    return judged


for needed in NEEDS:
    CASES[f"touches {needed}"] = unit_case(needed)


@case
def evaluating_counts(host):
    expect("a build is evaluated", host.judge(touching("nixbot.service"), QUEUE), "nixbot-busy")


@case
def secret(host):
    expect("a changed secret of nixbot's", host.judge(SECRET, BUILDING), "nixbot-busy")
    expect("what it would touch", host.result["refusals"][0][1].split("would touch ")[1], "nixbot.service")
    expect("sops-install-secrets run as a unit", host.judge(QUIET + "would restart nixbot.service\n", BUILDING), "nixbot-busy")
    expect("another unit's secret", host.judge(QUIET + "would restart perses.service\nwould modify secret: x\n", BUILDING), "accepted")


@case
def harmless_lines(host):
    expect("lines that touch no system unit", host.judge(HARMLESS, BUILDING), "accepted")


@case
def unknown_line(host):
    expect("an unknown line", host.judge(QUIET + "would replace the kernel\n", BUILDING), "nixbot-busy")
    expect("11 minutes later", host.judge(QUIET + "would replace the kernel\n", BUILDING, minutes=11), "accepted")
    expect("no build runs", host.judge(QUIET + "would replace the kernel\n", PENDING, minutes=12), "accepted")


@case
def other_line(host):
    expect("an unknown line that begins otherwise", host.judge(QUIET + "it would replace the kernel\n", BUILDING), "accepted")


@case
def cut_short(host):
    expect("no line says that it would activate", host.judge("would stop the following units: perses.service\n", BUILDING), "nixbot-busy")
    expect("no output", host.judge("", BUILDING), "nixbot-busy")


@case
def no_answer(host):
    for minutes in (0, 11, 61):
        expect("no answer", host.judge(QUIET, None, minutes=minutes), "nixbot-unknown")
        expect("another page", host.judge(QUIET, "<html>Bad Gateway</html>", minutes=minutes), "nixbot-unknown")


@case
def metric_missing(host):
    for name in ("nixbot_builds", "nixbot_effects", "nixbot_work_queue"):
        for minutes in (0, 11, 61):
            expect(f"without {name}", host.judge(QUIET, metrics(ENDED, without=name), minutes=minutes), "nixbot-unknown")
    expect("no status has a sample", host.judge(touching("nixbot.service"), metrics()), "accepted")


@case
def dry_activation_fails(host):
    for minutes in (0, 11, 61):
        expect("it fails", host.judge(RELEASE, IDLE, why="ended with status 1", minutes=minutes), "nixbot-unknown")


@case
def limit(host):
    nixbot = touching("nixbot.service")
    expect("at first", host.judge(nixbot, BUILDING), "nixbot-busy")
    expect("before the limit", host.judge(nixbot, BUILDING, minutes=9.9), "nixbot-busy")
    expect("at the limit", host.judge(nixbot, BUILDING, minutes=10), "accepted")


@case
def limit_off(host):
    host.config["nixbotBusyLimit"] = None
    for minutes in (0, 11, 61, 600):
        expect(f"after {minutes} minutes", host.judge(touching("nixbot.service"), BUILDING, minutes=minutes), "nixbot-busy")


@case
def clock_runs_on(host):
    """It starts at the first refusal for nixbot's work, whatever its code, and
    runs through other steps, a hold and an answer that is missing."""
    nixbot = touching("nixbot.service")
    expect("a step", host.judge(nixbot, STEP), "nixbot-step")
    expect("a build", host.judge(nixbot, BUILDING, minutes=2), "nixbot-busy")
    expect("another step", host.judge(nixbot, STEP, minutes=4), "nixbot-step")
    host.record(host.converged(), host.hold())
    expect("a hold", host.judge(nixbot, BUILDING, minutes=5), "hold")
    host.record(host.converged())
    expect("no answer", host.judge(nixbot, None, minutes=6), "nixbot-unknown")
    expect("another build", host.judge(nixbot, BUILDING, minutes=9), "nixbot-busy")
    expect("a step at the limit", host.judge(nixbot, STEP, minutes=10), "nixbot-step")
    expect("a build after it", host.judge(nixbot, BUILDING, minutes=11), "accepted")


@case
def clock_stands(host):
    """No refusal but one for nixbot's work starts it."""
    nixbot = touching("nixbot.service")
    expect("no answer", host.judge(nixbot, None), "nixbot-unknown")
    host.record(host.converged(), host.hold())
    expect("a hold", host.judge(nixbot, BUILDING, minutes=5), "hold")
    host.record(host.converged())
    expect("the first build", host.judge(nixbot, BUILDING, minutes=11), "nixbot-busy")
    expect("ten minutes later", host.judge(nixbot, BUILDING, minutes=21), "accepted")


@case
def newer_generation(host):
    nixbot = touching("nixbot.service")
    expect("the first", host.judge(nixbot, BUILDING), "nixbot-busy")
    host.generation = {**host.generation, "uuid": "u-2"}
    expect("a newer one", host.judge(nixbot, BUILDING, minutes=11), "nixbot-busy")
    expect("ten minutes later", host.judge(nixbot, BUILDING, minutes=21), "accepted")


@case
def earlier_state_file(host):
    """The file as the gate before this one wrote it."""
    with open(host.config["refusal"], "w") as f:
        json.dump({"uuid": "u-1", "deploy": "d" * 40, "main": MAIN, "since": "2026-11-30T09:00:00.000Z", "posted": True, "notArmed": False}, f)
    nixbot = touching("nixbot.service")
    expect("counts from now", host.judge(nixbot, BUILDING), "nixbot-busy")
    expect("ten minutes later", host.judge(nixbot, BUILDING, minutes=10), "accepted")
    expect("posts", host.posts, [])


@case
def clock_through_unarmed(host):
    """A watcher that does not start begins a refusal of its own; the clock
    goes on."""
    nixbot = touching("nixbot.service")
    host.judge(nixbot, BUILDING)
    now = host.now + timedelta(minutes=10)
    unarmed = {"accept": False, "refusals": [("no-watcher", "x")], "watchers": []}
    host.gate.track_refusal(host.config, host.generation, unarmed, now)
    expect("a build after it", host.judge(nixbot, BUILDING, minutes=11), "accepted")


@case
def one_post(host):
    for minutes in range(0, 180):
        host.judge(QUIET, STEP, minutes=minutes)
        expect(f"posts after {minutes} minutes", len(host.posts), int(minutes > 60))
    expect("what to do", "stop it on nixbot's page" in host.posts[0], True)


@case
def metric(host):
    noon = int(host.now.timestamp())
    before = open(host.config["record"]).read()
    nixbot = touching("nixbot.service")
    host.judge(nixbot, STEP)
    expect("a step", host.series(), [("nixbot-step", MAIN[:12], noon)])
    host.judge(nixbot, STEP, minutes=3)
    expect("still a step", host.series(), [("nixbot-step", MAIN[:12], noon)])
    host.judge(nixbot, BUILDING, minutes=5)
    expect("a build", host.series(), [("nixbot-busy", MAIN[:12], noon + 300)])
    expect("readable for node_exporter", stat.S_IMODE(os.stat(host.config["waitingMetric"]).st_mode), 0o644)
    # A reboot empties /run.
    os.remove(host.config["waitingMetric"])
    host.judge(nixbot, BUILDING, minutes=6)
    expect("after a reboot", host.series(), [("nixbot-busy", MAIN[:12], noon + 300)])
    host.judge(nixbot, IDLE, minutes=7)
    expect("accepted", host.series(), None)
    expect("the record", open(host.config["record"]).read(), before)
    host.judge(nixbot, STEP, minutes=8)
    host.generation = None
    host.judge(nixbot, STEP, minutes=9)
    expect("nothing pending", host.series(), None)


@case
def metric_link(host):
    """A link at the temporary name, by whoever owns the directory."""
    with open(f"{host.d}/victim", "w") as f:
        f.write("untouched")
    os.symlink(f"{host.d}/victim", host.config["waitingMetric"] + ".tmp")
    host.judge(QUIET, STEP)
    expect("the link's target", open(f"{host.d}/victim").read(), "untouched")
    expect("the series", len(host.series()), 1)


@case
def codes(host):
    """The list for others, the program's own and the words it refuses with
    are the same."""
    expect("the list", sorted(CODES), sorted(host.gate.CODES))
    said = {host.gate.NOT_ARMED_CODE}
    tree = ast.parse(open(f"{host.d}/gate.py").read())
    for node in ast.walk(tree):
        if isinstance(node, ast.Call) and getattr(node.func, "id", "") == "refuse" and isinstance(node.args[0], ast.Constant):
            said.add(node.args[0].value)
        if isinstance(node, ast.Assign) and getattr(node.targets[0], "id", "") == "proofs":
            said |= {key.value for key in node.value.keys}
        if isinstance(node, ast.FunctionDef) and node.name == "nixbot_refusal":
            said |= {back.value.elts[0].value for back in ast.walk(node) if isinstance(back, ast.Return) and isinstance(back.value, ast.Tuple)}
    expect("the words it refuses with", sorted(said), sorted(host.gate.CODES))


# The gate run whole from here on, with comin, the host's facts and the arming
# replaced.


@contextlib.contextmanager
def running(host, script, page):
    """The generation's switch program is SCRIPT; nixbot answers with PAGE, a
    function, or not at all."""
    system = f"{host.d}/system"
    os.makedirs(f"{system}/bin", exist_ok=True)
    with open(f"{system}/bin/switch-to-configuration", "w") as f:
        f.write(f"#!{os.environ['SHELL']}\n{script}\n")
    os.chmod(f"{system}/bin/switch-to-configuration", 0o755)
    os.environ["D"] = host.d

    class Page(http.server.BaseHTTPRequestHandler):
        def do_GET(self):
            body = page().encode()
            self.send_response(200)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def log_message(self, *_):
            pass

    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Page)
    host.config["nixbotMetrics"] = f"http://127.0.0.1:{server.server_port}/metrics"
    if page is None:
        server.server_close()
    else:
        threading.Thread(target=server.serve_forever, daemon=True).start()
    host.accepted = []
    gate = host.gate
    gate.end_leftover_watcher = gate.finish_confirmation = gate.record_unchanged = lambda _: None
    gate.comin_state = lambda *_, **__: {
        "deploy_confirmer": {"submitted": "u-1"},
        "store": {"generations": [{"uuid": "u-1", "out_path": system, "source": {"git": {
            "selected_commit_id": "d" * 40, "selected_commit_msg": host.generation["message"]}}}]}}
    gate.host_facts = lambda *_: dict(host.facts)
    gate.activation_runs = lambda _: False
    gate.accept = lambda _, generation: host.accepted.append(generation["uuid"])
    try:
        yield
    finally:
        if page is not None:
            server.shutdown()
            server.server_close()


def judged(host):
    said = io.StringIO()
    with contextlib.redirect_stdout(said):
        expect("the run's status", host.gate.judge_once(host.config, None), 0)
    return said.getvalue()


ASKED = f'echo "$1 $NIXOS_NO_SYNC" >>"$D/asked"\nflock -n "$D/record.lock" true && echo "the record was not locked" >>"$D/asked"\ncat >&2 <<\'EOF\'\n{QUIET}EOF'


def asked(host):
    try:
        with open(f"{host.d}/asked") as f:
            return f.read()
    except FileNotFoundError:
        return None


@case
def whole(host):
    """It asks the generation's own program, under the record's lock, and then
    nixbot: before that program has run, a step ends the case."""
    with running(host, ASKED, lambda: QUEUE if asked(host) else STEP):
        said = judged(host)
        expect(f"accepted ({said})", host.accepted, ["u-1"])
        expect("how the program was asked", asked(host), "dry-activate 1\n")


@case
def refused_otherwise(host):
    """No program of a generation that another rule refuses runs."""
    with running(host, ASKED, lambda: IDLE):
        for name, line in (("rejected", host.rejection()), ("hold", host.hold())):
            host.record(host.converged(), line)
            said = judged(host)
            expect(f"{name} ({said})", (f"refused: {name}" in said, host.accepted, asked(host)), (True, [], None))
        host.record(host.converged())
        host.gate.activation_runs = lambda _: True
        said = judged(host)
        expect(f"activating ({said})", ("refused: activating" in said, host.accepted, asked(host)), (True, [], None))


@case
def program_fails(host):
    with running(host, ASKED + "\necho broken >&2\nexit 3", lambda: IDLE):
        said = judged(host)
        expect(f"it fails ({said})", ("refused: nixbot-unknown" in said, "status 3" in said, host.accepted), (True, True, []))


@case
def program_hangs(host):
    """Its child keeps the output open."""
    host.config["dryActivateTimeout"] = 1
    with running(host, 'sleep 60 &\necho $! >"$D/child"\nwait', lambda: IDLE):
        started = time.monotonic()
        said = judged(host)
        expect(f"it hangs ({said})", ("refused: nixbot-unknown" in said, "did not end in time" in said, host.accepted), (True, True, []))
        expect("within seconds", time.monotonic() - started < 10, True)
        with open(f"{host.d}/child") as f:
            child = int(f.read())
        for _ in range(50):
            try:
                with open(f"/proc/{child}/stat") as f:
                    if f.read().rpartition(")")[2].split()[0] == "Z":
                        break
            except (FileNotFoundError, ProcessLookupError):
                break
            time.sleep(0.1)
        else:
            raise AssertionError("the program's child still runs")


@case
def nixbot_down(host):
    with running(host, ASKED, None):
        said = judged(host)
        expect(f"nixbot does not answer ({said})", ("refused: nixbot-unknown" in said, host.accepted), (True, []))


@case
def how_often(host):
    """The clock starts the gate every minute; it judges every minute while a
    generation waits, and otherwise every fifth."""
    with running(host, ASKED, lambda: STEP):
        waiting = host.gate.comin_state()
        runs = []

        def status(*_, **__):
            runs.append(1)
            if state is None:
                raise ValueError("comin does not answer")
            return state

        host.gate.comin_state = status
        os.environ["FLEET_CONVERGE_GATE_CONFIG"] = f"{host.d}/config.json"
        with open(f"{host.d}/config.json", "w") as f:
            json.dump(host.config, f)
        clock = [1000000.0]
        # The gate's clock, which the case moves; files are dated by it.
        host.gate.time = types.SimpleNamespace(time=lambda: clock[0], monotonic=time.monotonic, sleep=time.sleep)
        write = host.gate.write_file
        host.gate.write_file = lambda path, text: (write(path, text), os.utime(path, (clock[0], clock[0])))

        def start(by="fleet-converge-gate.timer", system="linux"):
            """Whether one start judges."""
            host.gate.sys = types.SimpleNamespace(platform=system, argv=["gate"])
            runs.clear()
            os.environ.pop("TRIGGER_UNIT", None)
            if by:
                os.environ["TRIGGER_UNIT"] = by
            with contextlib.redirect_stdout(io.StringIO()):
                host.gate.main()
            clock[0] += 60
            return bool(runs)

        state = {}
        expect("nothing waits", [start() for _ in range(11)], [True, *[False] * 4, True, *[False] * 4, True])
        expect("a start by hand", (start(), start(None), start(None)), (False, True, True))
        expect("launchd's starts", [start(None, "darwin") for _ in range(6)], [False] * 4 + [True, False])
        with open(host.config["afterBuild"], "w") as f:
            f.write('{"uuid": "u-1"}')
        state = waiting
        expect("after a build", start(), True)
        expect("a generation waits", [start() for _ in range(5)], [True] * 5)
        expect("why", host.series()[0][0], "nixbot-step")
        state = {}
        expect("it is gone", [start() for _ in range(6)], [True, *[False] * 4, True])
        expect("no series", host.series(), None)
        state = None
        expect("comin does not answer", [start() for _ in range(6)], [False] * 4 + [True, False])


# name -> (case that fails, [(text, its replacement)]).
MUTANTS = {
    "stepIgnored": ("step", [("    if step:\n        return", "    if False:\n        return")]),
    "stepOnlyWhereTouched": ("step", [("    if step:\n        return", "    if step and touched_needs(asked['output'], config['buildNeeds']):\n        return")]),
    "effectsUnread": ("step", [('(name == "nixbot_effects" or labels["kind"] in STEP_KINDS)', 'name != "nixbot_effects" and labels["kind"] in STEP_KINDS')]),
    "itemsUnread": ("step_items", [(' or labels["kind"] in STEP_KINDS', "")]),
    "everyItem": ("other_items", [('labels["kind"] in STEP_KINDS', "True")]),
    "everyBuildHolds": ("nothing_a_build_needs", [("if not touched or not builds:", "if not builds:")]),
    "pendingHolds": ("touches nixbot.service", [('("evaluating", "building")', '("pending", "evaluating", "building")')]),
    "evaluatingFree": ("evaluating_counts", [('("evaluating", "building")', '("building",)')]),
    "notStoppedCounted": ("harmless_lines", [('    r"|NOT stop the following changed units: .+"\n', "")]),
    "userUnitsCounted": ("harmless_lines", [("the following units: (.+)", "the following (?:user )?units: (.+)")]),
    "sopsUnitUnread": ("secret", [(r"|(?:restart|reload) (\S+\.[a-z]+)", ""), ('r"|restart systemd"', 'r"|restart .+"'), ("(named.group(1) or named.group(2))", "named.group(1)")]),
    "secretUnknown": ("harmless_lines", [('    r"|(?:add|modify|remove) (?:rendered )?secrets?: .+"\n', "")]),
    "unknownIgnored": ("unknown_line", [("elif WOULD_NOT_TOUCH.fullmatch(line) is None:", "elif False:")]),
    "everyLineRead": ("other_line", [('if not line.startswith("would "):', "if not line.strip():")]),
    "cutShortTaken": ("cut_short", [("if WOULD_ACTIVATE not in lines:", "if False:")]),
    "noAnswerTaken": ("no_answer", [('return "nixbot-unknown", "nixbot\'s metrics', 'return None and ("nixbot-unknown", "nixbot\'s metrics'), ("effects or work queue\"", "effects or work queue\")")]),
    "missingTaken": ("metric_missing", [("return None if missing else (step, builds)", "return step, builds")]),
    "unknownEnds": ("dry_activation_fails", [("if asked[\"why\"] is not None:", "if asked[\"why\"] is not None and (since is None or (now - parse_ts(since)).total_seconds() < 600):"),
                                             ('NIXBOT_WORK_CODES = {"nixbot-step", "nixbot-busy"}', 'NIXBOT_WORK_CODES = {"nixbot-step", "nixbot-busy", "nixbot-unknown"}')]),
    "failureTaken": ("dry_activation_fails", [('if asked["why"] is not None:', "if False:")]),
    "noLimit": ("limit", [(".total_seconds() >= limit:", ".total_seconds() >= limit * 1000:")]),
    "stepEnds": ("clock_runs_on", [("    if step:\n        return", "    if step and (since is None or (now - parse_ts(since)).total_seconds() < config['nixbotBusyLimit']):\n        return")]),
    "limitAlways": ("limit_off", [("if limit is not None and since", "limit = limit or 600\n    if since")]),
    "clockAnew": ("clock_runs_on", [("if codes & NIXBOT_WORK_CODES and \"nixbotSince\" not in held:", "if \"nixbot-step\" in codes or codes & NIXBOT_WORK_CODES and \"nixbotSince\" not in held:")]),
    "clockAtBuild": ("clock_runs_on", [('NIXBOT_WORK_CODES = {"nixbot-step", "nixbot-busy"}', 'NIXBOT_WORK_CODES = {"nixbot-busy"}')]),
    "clockEndsAtHold": ("clock_runs_on", [("    if codes & NIXBOT_WORK_CODES and", "    if not codes & NIXBOT_WORK_CODES:\n        held = {k: v for k, v in held.items() if k != \"nixbotSince\"}\n    if codes & NIXBOT_WORK_CODES and")]),
    "clockAtAnyRefusal": ("clock_stands", [("if codes & NIXBOT_WORK_CODES and", "if")]),
    "clockAtUnknown": ("clock_stands", [('NIXBOT_WORK_CODES = {"nixbot-step", "nixbot-busy"}', 'NIXBOT_WORK_CODES = {"nixbot-step", "nixbot-busy", "nixbot-unknown"}')]),
    "clockOfAnother": ("newer_generation", [('return held.get("nixbotSince") if generation is not None and held.get("uuid") == generation["uuid"] else None', 'return held.get("nixbotSince")')]),
    "clockFromSince": ("earlier_state_file", [('return held.get("nixbotSince") if', 'return held.get("nixbotSince", held["since"]) if')]),
    "unarmedClockAnew": ("clock_through_unarmed", [('        if "nixbotSince" in earlier:\n            held["nixbotSince"] = earlier["nixbotSince"]\n', "")]),
    "postEachRun": ("one_post", [('if held["posted"] or (', "if (")]),
    "sinceEachRun": ("metric", [("if {**held, **wait} != held:", "if True:")]),
    "sinceOfFirstCode": ("metric", [("if {**held, **wait} != held:", 'if held.get("uuid") != wait["uuid"]:')]),
    "seriesStays": ("metric", [('            remove(path)\n            remove(config["waiting"])\n', '            if generation is None:\n                remove(path)\n            remove(config["waiting"])\n')]),
    "seriesOfNothing": ("metric", [('            remove(path)\n            remove(config["waiting"])\n', '            if generation is not None:\n                remove(path)\n            remove(config["waiting"])\n')]),
    "sinceInTextfile": ("metric", [("            write_file(config[\"waiting\"], json.dumps(held))\n", "")]),
    "waitingLine": ("metric", [('    path = config.get("waitingMetric")\n', '    path = config.get("waitingMetric")\n    open(config["record"], "a").write("{}\\n")\n')]),
    "linkFollowed": ("metric_link", [('    remove(path + ".tmp")\n', ""), ('open(path + ".tmp", "x")', 'open(path + ".tmp", "w")')]),
    "codeUnlisted": ("codes", [('"nixbot-step", "nixbot-busy", "no-watcher",', '"nixbot-busy", "no-watcher",')]),
    "codeUnsaid": ("codes", [('refuse("trailer"', 'refuse("trailers"')]),
    "askedForAll": ("refused_otherwise", [('if [code for code, _ in result["refusals"]] == ["nixbot-unknown"]:', "if True:")]),
    "askedWhileActivating": ("refused_otherwise", [('if not facts["activating"]:', "if True:")]),
    "askedUnlocked": ("whole", [("        fcntl.flock(lock, fcntl.LOCK_EX)\n        try:\n            entries = read_record(read_lines(config[\"record\"]))\n        except Unreadable as e:",
                                 "        try:\n            entries = read_record(read_lines(config[\"record\"]))\n        except Unreadable as e:")]),
    "metricsFirst": ("whole", [('    if system is None:\n', "    first = read_metrics(config[\"nixbotMetrics\"])\n    if system is None:\n"), ('"metrics": read_metrics(config["nixbotMetrics"])', '"metrics": first')]),
    "syncsTheStore": ("whole", [('{**os.environ, "NIXOS_NO_SYNC": "1"}', "None")]),
    "alwaysJudges": ("how_often", [("    if rests(config):\n        return 0\n", "")]),
    "restsWhileWaiting": ("how_often", [("note_idle(config, generation is None)", "note_idle(config, True)")]),
    "restsAfterBuild": ("how_often", [(' or os.path.exists(config["afterBuild"]):\n        return False\n    if', ":\n        return False\n    if")]),
    "restsByHand": ("how_often", [('if sys.platform != "darwin" and "TRIGGER_UNIT" not in os.environ:', "if False:")]),
}
for needed in NEEDS:
    MUTANTS[f"forgets {needed}"] = (f"touches {needed}", [("if unit in needs]", f"if unit in needs and unit != {needed!r}]")])


def fails(name, source):
    """Why the case NAME fails on the gate of SOURCE, or None."""
    with tempfile.TemporaryDirectory() as directory:
        try:
            CASES[name](Host(source, directory))
        except AssertionError as e:
            return str(e)
    return None


def main():
    failed = False
    for name in CASES:
        why = fails(name, SOURCE)
        if why is not None:
            print(f"nixbot: {name}: {why}")
            failed = True
    for mutant, (name, replaced) in MUTANTS.items():
        source = SOURCE
        for old, new in replaced:
            if old not in source:
                sys.exit(f"nixbot mutant {mutant}: the gate has no {old!r}")
            source = source.replace(old, new)
        why = fails(name, source)
        if why is None:
            print(f"nixbot mutant {mutant} is not told apart on {name}")
            failed = True
        else:
            print(f"nixbot mutant {mutant} rejected on {why[:160]!r}")
    print(f"nixbot: {len(CASES)} cases, {len(MUTANTS)} mutants")
    sys.exit(failed)


main()
