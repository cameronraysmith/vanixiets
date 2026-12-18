"""The integration test's terminal: tty-driver.py ANSWER REPORT COMMAND...

Runs COMMAND in a new session whose controlling terminal, stdin and stderr
are a fresh pseudo-terminal, stdout the driver's. Once "Passphrase for" shows
and echo is off (or after 3 s, so an echoing prompt is answered too), types
the bytes of the file ANSWER. REPORT gets exit=, prompted= and echo_after=
(ECHO after COMMAND exits), REPORT.tty all the terminal showed."""

import os
import select
import sys
import termios
import time

answer_path, report_path, command = sys.argv[1], sys.argv[2], sys.argv[3:]
with open(answer_path, "rb") as f:
    answer = f.read()

master, slave = os.openpty()
name = os.ttyname(slave)
stdout = os.dup(1)
pid = os.fork()
if pid == 0:
    os.close(master)
    os.login_tty(slave)
    os.dup2(stdout, 1)
    os.close(stdout)
    try:
        os.execvp(command[0], command)
    finally:
        os._exit(127)
os.close(slave)
os.close(stdout)


def echo_on():
    # Reopened by name each time: macOS revokes the session's descriptors
    # when its leader exits.
    fd = os.open(name, os.O_RDWR | os.O_NOCTTY)
    try:
        return bool(termios.tcgetattr(fd)[3] & termios.ECHO)
    finally:
        os.close(fd)


shown = b""
sent = not answer
status = None
deadline = time.monotonic() + 60
while True:
    ready, _, _ = select.select([master], [], [], 0.05)
    chunk = b""
    if ready:
        try:
            chunk = os.read(master, 4096)
        except OSError:
            pass
        shown += chunk
    if status is None:
        done, wait_status = os.waitpid(pid, os.WNOHANG)
        if done:
            status = str(os.waitstatus_to_exitcode(wait_status))
        elif time.monotonic() > deadline:
            os.kill(pid, 9)
            os.waitpid(pid, 0)
            status = "timeout"
    if status is not None and not chunk:
        break
    if not sent and b"Passphrase for" in shown:
        until = time.monotonic() + 3
        while echo_on() and time.monotonic() < until:
            time.sleep(0.01)
        os.write(master, answer)
        sent = True

with open(report_path, "w") as f:
    f.write(f"exit={status}\n")
    f.write(f"prompted={int(b'Passphrase for' in shown)}\n")
    f.write(f"echo_after={int(echo_on())}\n")
with open(report_path + ".tty", "wb") as f:
    f.write(shown)
