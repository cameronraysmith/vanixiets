"""Run around one Rauthy server; every subcommand takes the instance's JSON file.

serve      each start, as the server's user: write the secrets file and the
           bootstrap directory into the runtime directory, from credentials,
           and become the server given as the remaining arguments. Ends with
           status 78 where only a person can help, and then is not repeated
started    after each start, as the server's user: wait until the server
           answers; on the first start make passwords impossible, create the
           administrator and delete the account Rauthy made for itself. It is
           part of the start, so its failure stops the server
link       as root, at a terminal only: ask for an account's address and print
           its newest valid one-time link. The address is no argument, because
           sudo writes those to the journal
record     each night, as the server's user: add the journal's deletions to
           deletions.txt beside the finished copies
deletions  as root: print the accounts deleted since a time
forbid-passwords
           as root: make passwords impossible again and remove those set
restore    as root: replace the server's database by one backup, or go back

`link`, `restore` and `forbid-passwords` leave a line in the journal and send a
mail to those concerned, `link` before it prints the link.

What an agent runs and reads is collected and leaves the host. So `link` refuses
without a terminal, and the other commands then name accounts by number only.
That guards against accident, not against somebody who makes a terminal.

Secrets are read from files and never appear in an argument or in the output,
except the link, which is the output.
"""

import contextlib
import email.message
import email.utils
import hashlib
import json
import os
import pathlib
import pwd
import re
import secrets
import shutil
import smtplib
import sqlite3
import ssl
import struct
import subprocess
import sys
import syslog
import time
import urllib.error
import urllib.request

# No password is at least 1024 and at most 8 characters long, so Rauthy
# refuses every one: in the form behind an e-mailed link, on the account page
# and from an administrator. It has no switch of its own for this.
NO_PASSWORD = {
    "length_min": 1024,
    "length_max": 8,
    "include_lower_case": None,
    "include_upper_case": None,
    "include_digits": None,
    "include_special": None,
    "valid_days": None,
    "not_recently_used": None,
}

# The same policy as Rauthy stores it: two numbers and six absent ones.
NO_PASSWORD_STORED = struct.pack("<ii6x", NO_PASSWORD["length_min"], NO_PASSWORD["length_max"])

# What a restore replaces; all else in the state directory stays.
STATE = (
    "first-start.json",
    "logs",
    "logs_cache",
    "state_machine/db",
    "state_machine/lock",
    "state_machine/restored_backup",
    "state_machine/snapshots",
    "state_machine_cache",
)

KEY_NAME = "first-start"
KEY_SECONDS = 3600
RIGHTS = {
    "ApiKeys": ["delete"],
    "Secrets": ["update"],
    "Users": ["read", "create", "delete"],
}
BACKUP_NAME = re.compile(r"backup_node_1_(\d+)\.sqlite")
WRITTEN = re.compile(r"# written (\d+)")
DELETION = re.compile(r"\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ [A-Za-z0-9]+ (owner|administrator)")


def refuse(reason):
    """End a start that would fail the same way again; the unit does not repeat it."""
    print(reason, file=sys.stderr)
    sys.exit(78)


def credential(name):
    path = pathlib.Path(os.environ["CREDENTIALS_DIRECTORY"], name)
    return path.read_text().rstrip("\n")


def database(instance):
    return pathlib.Path(instance["stateDirectory"], "state_machine/db/hiqlite.db")


def first_start_file(instance):
    return pathlib.Path(instance["stateDirectory"], "first-start.json")


def write_private(path, text):
    """Write by rename, so that no reader sees a part."""
    partial = path.with_name(f"{path.name}.partial")
    partial.unlink(missing_ok=True)
    with open(os.open(partial, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "w") as out:
        out.write(text)
    partial.rename(path)


def encryption_keys(instance):
    """The keys, the active one first; refuses one that replaced another of its number."""
    keys = {f"k{number}": credential(f"encryption-{number}") for number in instance["encryptionKeys"]}
    record = pathlib.Path(instance["stateDirectory"], "encryption-keys.json")
    known = json.loads(record.read_text()) if record.exists() else {}
    current = {name: hashlib.sha256(key.encode()).hexdigest() for name, key in keys.items()}
    for name, digest in current.items():
        if known.get(name, digest) != digest:
            refuse(
                f"The encryption key {name[1:]} is not the one this database was written with. "
                "Put the former value back from the repository's history. "
                "To replace a key, choose a new number as encryptionKey."
            )
    for name in known.keys() - keys.keys():
        print(
            f"The encryption key {name[1:]} was in use here and is no longer given. What is still "
            "encrypted with it, also in older backups, can not be read: add it to olderEncryptionKeys."
        )
    if known | current != known:
        write_private(record, json.dumps(known | current))
    return keys


def passwords(instance):
    """What lets somebody have a password, or None."""
    stored = query(instance, "SELECT data FROM config WHERE id = 'password_policy'")
    if stored != [(NO_PASSWORD_STORED,)]:
        return "An administrator changed the password policy"
    if query(instance, "SELECT 1 FROM users WHERE password IS NOT NULL LIMIT 1"):
        return "An account has a password"


def refuse_passwords(instance):
    if reason := passwords(instance):
        refuse(
            f"{reason}, and this server allows no passwords, so it does not start. "
            f"As root, `{instance['unit']} forbid-passwords` removes the passwords, resets the policy and starts the server."
        )


def prepare(instance):
    os.umask(0o077)
    runtime = pathlib.Path(os.environ["RUNTIME_DIRECTORY"])
    keys = encryption_keys(instance)
    cluster = credential("cluster")
    # A JSON string is a TOML basic string, and a list of them an array.
    lines = [
        "[cluster]",
        f"secret_raft = {json.dumps('raft-' + cluster)}",
        f"secret_api = {json.dumps('api-' + cluster)}",
        "[encryption]",
        f"keys = {json.dumps([f'{name}/{key}' for name, key in keys.items()])}",
        f"key_active = {json.dumps(next(iter(keys)))}",
    ]
    if instance["mail"]:
        lines += ["[email]", f"smtp_password = {json.dumps(credential('smtp'))}"]
    (runtime / "secrets.toml").write_text("\n".join(lines) + "\n")

    bootstrap = runtime / "bootstrap"
    shutil.rmtree(bootstrap, ignore_errors=True)
    bootstrap.mkdir()
    clients = [
        client
        | (
            {"secret": {"Plain": credential(f"client-{client['id']}")}}
            if client["id"] in instance["confidentialClients"]
            else {}
        )
        for client in instance["clients"]
    ]
    # Rauthy makes those that are missing, and leaves the people in the others.
    (bootstrap / "groups.json").write_text(json.dumps([{"name": group} for group in instance["groups"]]))
    (bootstrap / "managed.json").write_text(json.dumps({"clients": instance["removedClients"]}))

    first = first_start_file(instance)
    if "HQL_BACKUP_RESTORE" in os.environ:
        first.unlink(missing_ok=True)
    elif first.exists() and json.loads(first.read_text()).get("failed"):
        refuse(
            "The first start failed half-way, so the server stays down. It holds nothing yet: "
            f"empty {instance['stateDirectory']} and start it again."
        )
    elif not database(instance).exists():
        key = {"secret": secrets.token_hex(32), "exp": int(time.time()) + KEY_SECONDS}
        write_private(first, json.dumps(key))
        # Rauthy reads this file only while its database is empty.
        access = [{"group": group, "access_rights": rights} for group, rights in RIGHTS.items()]
        (bootstrap / "api_keys.json").write_text(
            json.dumps(
                [{"name": KEY_NAME, "exp": key["exp"], "secret": {"Plain": key["secret"]}, "access": access}]
            )
        )
    elif not first.exists():
        refuse_passwords(instance)
    # The first start makes this client itself and fails on a second one.
    if instance["builtInClient"] and not first.exists():
        clients.append(instance["builtInClient"])
    (bootstrap / "clients.json").write_text(json.dumps(clients))


def serve(instance, *program):
    prepare(instance)
    sys.stdout.flush()
    os.execv(program[0], program)


def running():
    """Whether systemd's main process, the server, still runs."""
    main = os.environ.get("MAINPID")
    if main:
        try:
            os.kill(int(main), 0)
        except ProcessLookupError:
            return False
    return True


def wait_for_server(instance, seconds=80):
    url = f"http://127.0.0.1:{instance['port']}/auth/v1/health"
    deadline = time.monotonic() + seconds
    while True:
        try:
            with urllib.request.urlopen(url, timeout=5):
                return
        except OSError:
            if not running():
                sys.exit("The server ended before it answered")
            if time.monotonic() > deadline:
                sys.exit(f"{url} did not answer within {seconds} s")
            time.sleep(0.5)


def started(instance):
    """On a first start each step may run again, so one that got no answer leaves no mark.

    The next start finds what the last one did, with the same key, and once
    that has expired the first refusal leaves the mark.
    """
    wait_for_server(instance)
    first = first_start_file(instance)
    if not first.exists():
        refuse_passwords(instance)
        return
    key = json.loads(first.read_text())
    earlier = key.get("done", False)

    def fail(reason):
        """Stop the server, and keep `prepare` from starting it again."""
        write_private(first, json.dumps(key | {"failed": True}))
        sys.exit(f"The first start failed. {reason}")

    def call(method, path, body=None, accept=()):
        request = urllib.request.Request(
            f"http://127.0.0.1:{instance['port']}/auth/v1{path}",
            method=method,
            data=None if body is None else json.dumps(body).encode(),
            headers={
                "Authorization": f"API-Key {KEY_NAME}${key['secret']}",
                "Content-Type": "application/json",
            },
        )
        try:
            with urllib.request.urlopen(request, timeout=30) as response:
                text = response.read()
        except urllib.error.HTTPError as error:
            if error.code in accept:
                return None
            fail(f"{method} {path}: {error.code} {error.read().decode(errors='replace')}")
        return json.loads(text) if text[:1] in (b"{", b"[") else None

    if not earlier:
        policy = call("PUT", "/password_policy", NO_PASSWORD)
        if (policy["length_min"], policy["length_max"]) != (1024, 8):
            fail(f"Rauthy changed the password policy it was given: {policy}")
        users = {user["email"]: user["id"] for user in call("GET", "/users")}
        if instance["administrator"] not in users:
            call(
                "POST",
                "/users",
                {
                    "email": instance["administrator"],
                    "given_name": "Administrator",
                    "language": "en",
                    "roles": ["rauthy_admin"],
                    "groups": [],
                },
            )
        if instance["builtInAdministrator"] in users:
            call("DELETE", f"/users/{users[instance['builtInAdministrator']]}")
        write_private(first, json.dumps(key | {"done": True}))
    # An earlier start that got this far may have deleted it already.
    call("DELETE", f"/api_keys/{KEY_NAME}", accept=(401, 403, 404) if earlier else ())
    first.unlink()
    print(f"first start done; `{instance['unit']} link` prints the administrator's link")


@contextlib.contextmanager
def as_server(instance):
    """The server's user, for everything in its directory.

    SQLite then leaves no file of root's there, and a link that the server
    planted leads root nowhere the server could not go itself.
    """
    if os.geteuid() != 0:
        yield
        return
    user = pwd.getpwnam(instance["unit"])
    groups = os.getgroups()
    os.setgroups([])
    os.setegid(user.pw_gid)
    os.seteuid(user.pw_uid)
    try:
        yield
    finally:
        os.seteuid(0)
        os.setegid(0)
        os.setgroups(groups)


def query(instance, sql, *parameters):
    with as_server(instance), contextlib.closing(
        sqlite3.connect(f"file:{database(instance)}?mode=ro", uri=True, timeout=10)
    ) as connection:
        return connection.execute(sql, parameters).fetchall()


def caller():
    """Who runs the command: the login that sudo or su does not change, or SUDO_USER, or nobody known."""
    with contextlib.suppress(OSError, KeyError, ValueError):
        login = int(pathlib.Path("/proc/self/loginuid").read_text())
        if login != 2**32 - 1:
            return pwd.getpwuid(login).pw_name
    return re.sub(r"[^A-Za-z0-9._-]", "?", os.environ.get("SUDO_USER", "")) or "unknown"


NOTICES = {
    "link": {
        "en": (
            "A sign-in link for your account was made",
            "At {when} a one-time link for your account at {domain} was made on the server itself, by its "
            "administration. With it somebody can register a passkey and sign in to your account.\n\n"
            "If you asked for it, there is nothing to do. If you did not, open "
            "https://{domain}/auth/v1/account, delete every passkey there that is not yours, and tell the "
            "people who run this service.",
        ),
        "de": (
            "Ein Anmeldelink für Ihr Konto wurde erstellt",
            "Um {when} hat die Verwaltung von {domain} auf dem Server selbst einen Einmal-Link für Ihr Konto "
            "erstellt. Damit kann jemand einen Passkey anlegen und sich an Ihrem Konto anmelden.\n\n"
            "Wenn Sie darum gebeten haben, ist nichts zu tun. Wenn nicht, öffnen Sie "
            "https://{domain}/auth/v1/account, löschen Sie dort jeden Passkey, der nicht Ihnen gehört, und "
            "sagen Sie denen Bescheid, die diesen Dienst betreiben.",
        ),
    },
    "restore": {
        "en": (
            "A backup was restored",
            "At {when} {by} restored a backup of {domain} on the server ({outcome}). After a restore, accounts "
            "and passkeys are as they were when the backup was made. If none of you did this, somebody else "
            "has the server.",
        ),
        "de": (
            "Eine Sicherung wurde zurückgespielt",
            "Um {when} hat {by} auf dem Server eine Sicherung von {domain} zurückgespielt ({outcome}). Danach "
            "sind Konten und Passkeys so, wie sie bei der Sicherung waren. Wenn das niemand von Ihnen war, "
            "hat jemand anderes den Server.",
        ),
    },
    "forbid-passwords": {
        "en": (
            "Passwords were removed",
            "At {when} {by} made passwords impossible again at {domain} and removed those that were set "
            "({outcome}). That is needed only after an administrator allowed them. If none of you did, "
            "somebody else has an administrator's account.",
        ),
        "de": (
            "Passwörter wurden entfernt",
            "Um {when} hat {by} Passwörter bei {domain} wieder unmöglich gemacht und die vorhandenen entfernt "
            "({outcome}). Das ist nur nötig, nachdem ein Administrator sie erlaubt hat. Wenn das niemand von "
            "Ihnen war, hat jemand anderes ein Administratorkonto.",
        ),
    },
}


def send(instance, messages):
    mail = instance["mail"]
    context = ssl.create_default_context()
    if mail["tls"] == "tls":
        server = smtplib.SMTP_SSL(mail["server"], mail["port"], timeout=15, context=context)
    else:
        server = smtplib.SMTP(mail["server"], mail["port"], timeout=15)
    with server:
        if mail["tls"] == "starttls":
            server.starttls(context=context)
        if mail["tls"] != "danger-insecure":
            password = pathlib.Path(instance["mailPasswordFile"]).read_text().rstrip("\n")
            server.login(mail["username"], password)
        for message in messages:
            server.send_message(message)


def tell(instance, command, people, account=None, outcome="done"):
    """Mail the people, `[(address, language)]`, then write the line, which says how the mail went."""
    by = caller()
    when = time.strftime("%Y-%m-%d %H:%M UTC", time.gmtime())
    state = "interrupted"
    try:
        if not instance["mail"]:
            state = "not-configured"
        elif not people:
            state = "nobody-to-tell"
        else:
            messages = []
            for address, language in people:
                subject, text = NOTICES[command]["de" if language == "de" else "en"]
                message = email.message.EmailMessage()
                message["From"] = instance["mail"]["from"]
                message["To"] = address
                message["Date"] = email.utils.formatdate()
                message["Subject"] = f"{instance['domain']}: {subject}"
                message.set_content(
                    text.format(when=when, by=by, domain=instance["domain"], outcome=outcome) + "\n"
                )
                messages.append(message)
            send(instance, messages)
            state = "sent"
    # Whatever goes wrong with a mail, the command goes on and says so.
    except Exception as error:
        state = "failed"
        print(f"The mail could not be sent: {type(error).__name__}", file=sys.stderr)
    finally:
        whose = f" account={account}" if account else ""
        syslog.openlog(instance["usedTag"])
        syslog.syslog(syslog.LOG_NOTICE, f"{command}{whose} by={by} outcome={outcome} mail={state}")
    print(f"Written to the journal; mail to those concerned: {state}", file=sys.stderr)


def administrators(instance):
    """`{address: language}`, empty where no database can be read."""
    with contextlib.suppress(sqlite3.Error):
        return {
            address: language
            for address, language, roles in query(instance, "SELECT email, language, roles FROM users")
            if "rauthy_admin" in roles.split(",")
        }
    return {}


@contextlib.contextmanager
def told(instance, command):
    """Tell the administrators, however the command ends.

    Those from before it too: a restore removes one made since the backup, who
    would most want to know.
    """
    before = administrators(instance)
    outcome = "failed"
    try:
        yield
        outcome = "done"
    finally:
        people = before | administrators(instance)
        tell(instance, command, list(people.items()), outcome=outcome)


def at_terminal():
    return sys.stdin.isatty() and sys.stdout.isatty()


def link(instance):
    if not at_terminal():
        sys.exit(
            "This command works at a terminal only: the address and the link must not get into a file, "
            "a command line or the record of an agent's session."
        )
    address = input("E-mail address of the account: ").strip()
    found = query(
        instance,
        "SELECT magic_links.id, users.id, users.language, magic_links.usage FROM magic_links "
        "JOIN users ON users.id = magic_links.user_id "
        "WHERE users.email = ? AND NOT magic_links.used AND magic_links.exp > ? "
        "ORDER BY magic_links.exp DESC LIMIT 1",
        address.lower(),
        int(time.time()),
    )
    if not found:
        sys.exit(f"{address} has no valid link; ask for a new one on the sign-in page, then run this again")
    identifier, user, language, usage = found[0]
    tell(instance, "link", [(address, language)], account=user)
    print(f"https://{instance['domain']}/auth/v1/users/{user}/reset/{identifier}?type={usage.split('$')[0]}")


def deletions_file(instance):
    return pathlib.Path(instance["stateDirectory"], "state_machine/backups/deletions.txt")


def recorded(instance, carried=None):
    """Lines `<UTC time> <account> <owner|administrator>`, oldest first, of the list, one carried here and the journal.

    Anybody on the host can write under the tag, but not as nginx's unit.
    """
    entries = subprocess.run(
        [
            "journalctl",
            "--quiet",
            "--output=json",
            f"--identifier={instance['deletedTag']}",
            "_SYSTEMD_UNIT=nginx.service",
        ],
        check=True,
        capture_output=True,
        text=True,
    ).stdout.splitlines()
    lines = set()
    with as_server(instance):
        if deletions_file(instance).is_file():
            lines.update(deletions_file(instance).read_text().splitlines())
    if carried and carried.is_file():
        lines.update(carried.read_text().splitlines())
    for entry in map(json.loads, entries):
        when = time.gmtime(int(entry["__REALTIME_TIMESTAMP"]) // 1000000)
        lines.add(f"{time.strftime('%Y-%m-%dT%H:%M:%SZ', when)} {entry['MESSAGE']}")
    lines = {line for line in lines if not WRITTEN.fullmatch(line)}
    known = {line for line in lines if DELETION.fullmatch(line)}
    if known != lines:
        print(f"Skipped {len(lines - known)} lines that are no deletions", file=sys.stderr)
    return sorted(known)


def record(instance, carried=None):
    """Only adds, so neither a rotated journal nor a new host empties the file."""
    lines = [f"# written {int(time.time())}", *recorded(instance, carried)]
    with as_server(instance):
        file = deletions_file(instance)
        file.parent.mkdir(exist_ok=True)
        write_private(file, "".join(f"{line}\n" for line in lines))


def deletions(instance, since="0"):
    oldest = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(int(since)))
    present = dict(query(instance, "SELECT id, email FROM users"))
    if not at_terminal():
        present = dict.fromkeys(present)
    for line in recorded(instance):
        when, user, by = line.split()
        if when < oldest:
            continue
        back = "IS BACK" if user in present else "gone"
        whose = f" as {present[user]}" if present.get(user) else ""
        print(f"{when} {user} by {by}: {back}{whose}")


def forbid_passwords(instance):
    with told(instance, "forbid-passwords"):
        unit = f"{instance['unit']}.service"
        subprocess.run(["systemctl", "stop", unit], check=True)
        with as_server(instance), contextlib.closing(sqlite3.connect(database(instance))) as connection:
            with connection:
                had = connection.execute("SELECT id, email FROM users WHERE password IS NOT NULL").fetchall()
                connection.execute("UPDATE users SET password = NULL, password_expires = NULL")
                connection.execute(
                    "UPDATE config SET data = ? WHERE id = 'password_policy'", (NO_PASSWORD_STORED,)
                )
        # Rauthy keeps the policy and the accounts here too.
        with as_server(instance):
            for cache in ("logs_cache", "state_machine_cache"):
                shutil.rmtree(pathlib.Path(instance["stateDirectory"], cache), ignore_errors=True)
        subprocess.run(["systemctl", "start", unit], check=True)
        print("Passwords are disabled again. Accounts that had one:")
        for user, address in had:
            print(address if at_terminal() else user)


def move(source, target):
    for part in STATE:
        if (source / part).exists():
            (target / part).parent.mkdir(parents=True, exist_ok=True)
            (source / part).rename(target / part)


def lacks_deletions(instance, source):
    """Why the list beside a copy cannot name every account deleted before the copy was made, if so."""
    listed = source.with_name(deletions_file(instance).name)
    if not listed.is_file():
        return f"{listed} is missing"
    # Copying or unpacking changes a file's time, so both say it themselves: the
    # list, which the nightly unit writes anew after the copy, in its first line.
    made = BACKUP_NAME.fullmatch(source.name)
    if not made:
        return f"{source.name} does not say when it was made; give the copy the name back that Rauthy gave it"
    written = WRITTEN.fullmatch(listed.read_text().partition("\n")[0])
    if not written:
        return f"{listed} does not say when it was written"
    if int(written[1]) < int(made[1]):
        return f"{listed} is older than the copy"
    return None


def restore(instance, *arguments):
    accepted = "--without-deletions" in arguments
    files = [argument for argument in arguments if argument != "--without-deletions"]
    if len(files) != 1:
        sys.exit(f"usage: {instance['unit']} restore [--without-deletions] <backup file>")
    source = pathlib.Path(files[0])
    if not source.is_file():
        sys.exit(f"{source} is not a file")
    lack = lacks_deletions(instance, source)
    if lack and not accepted:
        sys.exit(
            f"Nothing was changed: {lack}. Accounts that were deleted could be restored without being listed. "
            "Use a copy with a newer list beside it, or restore without the check with\n"
            f"  {instance['unit']} restore --without-deletions {source}"
        )
    with told(instance, "restore"):
        replace(instance, source)


def replace(instance, source):
    unit = instance["unit"]
    state = pathlib.Path(instance["stateDirectory"])
    # Rauthy restores one path once, so each restore needs a name of its own.
    staged = state / f"restore-{int(time.time())}.sqlite"
    environment = pathlib.Path(instance["restoreEnvironment"])
    former = state / "before-restore"
    if former.exists():
        sys.exit(f"{former} holds the database from before a restore that was cut off. Move it elsewhere first.")

    subprocess.run(["systemctl", "stop", f"{unit}.service"], check=True)
    # The directory may be gone.
    subprocess.run(["systemd-tmpfiles", "--create", f"--prefix={state}"], check=True)
    with as_server(instance):
        had = database(instance).exists()
        move(state, former)
    try:
        # Only root may be able to read the backup.
        with source.open("rb") as copied, as_server(instance):
            with open(os.open(staged, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "wb") as out:
                shutil.copyfileobj(copied, out)
        environment.write_text(f"HQL_BACKUP_RESTORE=file:{staged}\n")
        # Returns once the server answers.
        answers = subprocess.run(["systemctl", "start", f"{unit}.service"]).returncode == 0
    finally:
        environment.unlink(missing_ok=True)
        with as_server(instance):
            staged.unlink(missing_ok=True)
    if not answers:
        subprocess.run(["systemctl", "stop", f"{unit}.service"], check=True)
        with as_server(instance):
            for part in STATE:
                path = state / part
                if path.is_dir():
                    shutil.rmtree(path)
                else:
                    path.unlink(missing_ok=True)
            move(former, state)
            shutil.rmtree(former, ignore_errors=True)
        failed = f"The server did not start with {source}; `journalctl -u {unit}` says why."
        if not had:
            sys.exit(f"{failed} There was no database before, so there is none now, and the server is stopped.")
        subprocess.run(["systemctl", "start", f"{unit}.service"], check=True)
        sys.exit(f"{failed} It runs again on the database it had before.")
    with as_server(instance):
        shutil.rmtree(former, ignore_errors=True)

    # A list that came with the copy names what this host's journal cannot.
    record(instance, source.with_name(deletions_file(instance).name))

    match = BACKUP_NAME.fullmatch(source.name)
    since = match[1] if match else "<unix time of the backup>"
    print(
        f"""Restored {source}. Everything is as it was when the backup was made. What remains:
1. Sign in as an administrator at https://{instance['domain']}/auth/v1/admin and press
   "Invalidate All Sessions" under Sessions: sessions ended since then are valid again.
2. Delete the accounts again that were deleted since then and are back. This lists them:
   {unit} deletions {since}
   On a new host it knows them only from deletions.txt, if that lay beside the copy, and
   then not those of the last day before the host was lost."""
    )
    if match:
        deletions(instance, since)


COMMANDS = {
    "serve": serve,
    "started": started,
    "link": link,
    "record": record,
    "deletions": deletions,
    "forbid-passwords": forbid_passwords,
    "restore": restore,
}

if __name__ == "__main__":
    command, description, *rest = sys.argv[1:]
    COMMANDS[command](json.loads(pathlib.Path(description).read_text()), *rest)
