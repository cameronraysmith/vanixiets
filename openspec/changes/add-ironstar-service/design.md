## Context

ironstar is one process whose settings are environment variables. It writes one database and one folder of tables, and calls no other server except the one where people sign in and the telemetry collector. ironstar's own page `docs/running-ironstar.md` describes its settings; what this design says beyond that page was read in its source.

What shapes the design:

1. **Without sign-in it serves its own machine only.** It starts so only with the argument `--local`, refuses to listen on an address that others reach, and treats whoever asks as one person.
2. **With sign-in it accepts two kinds of host name**, its public one and `localhost`, also when a proxy passes them on.
3. **Rights begin with one account**, named in the settings by its id at the sign-in server. That id exists only once the account does.
4. **It does not tell systemd when it is ready**, but answers `/health/ready`.
5. **An open page is one answer without an end**, in which ironstar sends something at least every 15 seconds.
6. **Only one program may open the database while it runs.** The file is kept by Turso, in SQLite's format, and `sqlite3` beside the server would write as if it were alone. The program's command `copy` asks the server over a socket beside the database, which only the server's user may use.
7. **The table `__manifest` in the folder of tables is the list of the tables** and says in which subfolder each lies. The database names tables by the names on that list, so the two belong together.

## Goals / Non-Goals

**Goals:**
- One module that any NixOS host can import, in which a server that others reach without signing in cannot be written.
- A description from which another rendering can be written without touching it.
- A restore of database and tables with one command.

**Non-Goals:**
- Deciding who may reach the address. `flake.fleet.webServices` says that for a name this host's nginx serves, and the proxy in front says it otherwise.
- A common base for services. This module repeats some lines of Rauthy's on purpose.

## Decisions

### D1: A typed description, and its rendering for NixOS

- **Choice**: two files in `modules/services/ironstar/`, cut as Rauthy's are.
  - `instance.nix` (`flake.modules.service.ironstar`): the options `package`, `programs`, `bundledDatasets`, `madeUpData`, `signIn`, `collector` and `logFilter`, and what follows from them as read-only values.
  - `nixos.nix` (`flake.modules.nixos.ironstar`): adds `port`, `stateDirectory`, the read-only `backupDirectory` and `backupPaths`, `signIn.clientSecret` and `signIn.nginx`, and renders unit, user, directories, secret, nginx, timer and command.

  | Value of the description | What it is |
  |---|---|
  | `render` | A function of the place (name, address, port, directories for state, tables and secrets) that gives the arguments, the environment and the database's path. |
  | `health` | The path that answers once the program serves. |
  | `stopSeconds`, `memoryMiB` | What a manager must allow it: 40 seconds, 2048 MiB. |
  | `secrets` | Each secret by file name, with its purpose. |
  | `registration` | What the sign-in server must know of the client (D5). |

- **For Kubernetes later**: a file beside these two can write a StatefulSet with one replica from the same values. There is no option for a number of copies, because two programs must not share the database.
- **`package` has no default** (D11).

### D2: The unit

- **Choice**: `ironstar-<name>.service` runs as the system user of the same name. Its state directory is the only writable path; the tables are the folder `tables` in it, so that one directory holds everything and one file system can link the nightly copy (D6). It has no capabilities and no devices, a system-call filter, and may bind only its own port. Without sign-in it may exchange packets with the loopback addresses only.
- The start counts as done when `/health/ready` answers, so a deploy or a restore that leaves no working server fails visibly.
- **Stopping**: the streams of open pages end at once, and the pages ask again until the server is back. Other open requests get 30 seconds and the last telemetry up to 6, so systemd waits 40 before it kills.
- **Memory**: `MemoryMax` is 2 GiB. Queries share 1 GiB, which a single call of a function on a large value can exceed; the rest is for that call, ironstar itself and its analysis programs. One heavy query can still end the server for everybody on it. `Restart = "always"` then brings it back, open pages connect again, and people stay signed in, because sessions are in the database.

### D3: What stands in front

- **Choice**: `signIn.nginx`, on by default, gives this host's nginx a virtual host with `enableACME`, `forceSSL` and one location. Answers are passed on as they come, and nothing is compressed on the way. `/health` gets 404 from outside, because ironstar answers it to everybody.
- **A request under another name gets 421.** nginx hands a name it does not know to its first host, which may be ironstar's, and ironstar itself would accept `localhost` (finding 2). So the refusal stands in the virtual host and does not depend on what else the host serves.
- **With `signIn.nginx = false`** the module writes nothing for nginx, and something else ends TLS for `domain`. It has to pass on the browser's `Host`, because ironstar otherwise refuses every form; to hold no answer back; to allow an answer at least 15 seconds between two parts; and to keep `/health` to itself.

### D4: Sign-in is absent or complete

- **Choice**: `signIn` is null or has `domain`, `issuer`, `client` and `admin`. The public name stands in it, because a public name without sign-in does not work (finding 1). `domain` and `issuer` have no default, so half a sign-in does not evaluate.
- **`admin` may be null.** ironstar then starts with a warning, people can sign in, and nobody can give a right. The order on a new host:
  1. deploy with `admin = null`;
  2. the person makes an account at the sign-in server;
  3. read the account's id: the person signs in to ironstar, whose page for somebody without a right shows it;
  4. set `admin` and deploy again.
- The types also refuse an address with a scheme or path, an issuer without `https://`, an empty `admin`, and a collector with `https://`, which ironstar cannot speak to. `checks.x86_64-linux.ironstar-instances` tries each beside a legal twin.

### D5: The client at Rauthy, declared once

- **Choice**: ironstar's description says what its client must be, as the value `registration` in the format of Rauthy's `clients.json`: return address, address for the back-channel logout, scope, and `force_mfa`. A host that runs both writes:

  ```nix
  { config, ... }:
  {
    vanixiets.rauthy.main.clients.ironstar = config.vanixiets.ironstar.main.registration;
    vanixiets.ironstar.main.signIn = {
      domain = "ironstar.example.org";
      issuer = "https://auth.example.org/auth/v1/";
      clientSecret = "rauthy-main-client-ironstar";
    };
  }
  ```

  Neither module names the other. Rauthy's module declares and generates the secret, ironstar's reads it, and both units restart when it changes, because the old secret ends at once.
- **The secret's entry in the rotation registry** comes from `flake.lib.rauthy.secretRotation` with `confidentialClients = [ "ironstar" ]`, which the host's Rauthy file states.
- **On different hosts** the first line stands on Rauthy's host, with the same values written out or read from the other configuration. `clientSecret` stays null: ironstar's module then declares `ironstar-<name>-client`, which a person enters. The host that does so also adds its entry to the rotation registry, as the obligation `secret-rotation-entries` demands.
- An assertion refuses a `clientSecret` that names an entry nobody declares, and two instances with one `client`: Rauthy knows one logout address for each client.
- **`force_mfa` is not a matter of taste**: ironstar takes the word `mfa` in a token, with an `auth_time` not before its own question, as proof of a passkey before it changes a right. At Rauthy that holds only for a client that admits no account without one.
- **Rauthy itself calls the logout address**, so it has to resolve `domain` and trust its certificate. For a name under a private authority the host sets Rauthy's `http_client.root_ca_bundle`; otherwise a sign-out at Rauthy leaves the session at ironstar open, up to 12 hours.
- **Alternatives considered**: an option of ironstar's module that names a Rauthy instance and writes into it, which would make one module depend on the other; the client written out by hand on the host, which nothing would keep equal to what ironstar expects.

### D6: Copy and restore

- **Choice**: each night at 02:00 UTC `ironstar-<name>-copy.service` fills `backupDirectory`, while the server runs:
  1. the program copies its database in one transaction, reads the copy through, and gives it its name, `ironstar_<unix time>.db`, only when it is whole;
  2. the unit links the files of the tables into the folder `tables` beside it;
  3. it deletes copies older than three days.

  The host's encrypted backup takes that directory; this module adds no such job.
- **The server makes the copy of the database**, and the unit's process only asks it (finding 6). So the unit has the server's user and settings and no address family but `AF_UNIX`, and it has `Requisite=` and `After=` on the server: with the server down it fails and makes nothing. The program could then copy the file itself, but it would hold the database, and a server that starts meanwhile would be refused.
- **Links instead of a stopped server.** Files of a table are written once and never changed, so a link is a copy that takes no space. The order makes the set whole although the server may be making a table: first the database, then the versions of the list, then its other files, then the tables. ironstar writes a table before it names it on the list, and names it on the list before it names it in the database, so nothing that is named is missing. One folder `tables` serves all three nights, because ironstar never removes a table.
- **Alternatives considered**: stopping the server for the copy, as ironstar's own page does it, which cuts everybody off each night; leaving the tables to the host's job, which could read the list while it is being written.
- **`ironstar-<name> restore <file>`**, run as root, in this order:
  1. copy the file, and the folder `tables` beside it, into the state directory and read the database there through, while the server runs; a bad file, or the database itself, ends it here, with nothing changed;
  2. stop the server;
  3. move the present database and tables aside;
  4. move the checked copy into their place;
  5. have the program end every session in the copy, because whoever signed out since it was made would be signed in again; this also brings an older copy up to date;
  6. start the server, and wait until it answers;
  7. keep what was there before as the folder `replaced`, and say what remains.

  While a new build waits for its release (D14) the command refuses, because step 5 would give the data the later form.

  Without a folder `tables` beside the file it restores the database alone and says so.
- **Database and tables go together**, because a server that starts without a table of a bundled dataset brings it in again as a new version, and the old name then belongs to nothing.
- **When the program does not take the copy**, for instance because a newer version made it, the command puts everything back, starts the server on it, says which of the two runs, and fails. Without a former database the server stays stopped.
- **What remains after a restore**: rights that were taken away since the copy are back and must be taken away again, on `/people`. Everybody has to sign in again.
- `replaced` is kept until the next restore that succeeds, so a wrong restore can be undone with the same command. The runbook is `packages/docs/src/content/docs/development/operations/ironstar.md`.
- Both steps are a program, `pkgs/by-name/ironstar-instance`.

### D7: Telemetry

- **Choice**: `collector` is the address of an OpenTelemetry collector, and nothing is sent while it is unset. `service.name` is `ironstar` for every instance, and `service.instance.id` is systemd's id of the start, `INVOCATION_ID`, because all totals begin at zero again with each start.
- **A receiver for each app** on the ingress collector, `vanixiets.otelCollector.apps`, on a loopback port. The other receivers demand a client certificate or drop every service that is no agent. It writes `deployment.environment.name` itself, so that a program cannot claim another environment.
- **A database of its own**, `app`, holds the measurements and the spans (table `span`), so that no alert rule and no budget of the fleet reads what an untried build sends. `otel-envelope` leaves out the receivers and exporters of apps, because a faulty app would otherwise call a person.
- **The build**: `service.version` is the hash of ironstar's store path. ironstar sets that attribute to its own version, `0.0.0` between releases, so the unit names the build in `vanixiets.build` and the collector writes it into `service.version`.
- **What it does not bound**: an app that sends without end fills the store up to its retention of 30 days, and shares the collector's memory limit with the fleet's metrics.
- ironstar sends spans and measurements, and no messages. They stay in the journal, because an error can repeat a part of a query.
- What ironstar sends holds no id of a person and nothing people wrote; its own test `telemetry` holds it to that.

### D8: The runtime test

- **Choice**: `vmTests.x86_64-linux.ironstar`, three systemd-nspawn containers. One runs a real Rauthy and two ironstars, one of them a trial copy; one runs caddy, which ends TLS for the trial copy as the proxy of another host does; one has Chromium with virtual passkeys. The certificates come from an authority made for the test.
- `modules/vm-tests/ironstar/cases.py` names the cases. Its one analysis program counts the rows it gets.

### D9: The address

- `ironstar.sciexp.internal` is the stage on magnetite, with made-up data. cinnabar's Caddy ends TLS with the fleet's own root. `flake.modules.nixos.ironstar-stage` is the instance; magnetite imports it together with its client at Rauthy.
- `ironstar.scientistexperience.net` is the real one, on magnetite with its own nginx and an ordinary certificate, for the mesh only. An old site at Cloudflare had that name, so the order is:
  1. the new documentation answers at its own address;
  2. the custom domain `ironstar.scientistexperience.net` is removed from the Worker `ironstar-docs` by hand at Cloudflare, and no A, AAAA or CNAME record of that name is left in the zone;
  3. the DNS record of `modules/terranix/cloudflare.nix` is applied, and seen at the zone's own name servers and at two public resolvers. A resolver asked between 2 and 3 can hold "no such name" for 30 minutes;
  4. the release that brings the entry in `flake.fleet.webServices` and the instance. Earlier, magnetite would ask for a certificate that nobody can confirm, and the failed order can send it back to its former system;
  5. the activation of each Mac whose people use it.
- **The two share nothing**: each has its own state directory, its own client at Rauthy with its own secret, and cookies that belong to its one name. People are known by their id at Rauthy, which is the same at both, and their rights are kept by each instance.

### D10: Bundled datasets and the analysis program

- **`bundledDatasets`**, on by default, sets `IRONSTAR_BUNDLED_DATASETS`: the start brings in the datasets that the dashboards show. The server answers before they are there, and its pages say so.
- **`madeUpData`**, off by default, marks a trial copy: it sets `IRONSTAR_NOTICE` to a sentence that stands on top of every page. A host can run such a copy beside the real one, under another name, port and client, and leave it out of its backup.
- **`programs` is optional.** Without one a run can only count rows. They lie in a folder of the Nix store, where nobody can add or change one on the server. ironstar starts a program as its own child with an empty environment, so the unit's user, memory and system calls hold for it too, and it can read what the server can read, the database included. It may compile code while it runs, so an instance with `programs` has no `MemoryDenyWriteExecute`.
- **A run goes on after the server was killed.** systemd ends the program with the server, and the next server makes the attempt again.

### D11: The package

- **Choice**: `package` has no default, and this repository has no flake input for ironstar. The stage follows a link (D13). An instance with `package` can later take `packages.<system>.ironstar-release` from ironstar's public flake, without `follows` on its nixpkgs, because ironstar's own checks ran with the nixpkgs in its lock.
- The runtime test takes the program from the directory of ironstar in the same repository, and does not exist where that is missing.
- **Alternative considered**: a package in `pkgs/by-name/` with a pin, as for Rauthy. It would repeat ironstar's build of its frontend and of each crate.

### D12: What the program can reach

- **`reachesOnly`** names the sign-in server's address, and the program can then open connections to nothing but port 443 there and the port of its `collector` on loopback. An nftables rule for the unit's user does this, loaded before each start; without it the server does not start. The stage sets it, because nobody has signed for its code and other services of the host answer everybody on loopback.
- **A rule for the user, not a network of its own**: the nginx in front of Rauthy judges by the address who may come in, and the stage keeps the host's address this way.
- **What stays open**: port 443 of that address is all that nginx serves there, not Rauthy alone. The program can also read `/etc` and the whole store.
- With it the program sees an empty `/run`, because the rule does not hold for sockets that are files. Every instance, with or without it, sees no processes but its own, no devices and no socket of the Nix daemon.

### D13: A trial copy that follows a link

- **Choice**: `followsLink` in place of `package` names a link, and the unit runs `bin/ironstar` behind it. So the stage is the newest merged version, without a deploy for each. The link is the one that nixbot keeps for the last good build of `stage-ironstar`.
- **Nobody has signed for that code**, so assertions demand `madeUpData` and `reachesOnly` (D12), and the instance has no nightly copy and no command, which would run its code outside of its unit.
- **What such code can still do**: read `/etc` and the whole store, in which a build server also keeps other builds and their sources, and ask every site at port 443 of the sign-in server's address.
- **One timer starts it and notices a new build**, three minutes after the timer starts and then every five minutes. A switch of the system does not start the server, because a unit that fails in a switch takes the whole system back. Without a build nothing starts and nothing fails. The journal of `ironstar-<name>-follow` has a line with the path for each start on a build.
- A version that cannot read an older one's data gets an empty state directory.

### D14: A new build comes to the data

- **Choice**: an instance with `package` starts through `ironstar-instance serve`. A build that has the data already starts at once. For another one, while no server runs:
  1. it copies database and tables into `versions/kept/<form>`, where the form is the number in the database that a build raises when an older one could not work with the data any more;
  2. it runs `ironstar try` on a copy of that copy; when that fails, the unit fails, and the data are untouched;
  3. when the trial raised the form, it waits until a restart of the host would bring this service;
  4. it writes down that this build has the data, and becomes the program.
- **Why it waits**: the host rejects a release when any unit of it fails, and returns to the former system. It does the same after a power cut, until the boot loader's file names the new one. The former ironstar refuses data of a later form, so without the wait ironstar would stay down. While it waits, the unit counts as started, because otherwise its own waiting would have the release rejected.
- **What a restart brings** is GRUB's first entry and not the system profile, which names a new system before that file does. Only root reads the file, so `modules/nixos/start-up-system.nix` writes the entry to `/run/start-up-system/path`. The step asks whether the system there has this very service, by the store path of its description.
- **Going back** to a build that had the data in an earlier form: the unit counts as started and serves nothing. The journal names the command that puts the kept copy back, which loses what was entered since. A unit that failed here would have the host reject the release that goes back, so nobody could.
- **Copies by bytes** and not links as in D6, because a build that nobody has tried may write into a file that is there. The two latest forms are kept.
- **Who hears of it**: with `announceTo`, the unit `ironstar-<name>-announce` begins when step 4 has written the build down, waits for the server's first answer and posts one quiet notice to that ntfy topic. Without an answer within five minutes the unit fails, and `observability-notify` reports that. The server's own unit does not fail for good then, because systemd starts it again and again.
- **What it costs**: ironstar is away until the release is accepted, and only for a build that gives the data a later form.
- **Alternatives considered**: opening the data once the trial went well, after which any other failing unit leaves ironstar down; putting the copy back by itself, which loses entries without a word; waiting for the host's verdict alone, which a power cut before the boot loader's file is written undoes.
- **Left out**: a build that passes the trial and fails on the data themselves, and a way back by more than one form at once, for which the unit fails and the release is rejected.
- **Shown by** `checks.x86_64-linux.ironstar-instance-serve`, which goes through the orders of events with a stand-in, and `vmTests.x86_64-linux.ironstar-new-build` on a machine.

## Risks / Trade-offs

- [Whoever is root on the host, or any program there, reaches ironstar on its loopback port past the proxy] → with sign-in it asks them who they are, like everybody.
- [The copies hold everything people wrote, unencrypted] → only root and the service's user read them, and the host's backup encrypts what it takes.
- [A copy made by a newer version may not start under an older one] → the restore command then goes back to what was there before.
- [Everybody who may use ironstar can make it use all its memory with one query] → `MemoryMax` bounds it to this service.

## Migration Plan

N/A: magnetite does not import the stage in this change. A host that does needs, in this order: the published package; the runtime test in the repository and passed; what stands in front, with name and certificate; the instance with `admin = null`, the client at Rauthy and its secret; the first account and its id as `admin`; an encrypted backup job for `backupDirectory`; and one restore tried on that host.

## Open Questions

None.
