"""Run beside one ironstar; every subcommand takes the instance's JSON file.

../rauthy-instance/rauthy_instance.py does the same for Rauthy: look there for a fault found here.

serve    in the place of the server's program, with its command line behind the
         description: bring a build safely to the data, then become the program.
         A build that has the data already starts at once. Otherwise:
         1. copy database and tables into `versions/kept/<form>`, where the form
            is the number in the database that a build raises when an older one
            could not work with the data any more
         2. try the build on a copy of that copy, and end when it does not work
         3. when the trial raised the form, wait until the host starts from a system
            with this very service. Until then the release can still be taken back,
            by a server that restarts as well, and the build before it needs the
            data as they were
         4. write the build into `versions/build`, and start it on the data
         A build that is older than the form of the data, and had them before in the
         form of a kept copy, serves nothing and says how a person goes back to that copy:
         ending here would have the host reject the release that goes back
started  after each start, as the server's user: wait until the server answers, or
         until `serve` waits. It is part of the start, so its failure stops the server
copy     each night, as the server's user and with its settings: have the
         server copy its database into the backup directory, give that copy the
         tables, and delete copies older than three days
restore  as root: put a copy in the place of the database, and the folder
         `tables` beside the copy, if there is one, in the place of the tables.
         Only the server may open the database while it runs, so nothing here does:
         1. copy both into `restoring` and read the database there through, while
            the server runs; a bad file ends it here, with nothing changed
         2. stop the server
         3. move what is there now into `before-restore`
         4. move the checked copy into its place
         5. have the program end every session in it, which also brings an older
            copy up to date
         6. start the server
         7. rename `before-restore` to `replaced`; or, when the server does not
            take the copy, move everything back and start the server on it
"""

import contextlib
import json
import os
import pathlib
import pwd
import re
import shutil
import sqlite3
import subprocess
import sys
import time
import urllib.request

COPY_NAME = re.compile(r"ironstar_(\d+)\.db(\.unfinished.*)?")
KEEP_SECONDS = 3 * 24 * 3600
DATABASE = "ironstar.db"
JOURNAL = f"{DATABASE}-wal"
TABLES = "tables"
WAITING = "waiting"
LIST = "__manifest"


def remove(path):
    if path.is_dir() and not path.is_symlink():
        shutil.rmtree(path)
    else:
        path.unlink(missing_ok=True)


def move(source, target, names):
    for name in names:
        if (source / name).exists():
            (source / name).rename(target / name)


def keep(path):
    """On the disk, for a file as for the names in a directory."""
    opened = os.open(path, os.O_RDONLY)
    os.fsync(opened)
    os.close(opened)


def keep_folder(folder):
    """File by file: a sync of the whole host would wait for whatever else it writes."""
    for directory, _, files in os.walk(folder):
        for file in files:
            keep(pathlib.Path(directory, file))
        keep(directory)


def write(path, text):
    """Whole or not at all, also after a power cut."""
    new = path.with_name(f"{path.name}.new")
    with new.open("w") as file:
        file.write(text)
        file.flush()
        os.fsync(file.fileno())
    new.rename(path)
    keep(path.parent)


def read(path):
    return path.read_text() if path.exists() else None


def form_of(database):
    """Of a copy: only the server opens the database itself."""
    with contextlib.closing(sqlite3.connect(database)) as file:
        form = file.execute("PRAGMA user_version").fetchone()[0]
        # Files made with sqlx count their changes in a table, until ironstar has opened them once.
        old = "SELECT count(*) FROM sqlite_schema WHERE name = '_sqlx_migrations'"
        if form == 0 and file.execute(old).fetchone()[0]:
            form = file.execute("SELECT count(*) FROM _sqlx_migrations").fetchone()[0]
        return form


def copy_folder(source, target):
    """By bytes, shared where the file system can: a build that nobody has tried may write into any file."""
    subprocess.run(["cp", "-R", "--reflink=auto", source, target], check=True)


def try_build(instance, command, kept):
    """The form of the data after this build has worked with a copy of them.

    `ironstar try` does what a start does, short of its port and of the work people asked for.
    """
    trial = kept.parent.parent / "trial"
    remove(trial)
    copy_folder(kept, trial)
    environment = {name: value for name, value in os.environ.items() if not name.startswith("OTEL_")}
    environment |= {"IRONSTAR_DATABASE": str(trial / DATABASE), "IRONSTAR_DATA_DIR": str(trial / TABLES)}
    local = [word for word in command if word == "--local"]
    if subprocess.run([instance["program"], "try", *local], env=environment).returncode != 0:
        sys.exit(f"{instance['program']} does not work with a copy of the data. The data are untouched.")
    form = form_of(trial / DATABASE)
    remove(trial)
    return form


def starts_from(instance):
    """Whether a restart of the host brings this very service.

    Its description names the build. The running system is not asked, because it can be another
    one by now that has this service unchanged.
    """
    try:
        start_up = pathlib.Path(instance["startUpSystem"]).read_text().strip()
        unit = pathlib.Path(start_up, "etc/systemd/system", f"{instance['unit']}.service")
        return instance["description"] in unit.read_text()
    except OSError:
        return False


def tell_waiting(versions):
    # The start's own name, so that `started` takes no file of an earlier start for this one's.
    write(versions / WAITING, os.environ["INVOCATION_ID"])


def serve(instance, *command):
    state = pathlib.Path(instance["stateDirectory"])
    versions = state / "versions"
    kept = versions / "kept"
    mark = versions / "build"
    build = instance["program"]
    kept.mkdir(mode=0o700, parents=True, exist_ok=True)
    (versions / WAITING).unlink(missing_ok=True)

    before = read(mark)
    if before != build:
        if (state / DATABASE).exists():
            bring(instance, command, state, versions, before)
        write(mark, build)
        (versions / WAITING).unlink(missing_ok=True)
    os.execv(command[0], command)


def bring(instance, command, state, versions, before):
    build = instance["program"]
    kept = versions / "kept"
    new = versions / "kept.unfinished"
    remove(new)
    new.mkdir(mode=0o700)
    take(state / DATABASE, new, None, None)
    form = form_of(new / DATABASE)

    # The form that the data had, or got, when a build had them.
    forms = json.loads(read(versions / "forms") or "{}")
    if before:
        forms.setdefault(before, form)
    write(versions / "forms", json.dumps(forms))
    own = forms.get(build, form)
    if own < form and (kept / str(own)).exists():
        copy = kept / str(own) / DATABASE
        print(
            f"The data has format version {form}, which this ironstar is too old to read, so it does not serve.\n"
            f"`{instance['unit']} restore {copy}`, as root, restores the data to its last state in a format that this ironstar can read.\n"
            f"Data entered since then is lost. To keep it, deploy a release with the newer ironstar that wrote it.",
            flush=True,
        )
        tell_waiting(versions)
        while True:
            time.sleep(3600)

    if (state / TABLES).is_dir():
        copy_folder(state / TABLES, new / TABLES)
    else:
        (new / TABLES).mkdir()
    keep_folder(new)
    # Until the copy is whole again, no build may open the data at once.
    (versions / "build").unlink(missing_ok=True)
    keep(versions)
    # The data have this form still, so a copy of it that is there already is of no more use.
    remove(kept / str(form))
    new.rename(kept / str(form))
    keep(kept)

    after = try_build(instance, command, kept / str(form))
    if after != form:
        print(f"This ironstar migrates the data from format version {form} to {after}. It waits until this system is the one that the host boots.", flush=True)
        tell_waiting(versions)
        while not starts_from(instance):
            time.sleep(0.5)
    write(versions / "forms", json.dumps({**forms, build: after}))
    for number in sorted(int(copy.name) for copy in kept.iterdir())[:-2]:
        if number != form:
            remove(kept / str(number))


def started(instance, seconds=240):
    """Ends early when the server's process is gone, so that a restore soon goes back."""
    # Unset when the process is gone already.
    server = os.environ.get("MAINPID", "gone")
    deadline = time.monotonic() + seconds
    waiting = pathlib.Path(instance["stateDirectory"], "versions", WAITING)
    while True:
        if read(waiting) == os.environ.get("INVOCATION_ID", "none"):
            return
        try:
            with urllib.request.urlopen(instance["health"], timeout=5):
                return
        except OSError as error:
            if not pathlib.Path("/proc", server).exists():
                sys.exit("the server ended before it answered")
            if time.monotonic() > deadline:
                sys.exit(f"{instance['health']} did not answer within {seconds} s: {error}")
            time.sleep(0.2)


def copy(instance):
    if pathlib.Path(instance["stateDirectory"], "versions", WAITING).exists():
        # The program would open the database itself, because no server has it.
        # No failure of this unit, for which the host would reject a release.
        # Whoever takes the copies away reports that the newest is old.
        print("The server waits and has not opened its data, so there is no copy of today.")
        return
    directory = pathlib.Path(instance["backupDirectory"])
    now = int(time.time())
    subprocess.run([instance["program"], "copy", str(directory / f"ironstar_{now}.db")], check=True)
    copy_tables(pathlib.Path(instance["stateDirectory"], TABLES), directory / TABLES)
    for file in directory.iterdir():
        match = COPY_NAME.fullmatch(file.name)
        if match and (match[2] or int(match[1]) < now - KEEP_SECONDS):
            file.unlink()


def copy_tables(source, target):
    """Link the files of the tables, which the server writes once and never changes.

    The server may be making a table meanwhile. It writes the files of a table before it puts the
    table on the list, and the parts of a version of the list before the file in `_versions` that
    names them. So in this order nothing is missing that the linked list names. The database was
    copied before, and names no table that is not on the list yet.
    """
    new = target.with_name(f"{target.name}.unfinished")
    remove(new)
    versions = source / LIST / "_versions"
    if versions.is_dir():
        shutil.copytree(versions, new / LIST / "_versions", copy_function=os.link)
        others = shutil.ignore_patterns("_versions")
        shutil.copytree(source / LIST, new / LIST, copy_function=os.link, ignore=others, dirs_exist_ok=True)
    others = shutil.ignore_patterns(LIST)
    shutil.copytree(source, new, copy_function=os.link, ignore=others, dirs_exist_ok=True)
    # The folder has the time of its source; whoever backs it up asks how old the copy is.
    os.utime(new)
    remove(target)
    new.rename(target)


@contextlib.contextmanager
def as_server(user):
    """The server's user, so that root follows no link that somebody put into its directory."""
    if os.geteuid() != 0:
        yield
        return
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


def take(source, target, user, reader):
    """Copy a database with the journal beside it, bring both into one file, and read it through.

    By bytes: SQLite would write beside the source, which can lie where nobody writes.
    `reader` opens the source: the server's user, or None for whoever calls this.
    """
    pairs = [(source, DATABASE), (source.with_name(f"{source.name}-wal"), JOURNAL)]
    opened = []
    with as_server(reader) if reader else contextlib.nullcontext():
        for file, name in pairs:
            # Opened, not asked for first: `exists` says no of what the reader may not see.
            try:
                opened.append((name, file.open("rb")))
            except FileNotFoundError:
                if name == DATABASE:
                    raise
    with as_server(user):
        for name, old in opened:
            place = os.open(target / name, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
            with old, os.fdopen(place, "wb") as new:
                shutil.copyfileobj(old, new)
        with contextlib.closing(sqlite3.connect(target / DATABASE)) as new:
            said = new.execute("PRAGMA integrity_check").fetchone()[0]
            if said != "ok":
                raise sqlite3.DatabaseError(said)
            return new.execute("SELECT count(*) FROM events").fetchone()[0]


def as_user(user):
    """For a program that is started as the server's user."""
    return {"user": user.pw_uid, "group": user.pw_gid, "extra_groups": []} if os.geteuid() == 0 else {}


def take_tables(source, target, user, reader):
    """Read by `reader`, as in `take`, and written by the server's user."""
    with as_server(user):
        target.mkdir(mode=0o700)
    with subprocess.Popen(["tar", "-C", source, "-c", "."], stdout=subprocess.PIPE, **(as_user(reader) if reader else {})) as reading:
        subprocess.run(["tar", "-C", target, "-x"], stdin=reading.stdout, check=True, **as_user(user))
    if reading.returncode != 0:
        raise subprocess.CalledProcessError(reading.returncode, reading.args)


def end_sessions(instance, user):
    """The program's own command, as the server's user."""
    return subprocess.run(
        [instance["program"], "end-sessions"], env=instance["environment"], umask=0o077, **as_user(user)
    ).returncode


def restore(instance, file):
    source = pathlib.Path(file)
    if not source.is_file():
        sys.exit(f"{file} is not a file")
    unit = instance["unit"]
    user = pwd.getpwnam(unit)
    state = pathlib.Path(instance["stateDirectory"])
    database = state / DATABASE
    staged = state / "restoring"
    former = state / "before-restore"
    replaced = state / "replaced"
    if database.exists() and source.samefile(database):
        sys.exit(f"{file} is the database itself, which only the server may open.")
    if former.exists():
        sys.exit(f"{former} holds what was there before a restore that was cut off. Move it elsewhere first.")
    if (state / "versions" / WAITING).exists() and not starts_from(instance):
        sys.exit(f"{unit} waits until this release is accepted. Restore when it serves again, or after the release was taken back.")
    tables = source.parent / TABLES
    with_tables = (tables / LIST).is_dir()
    names = (DATABASE, JOURNAL, TABLES) if with_tables else (DATABASE, JOURNAL)
    # Root reads a copy that lies where only root may look. In the server's own
    # directory the server could have put a link to such a file in its place.
    own = any(place.is_relative_to(state) for place in (pathlib.Path(os.path.abspath(source)), source.resolve()))
    reader = user if own else None

    # The directories may be gone, and the server does not start without them.
    subprocess.run(["systemd-tmpfiles", "--create", f"--prefix={state}"], check=True)
    with as_server(user):
        remove(staged)
        staged.mkdir(mode=0o700)
    try:
        events = take(source, staged, user, reader)
        if with_tables:
            take_tables(tables, staged / TABLES, user, reader)
    except (OSError, sqlite3.Error, subprocess.CalledProcessError) as error:
        with as_server(user):
            remove(staged)
        sys.exit(f"{file} is no whole copy of ironstar's database and tables, and nothing was changed: {error}")

    subprocess.run(["systemctl", "stop", f"{unit}.service"], check=True)
    had = database.exists()
    with as_server(user):
        # The next start asks anew which build these data can have.
        (state / "versions" / "build").unlink(missing_ok=True)
        former.mkdir(mode=0o700)
        move(state, former, names)
        move(staged, state, names)
        remove(staged)
    # Whoever has signed out since the copy was made would be signed in again.
    # Beside a running server the program refuses to end the sessions.
    # The start returns once the server answers.
    if not (
        end_sessions(instance, user) == 0
        and subprocess.run(["systemctl", "start", f"{unit}.service"]).returncode == 0
    ):
        subprocess.run(["systemctl", "stop", f"{unit}.service"], check=True)
        with as_server(user):
            for name in names:
                remove(state / name)
            move(former, state, names)
            former.rmdir()
        failed = f"ironstar does not run with {file}; the lines above or `journalctl -u {unit}` say why."
        if not had:
            sys.exit(f"{failed} There was no database before, so there is none now, and the server is stopped.")
        subprocess.run(["systemctl", "start", f"{unit}.service"], check=True)
        sys.exit(f"{failed} It runs again on what it had before.")
    with as_server(user):
        kept = had or any((former / TABLES).glob("*"))
        if kept:
            remove(replaced)
            former.rename(replaced)
        else:
            remove(former)

    print(f"Restored {file}, with {events} events. Everything is as it was when the copy was made, but nobody is signed in.")
    print("What remains:")
    print("- Rights that were taken away since then are back: look through /people and take them away again.")
    if not with_tables:
        print(f"- No tables lay beside the copy, so those in {state / TABLES} are as they were.")
    if kept:
        print(f"- What was there before is in {replaced}. Restore {replaced / DATABASE} to go back, or delete the folder.")


COMMANDS = {"serve": serve, "started": started, "copy": copy, "restore": restore}

if __name__ == "__main__":
    command, description, *rest = sys.argv[1:]
    COMMANDS[command]({**json.loads(pathlib.Path(description).read_text()), "description": description}, *rest)
