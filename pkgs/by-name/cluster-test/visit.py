# The test driver's script for `cluster-test up`: starts the machines, waits
# until Flux has applied every unit, writes to $VISIT_DIR what a visitor needs,
# and then waits to be interrupted.
import os
import select
import time
from pathlib import Path

visit = Path(os.environ["VISIT_DIR"])
began = time.time()


def has_terminal():
    if not os.isatty(0):
        return False
    terminal = select.poll()
    terminal.register(0, select.POLLOUT)
    return not any(event & select.POLLHUP for _, event in terminal.poll(0))


# A closed window does not always interrupt what ran in it, and the machines
# would stay with their memory and ports.
had_terminal = has_terminal()


def leave_with_terminal():
    if had_terminal and not has_terminal():
        raise SystemExit("the terminal is gone")


def done(name, since):
    now = time.time()
    print(f"=== {now - since:.1f} s, {now - began:.1f} s since the start: {name}", flush=True)


start_all()
print("=== case the server starts k3s", flush=True)
server.wait_for_unit("k3s", timeout=600)
server.succeed(
    "install -d -m 700 /root/.ssh && cat > /root/.ssh/authorized_keys << 'EOF'\n"
    + (visit / "key.pub").read_text()
    + "EOF"
)
kubeconfig = server.succeed("cat /etc/rancher/k3s/k3s.yaml")
(visit / "kubeconfig").touch(mode=0o600)
(visit / "kubeconfig").write_text(kubeconfig.replace("127.0.0.1:6443", "127.0.0.1:16443"))
done("the server starts k3s", began)

applied = set()
last = time.time()
while True:
    leave_with_terminal()
    # Short answers only: the console the driver reads once garbled 14 kB of JSON.
    _, out = server.execute(
        "kubectl get kustomizations -n flux-system -o jsonpath="
        "'{range .items[*]}{.metadata.name}={.status.conditions[?(@.type==\"Ready\")].status}{\"\\n\"}{end}' 2>/dev/null"
    )
    units = dict(line.split("=", 1) for line in out.splitlines() if "=" in line)
    for name, ready in units.items():
        if name not in applied and ready == "True":
            applied.add(name)
            done(f"Flux has applied the unit {name}", last)
            last = time.time()
    # `fleet` brings the others, so once it is ready all of them are listed.
    if "fleet" in applied and len(applied) == len(units):
        break
    if time.time() - began > 1800:
        raise Exception(f"after 30 minutes Flux has applied only {sorted(applied)}")
    time.sleep(2)

status, names = server.execute(
    "kubectl get httproutes -A -o jsonpath='{range .items[*]}{.spec.hostnames[0]}{\"\\n\"}{end}' 2>/dev/null"
)
if status == 0 and names.strip():
    (visit / "root.crt").write_text(server.succeed("cat /var/lib/cluster-keys/root.crt"))
    (visit / "hosts").write_text("\n".join(sorted(set(names.split()))) + "\n")
status, password = server.execute("cat /var/lib/cluster-keys/password")
if status == 0:
    (visit / "password").touch(mode=0o600)
    (visit / "password").write_text(password)

print("=== up", flush=True)
while True:
    leave_with_terminal()
    time.sleep(5)
