"""Finishing a confirmed release, for fleet-converge-health right after the
confirmation and for fleet-converge-gate when that was interrupted: make the
release the system the host starts from, and the convergence line.

The configuration of either program carries host, profile, currentSystem,
startUpTimeout, startUpGrace, startUpPosted and post (modules/lib/fleet-convergence.nix).
"""

import json
import os
import re
import signal
import subprocess
import tempfile
import time

# The Main: trailer names the commit; the other lines of the message do not.
TRAILER = re.compile(r"^Main:[ \t]*(\S+)[ \t]*$", re.MULTILINE)


def main_commit(message):
    """The Main: trailer of the deploy commit, or None unless it names one."""
    found = TRAILER.findall((message or "").strip().split("\n\n")[-1])
    return found[0] if len(found) == 1 else None


def run_bounded(argv, deadline, grace):
    """Why argv failed or did not end by the deadline, or None."""
    return read_bounded(argv, deadline, grace)[0]


def read_bounded(argv, deadline, grace, environment=None):
    """What run_bounded says of argv, and what argv printed. Its whole
    process group is told to stop then, and killed `grace` seconds later:
    switch-to-configuration runs the boot loader's installer as a child, which
    would otherwise go on. Neither it nor its output is waited for once it was
    killed, since a process blocked on the disk does not end, and a caller may
    hold a lock."""
    with tempfile.TemporaryFile() as output:
        try:
            child = subprocess.Popen(argv, stdin=subprocess.DEVNULL, stdout=output, stderr=subprocess.STDOUT, start_new_session=True, env=environment)
        except OSError as e:
            return f"{argv[0]} could not run: {e}", ""
        try:
            status = child.wait(timeout=max(0, deadline - time.monotonic()))
        except subprocess.TimeoutExpired:
            os.killpg(child.pid, signal.SIGTERM)
            try:
                child.wait(timeout=grace)
            except subprocess.TimeoutExpired:
                os.killpg(child.pid, signal.SIGKILL)
            return f"`{' '.join(argv)}` did not end in time and was stopped", ""
        output.seek(0)
        said = output.read().decode(errors="replace")
        if status == 0:
            return None, said
        return f"`{' '.join(argv)}` ended with status {status}: {said.strip()[-500:] or 'no output'}", said


def set_start_up(config, closure, darwin=False):
    """Make closure the system the host starts from: the system profile, then
    on NixOS the boot entry, both within startUpTimeout seconds. Why it failed, or
    None. Repeating it adds no generation. A step stopped half way leaves the
    previous boot entry, which both boot loaders' installers replace by a
    rename at their end. Only GRUB reinstalling itself on the disk, as it does
    when its own package changed, must not be cut, which is why the bound is
    far above what a step takes. The bound is not all that can cut the step:
    the health check runs in comin's unit, so stopping comin stops the
    installer too."""
    deadline = time.monotonic() + config["startUpTimeout"]
    grace = config["startUpGrace"]
    why = run_bounded(["nix-env", "-p", config["profile"], "--set", closure], deadline, grace)
    if why is None and not darwin:
        why = run_bounded([f"{closure}/bin/switch-to-configuration", "boot"], deadline, grace)
    return why


def generation_number(config, closure):
    """N of the <profile>-N-link the system profile names, when that
    generation's system is the closure and the running system."""
    profile = config["profile"]
    link = os.readlink(profile) if os.path.islink(profile) else ""
    m = re.fullmatch(re.escape(os.path.basename(profile)) + r"-([0-9]+)-link", os.path.basename(link))
    if m and os.path.realpath(profile) == os.path.realpath(closure) == os.path.realpath(config["currentSystem"]):
        return m.group(1)
    return None


def convergence_line(config, deploy, commit, closure):
    line = {"host": config["host"], "kind": "converged", "converged": deploy, "commit": commit, "closure": closure}
    generation = generation_number(config, closure)
    if generation is not None:
        line["generation"] = generation
    return line


def send_post(path, title, message, priority):
    """Post through the ntfy client the file at path names; the exception
    that stopped it, or None."""
    try:
        with open(path) as f:
            settings = json.load(f)
        argv = [settings["command"], message, settings["topic"], "-H", f"Priority: {priority}", "-H", f"Title: {title}"]
        subprocess.run(argv, env={**os.environ, "NTFY_TOKEN_FILE": settings["tokenFile"]}, check=True, timeout=30)
        return None
    except (OSError, ValueError, KeyError, subprocess.CalledProcessError, subprocess.TimeoutExpired) as e:
        return e


def report_start_up_failure(config, uuid, commit, closure, why):
    """Post once per generation, at high priority, that a confirmed release is
    not the system the host starts from. What to print about it: the health
    check and every run of the gate that tries the step again find the file
    startUpPosted of a post that went; one that did not go is tried again."""
    host = config["host"]
    said = f"{host}: {closure} is running and confirmed, but could not be set as the boot default: {why}"
    try:
        with open(config["startUpPosted"]) as f:
            if f.read().strip() == uuid:
                return said
    except OSError:
        pass
    message = (
        f"{host} runs main {(commit or '?')[:12]}, which is healthy and confirmed, but could not set it as the boot default: {why}. "
        f"Nothing was rolled back, but a restart may boot the previous system, so avoid restarting {host}. The step is retried every 5 minutes. "
        f"Log on {host}: /var/log/fleet-converge-gate.log."
    )
    failed = send_post(config["post"], f"{host} could not set main {(commit or '?')[:12]} as the boot default", message, "high")
    if failed is not None:
        return f"{said}; sending the notification also failed ({type(failed).__name__})"
    os.makedirs(os.path.dirname(config["startUpPosted"]), exist_ok=True)
    with open(config["startUpPosted"], "w") as f:
        f.write(uuid)
    return said
