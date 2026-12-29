## Context

Rauthy 0.38.5 is a single process with an embedded database, Hiqlite, which is SQLite behind a replicated log. It reads `config.toml`, an optional file of secrets, and JSON files that describe clients, groups, roles and scopes. Upstream providers, colours, the logo, the password policy and accounts exist only in its database and are changed over its API or its administration page.

What this design rests on was found in two ways, and each finding says which: **tried** means with nixpkgs' 0.38.3 as a local process, a headless Chromium and a virtual passkey; **read** means in the source of 0.38.5. The runtime test repeated what was tried on Linux with 0.38.5, the version the module ships, on 2026-12-24, with these exceptions, which were tried with 0.38.3 only: that Rauthy prints a made-up password when it is given no hash, that its database ports listen on every interface by default, that registration without a mail server ends in an account nobody can use, and the two faults of 0.38.3 named in D11.
Most of its cases have also passed in that local set-up; the three things 0.38.3 cannot do are in D11.

### Findings that shape the design

1. **No switch turns passwords off** (read). A policy with a minimum length of 1024 and a maximum of 8 is accepted, and then every attempt to save a password is refused: behind the e-mailed link, also when the page is bypassed, and by an administrator (tried). On the account page the form cannot be submitted (tried); the server applies the same policy to that request (read). The buttons and forms stay visible.
2. **An account made through an upstream provider can add a passkey** and then sign in with it alone, without typing anything (tried).
3. **An upstream provider is no way back** (tried, and read in the code that finishes an upstream sign-in). Once an account has a passkey, Rauthy asks for it after the provider's sign-in as well. Two ways back exist: a second passkey, or an administrator who deletes the lost one. After that deletion an account with a provider signs in through it again, and an account without one asks for a new link and registers a new passkey (tried).
4. **Rauthy starts and works without a mail server** (tried), but with one configured that it cannot reach, it stops after four attempts (read).
5. **Rauthy creates an administrator with a password** in an empty database and prints a made-up password to the log unless it is given a hash (tried).

## Goals / Non-Goals

**Goals:**
- One module any NixOS host can import, with few options and Rauthy's own format for the rest.
- Nobody ever types or stores a password, the administrator included.
- A restore that has been tried, and a test that fails when an update changes any finding above.

**Non-Goals:**
- Deciding who may reach the address (D12), and putting the service on a host.
- Setting upstream providers, colours and the logo from Nix (D1).
- Changing Rauthy's pages.

## Decisions

### D1: A typed description, and its rendering for NixOS

- **Choice**: two files in `modules/services/rauthy/`.
  - `instance.nix` (`flake.modules.service.rauthy`) is one server as typed options, with nothing of the place it runs in, and what follows from them as read-only values.
  - `nixos.nix` (`flake.modules.nixos.rauthy`) renders it for a NixOS host as `vanixiets.rauthy.<name>`: unit, user, directory, secrets, nginx, timer, command.

  | Option of the description | Default | Meaning |
  |---|---|---|
  | `domain` | none | The server's name, `auth.<organisation's domain>`. Choose the final one: passkeys are bound to it, and every app knows people by an issuer made from it (D7). |
  | `administrator` | none | E-mail address of the first administrator (D7). |
  | `mail` | null | The mail server: `server`, `username`, `from`, `operator`, and `registration`, `closed` or `open`. |
  | `encryptionKey`, `olderEncryptionKeys` | `"1"`, `[ ]` | The number of the key in use, and those that only decrypt (D9). |
  | `clients` | `{ }` | Apps, in the format of Rauthy's `clients.json` (D8). |
  | `settings` | see D5 | The rest of Rauthy's `config.toml`. |
  | `package` | `pkgs.rauthy` | D11. |

  | Value | What it is |
  |---|---|
  | `render` | A function of the place (name, address, port, trusted proxies, state and runtime directory) that gives `config.toml`, the program's arguments, and the description `rauthy-instance` reads. |
  | `environment` | The program's environment. |
  | `secrets` | Each secret by file name: its purpose, how a new value is made, and whether it is never regenerated, regenerated, or entered by a person. |

  | Option of the NixOS rendering | Default | Meaning |
  |---|---|---|
  | `port` | 8180 | Loopback port; the next two belong to the database. |
  | `stateDirectory` | `/var/lib/rauthy-<name>` | The one directory with the server's state. |
  | `backupDirectory` | read-only | Where the nightly copies are (D10). |

- **What cannot be written.** The types leave no spelling for: open registration without mail; a mail server without a sender or an operator; a server without a key in use; an app without a return address, or silent about signing out; a restriction to a group that another app's people may be in; an app's secret in the store. A confidential app's secret follows from its declaration. There is no option for a number of copies, because two servers must never write one database. A key in `settings` that the module or another option sets is refused with a message, since `settings` as a whole has no type. What Rauthy itself refuses at its start with a clear message is not typed again. `checks.x86_64-linux.rauthy-instances` tries each case beside a legal twin.
- **Consequence**: Upstream providers, colours and the logo are not set from Nix. They can only be sent over the API, which would take an API key that never expires and can change how people sign in (D7). An administrator sets them once on the administration page; they are in the database and so in the backup. A provider's client secret is then entered on that page and is not a `vanixiets.secrets` entry.
- **nixpkgs' modular services** have the same idea: a service as a module of its own, which systemd or another manager renders. They have no users, state directories or secrets yet, and those are most of what this service needs, so this change does not use them. It stays near them where that costs nothing: the module class is `service`, and the instance knows no host. Should they gain those parts, `nixos.nix` is the file that shrinks.
- **Alternatives considered**: one NixOS module, in which the rules for settings, clients and secrets would be tied to units and nginx; typed options for providers, colours and logo, which need a permanent API key.

### D2: One server per organisation, several on a host

- **Choice**: Rauthy keeps one list of accounts, one issuer and one passkey name, so an organisation is a server of its own: another `vanixiets.rauthy.<name>`, on the same or another host. Unit, user, state directory, secrets, journal tag and command carry the name; the ports are set per instance.
- The module refuses two instances that share a port, a state directory or a domain, and a name longer than 15 characters. `checks.x86_64-linux.rauthy-instances` evaluates two instances, compares everything they occupy, and shows each refusal.
- **What a second one costs**: its values, its secrets, a certificate, a backup of its own directory, a restore tried, and its own memory, which this change has not measured.
- **Limit**: the runtime test runs one instance.
- One instance is one copy of the server. For more, Rauthy would have to run as a cluster of its own, which this module does not offer.

### D3: The unit

- **Choice**: `rauthy-<name>.service` runs as the system user of the same name with the state directory as its only writable path, no capabilities, no devices, a system-call filter and a memory limit. It listens on 127.0.0.1 only; the two database ports are bound there explicitly, since their default is every interface (tried).
- The database log is written with `log_sync = "immediate"`: a single server has no second copy to repair a lost write from.
- The unit is started again without limit when it stops, because of finding 4.

### D4: nginx in front

- **Choice**: a virtual host with `enableACME`, `onlySSL` and one location that proxies to the port, as the other services have. It overwrites `X-Real-IP` with the address of the connection. Rauthy reads that header first, trusts it only from 127.0.0.1, and ties sessions, limits and blocks to it, so nothing a client sends may reach it.
- The host needs no nginx-wide proxy settings for this; the location sets its own headers.
- **No log of nginx holds an address asked for**, because an address can be a one-time link that is still unused, and the telemetry collects nginx's journal:
  - The access log has only the line for a deleted account (D10). A request that the refusal of D12 answers leaves none.
  - The error log takes only `crit` and worse for this virtual host. While Rauthy is down it would otherwise take the address of every request. nginx then no longer says that Rauthy does not answer; Rauthy's own unit does. What remains names an address too, but comes only when the host itself has run out of something, such as open files.
  - Port 80 is a virtual host of its own, `rauthy-<name>-http`, without an access log, that answers the ACME challenge and sends everything else to `https://<domain>/`, whatever path was asked for. nixpkgs' `forceSSL` would make that server too, but it takes no settings: it gives back the path, and the host's own access log would have every link opened with `http://`. The price is that a link typed with `http://` ends on the first page and has to be opened again with `https://`; the links that `link` prints have it.
  - Rauthy itself logs no address of a request that only reads (read).

### D5: What is on and what is off

- **Off**, each named in the module's settings even where that is Rauthy's default, so that a changed default changes nothing here: registration of clients by apps themselves, clients known only by an address, one-time codes by e-mail, sign-in headers for a proxy, LDAP, SSH keys on accounts, FedCM, sign-in through ATProto, the API browser, metrics, pictures of people, and the question to GitHub whether a newer version exists.
- **On**: closing one's own account; a passkey with verification of the person, and only of the kind that needs no name typed; a required passkey for the administration page.
- **On because no setting turns it off**: the device flow, token exchange, forward authentication and SCIM. The first two work only for a client that is allowed them. Rauthy's own client list allows none by default.
- **Closed by default**: registration. A host opens it with `mail.registration = "open"`; it is part of `mail` because a person registers through a mailed link.
- **Warnings to the operator** are raised for a changed e-mail address and a new administrator, see "Questions about sign-in".

### D6: No passwords

- **Choice**: the policy of finding 1, set at the first start. The leftover buttons stay.
- **Alternatives considered**:
  - A patch to Rauthy's pages that removes them: a few lines, to be carried through every release.
  - Blocking the request that saves a password in nginx: it covers the form behind the link, but not the account page, whose request also carries other changes.
- **Limits**:
  1. An administrator can change the policy back on the administration page.
  2. A later release may refuse a minimum above the maximum. The first start then fails, and no server runs (D7).
  3. A later release may correct such a policy silently, also in a database that has it, and passwords would work. Only the runtime test would show that, so **an update runs the runtime test before the deploy** (D11).
- **What people meet**: somebody whose passkey was deleted asks for a new link on the sign-in page, and the page offers one only after a wrong password (tried). They have to type anything there once.

### D7: First start and first administrator

- **Choice**: when the state directory holds no database, `rauthy-<name>.service` makes an API key of random letters and hands it to Rauthy through its bootstrap file. A command that belongs to the start of the unit (`ExecStartPost`) then:
  1. sets the password policy, and compares what Rauthy says it stored;
  2. creates the administrator;
  3. deletes the account Rauthy made for itself;
  4. deletes the API key it used, and the file that held it.
- **A first start that fails half-way leaves no server.** The command is part of the start, so systemd stops Rauthy when it fails. It also notes the failure in the state directory, and the next start refuses before Rauthy runs, with the reason and the remedy in the journal: empty the directory, which holds nothing yet, and start again. That refusal ends the unit; systemd does not repeat it. A step that got no answer leaves no note, because repeating is harmless: the next start uses the same key, finds what is already done and goes on, and once the key has expired its refusal leaves the note. A mail server that cannot be reached is not such a failure; Rauthy tries again. While the steps run, about a second, Rauthy answers.
- The key also expires after an hour. That is only for the case that step 4 never ran.
- **Why the unit's main process is our helper.** It writes the secrets file, checks, and then becomes Rauthy. systemd looks only at the main process when it decides whether to repeat a start (documented for `RestartPreventExitStatus`), so a check in `ExecStartPre` could not end the attempts. What only a person can put right ends with status 78, which `RestartPreventExitStatus` names.
- **Every start looks at the policy again**, in the database, before Rauthy runs. When an administrator has changed it, or an account has a password, the unit stays down and names the command that puts it right: `rauthy-<name> forbid-passwords` sets the policy, removes the passwords, prints whose they were and starts the server. A change therefore holds until the next start at the longest, not for ever; a check while the server runs would need a permanent key. One limit: the command writes to the database directly, so if Rauthy ever rebuilds the database from its log, what the command wrote is undone, and the next start refuses again.
- The built-in account gets a hash that belongs to no known password, so no password is made up or printed.
- The administrator is an account without a password. `rauthy-<name> link`, run as root on the host, asks for the account's address and prints the account's newest one-time link. With a mail server the same link is also mailed. This first link is valid for three days; the administrator opens it and registers a passkey.
- **Two consequences of `link`**:
  - It reads the link from Rauthy's database, whose layout Rauthy does not promise to keep. Only the runtime test guards it.
  - Whoever is root on the host can get a sign-in link for anybody's account: ask for a link on the sign-in page, or delete the passkey in the database, and read the link. Root can read the whole database in any case; the command makes it easy.
- **Another name.** Passkeys belong to `domain`. After a change none works, and Rauthy makes no link for an account that has one, so an only administrator is locked out. An administrator account made before the change and left without a passkey gets in: `link` prints its link under the new name, and it deletes the dead passkeys of the others, who then ask for a link. Accounts keep their ids; apps see a new issuer. That account is an open door for three days for whoever can run `link`, so it is deleted after the move. This was tried once with 0.38.5, and no test repeats it.
- **What an administrator meets on the page** (walked by hand once, with 0.38.5):
  - Adding a person works by clicking, for an ordinary account and for an administrator.
  - The first link of a new account is valid for three days. A link made after a lost passkey, with "Send Reset E-Mail" on the person's entry, is valid for 30 minutes; without a mail server the button only makes the link, and `link` prints it.
  - Deleting a passkey ends no session. For a stolen device the administrator also ends the person's sessions, on the tab Logout.
- **An account whose first link nobody used in time is deleted**, the first administrator's included (read, and tried with 0.38.5). At each start and every six hours Rauthy deletes every account that has no passkey, password or provider and an expired unused link. Asking for a new link on the sign-in page then says that a request has been sent, but there is no account and no link, and a restart does not bring the administrator back. As long as nobody has an account, the way out is a fresh start: stop the unit, empty the state directory, start it. The secrets stay, and the new link is again valid for three days. For anybody else an administrator adds the person again.
- **Nobody gets the role `rauthy_admin:<group>`.** Its holder can put any ordinary account into the group they administer, and then disable it, delete its passkeys and take it over; only accounts with an administrator role are safe from it (tried with 0.38.5, and documented by Rauthy). Rauthy has no switch for this, and the module cannot refuse it, because roles are in the database and set on the administration page.
- **Each use of the command is seen.** That root can take a link cannot be prevented, so `link`, `restore` and `forbid-passwords` each leave two traces, `link` before it prints the link:
  - a line in the host's journal under `rauthy_used_<name>`: the command, the account's number for a link, who ran it (the login that `sudo` does not change, otherwise `SUDO_USER`, otherwise `unknown`), how it ended, and what became of the mail. No address and no link.
  - a mail, in English or, for an account whose language is German, in German: for a link to the account's owner, with what to do if they did not ask for it; for the other two to the administrators, those from before the command and those after it, because a restore removes an administrator made since the backup. Without a mail server, or when it does not answer, the command goes on, says so, and the line says it too.
  - The helper speaks SMTP itself, with the server, account and password of `mail`. Rauthy sends mail for others only as a job over its API, which needs an administrator's session or a permanent key, and the server is down during two of the three commands.
  - `link` takes no address as an argument, because `sudo` writes those to the journal, and refuses when its input or output is no terminal. The collection of agent sessions sends commands and their output off the host, so an agent that ran `link` would put a person's address and a valid link into the telemetry. `deletions`, `restore` and `forbid-passwords` work without a terminal, and then name accounts by number only.
  - **Limits**: root can go past the command, read the database directly, and change the journal; anybody else on the host can add a line under the tag, but not remove one. `link` for an account without a valid link leaves no line. The mail is the half that nobody on the host can take back, but only once it is sent, and it goes to the address the database holds at that moment. The refusal without a terminal guards against accident, not against intent: a pseudo-terminal gets past it. The journal itself stays on the host; the collector reads only the units it names. Rauthy's own lines in it do contain e-mail addresses.
- **Alternatives considered**: a permanent API key among the secrets, with which each start could set the policy, providers and look again. It would correct drift, but whoever reads it can delete anybody's passkey.

### D8: Apps

- **Choice**: `clients.<id>` takes the keys of Rauthy's `clients.json` with defaults for all but the addresses, so an app is a few lines:

  ```nix
  vanixiets.rauthy.<name>.clients.app = {
    redirect_uris = [ "https://app.example.org/callback" ];
    backchannel_logout_uri = "https://app.example.org/backchannel-logout";
    client_uri = "https://app.example.org";
  };
  ```

  Defaults: authorization code with PKCE, refresh tokens, the scopes `openid profile email`, EdDSA signatures. An app is confidential by default: the module declares its secret, `rauthy-<name>-client-<id>`, whose file the app's module reads.
- Rauthy applies the file at every start (`bootstrap.reconcile`). A client removed from Nix stays registered. `clients.<id>.enable = false` deletes it from the server; the entry can be dropped afterwards.
- **What a further app supplies.** One server serves any number of apps, and one sign-in opens all of them:

  | What | Where | |
  |---|---|---|
  | Its id | `clients.<id>` | It stands in the app's tokens as `aud`, and the app must refuse a token with another. |
  | Return address | `redirect_uris` | Required. |
  | Logout address | `backchannel_logout_uri` | Required; `false` for an app that has none, such as one on a person's device. |
  | Address after signing out | `post_logout_redirect_uris` | If the app has a button to sign out. |
  | Its own address | `client_uri` | Shown on the sign-in page. |
  | Scopes | `scopes` | Only if `openid profile email` is not enough; `groups` tells the app all of the person's groups, also those of other apps. |
  | For some people only | `restricted = true` | Then the group is `<id>:member`; the id has no dot and at most 57 characters. |
  | In the app | | It reads its secret from `rauthy-<name>-client-<id>`, or sets `confidential = false`; it keeps the token's `sid` with its session and takes the logout message. |

  Nobody touches the other apps, the accounts, the passkeys, the server's name, DNS or certificate, or the administration page, except to put people into the group of a restricted app. The new secret is generated and gets its entry in the rotation registry; the deploy restarts the server, a few seconds in which nobody can sign in, and sessions outlast it.
- **Signing out** at the server or at any app ends the person's session at the server, and Rauthy sends each app they opened in it a signed message with the session's `sid`; the app has to end its own session. An app that does not answer gets the message again every 60 to 90 seconds, up to 100 times, and then the operator an event (read). Three things send no message (read): a session at the server that expires, a disabled account, and a person taken out of a group. After the last two an administrator ends the person's sessions on the administration page, which does.
- **Who may use which app.** `restricted` lets only people in a group `<id>:…` sign in. Rauthy itself compares the beginning of a group's name, so `app` would admit the group of `app2`; the module writes the colon and refuses the raw key and every id with a colon. The server makes the group at its start and never changes who is in it: people are not managed in Nix. An administrator puts them in by hand, and may make further groups such as `<id>:editor`, which admit too.
  - **When to use it**: for an app that is closed to most people who have an account, such as an internal one. A person without the group reads "Missing group assignment for this login" and has to ask an administrator.
  - **When not**: for what a person may do in an app, or has paid for. That belongs in the app's own database, by `sub`: the app can change it at once and by itself, while a group is changed by hand and reaches the app only with the next token.
  - **Every group that begins with `<id>:` admits.** Never make one for people to keep out, such as `app:blocked`.
  - **A group outlives its app.** Whoever gives a removed app's id to a new one starts with the old members; empty or delete the group first.
  - **Who is in a group** is written in Rauthy's database only. The administration page shows it under Groups, at the group, and at each person; the nightly copy holds it, Nix and Git do not.
  - **For the app's author**: taking somebody out stops new sign-ins and the next refresh of a token (the refresh is read, not tried), so an app that asks for new tokens notices within 30 minutes, the life of a token unless the app sets another. An app with a session of its own keeps the person until that session ends, and the server cannot say when: give it an end, or have an administrator end the person's sessions, which reaches the app at its logout address.
  - **No other key of a client gets round `restricted`** (read in 0.38.5): Rauthy looks at the group wherever it gives an app a person's tokens or lets them through, at sign-in, refresh, the device flow, token exchange and forward authentication. `scim` admits nobody, but sends the app the server's accounts, those kept out included; the module refuses it.

### D9: Secrets

- **Choice**: `vanixiets.secrets` entries in the shape of `modules/nixos/kanidm.nix`, handed to the unit as systemd credentials and joined into a file in its runtime directory at each start:

  | Entry | Origin | Replacing it |
  |---|---|---|
  | `rauthy-<name>-encryption-<n>` | generated | never; see below. Class `data-key`, procedure `event-only` |
  | `rauthy-<name>-cluster` | generated | regenerate and restart: the two halves of a single server authenticate each other with it |
  | `rauthy-<name>-client-<id>` | generated | regenerate; the app and Rauthy are to be restarted together, because the old one ends at once |
  | `rauthy-<name>-smtp` | hidden prompt | enter the new one; declared only when `mail` is set |

- **Registry**: the entries carry the instance's name, so they come with the host that declares it. `flake.lib.rauthy.secretRotation` makes them, and the check of D2 holds them equal to the secrets the module declares. A host that lacks them fails the fleet obligation `secret-rotation-entries`.
- **Replacing the encryption key** (read, and in Rauthy's documentation): Rauthy takes several keys and encrypts with the one marked active. So a replacement is a new number as `encryptionKey`, the former one in `olderEncryptionKeys`, a deploy, and an administrator who rewrites the stored values under Config, Encryption Keys.
- **Regenerating one is refused in three places**:
  1. The generator makes a key only while none is committed. After that its script prints why and fails.
  2. The rotation report prints commands per procedure, and for `event-only` it prints none that regenerates.
  3. The server keeps a digest of each key it has used in its state directory. When the key of a number is another one, the unit does not start and says so. The former value is in the repository's history. When a number it knows is no longer given at all, it starts with a warning in the journal, because after a finished replacement that is right.
- **When an old key may go**: after all values were rewritten **and** after the last copy made under it is gone, off the host too. The encrypted off-host backups of this repository keep monthly copies for half a year, so that is months. Until then the number stays in `olderEncryptionKeys`.
- Rauthy replaces the keys it signs tokens with by itself, monthly.

### D10: Backup and restore

- **Choice**: Rauthy writes a consistent copy of its database while it runs, each night at 02:00 UTC, into `backupDirectory`. A copy gets its final name, `backup_node_1_<unix time>.sqlite`, only when complete (read). An encrypted backup job of the host takes the newest one from there; Rauthy deletes copies older than three days. This module adds no job.
- **Off the host**: `modules/nixos/postgresql-backup.nix` uploads the newest copy and `deletions.txt` of every instance on a host that has it, encrypted for the root and recovery keys alone, after a check that they are there, fresh and whole. A bad copy is left out, a copy whose list is missing or old is uploaded all the same, and either ends the run as failed once everything else is uploaded (D18 of `back-up-postgresql-off-host`). A host without PostgreSQL has no such job, and its machine check refuses an instance there.
- A copy holds every e-mail address in the clear and passkeys' public halves; client secrets and signing keys in it are encrypted with the key of D9. **A restore needs that key**, which lies with the other secrets in the repository.
- **Deletions are recorded outside the database.** nginx writes one line to the host's journal for each account that was deleted, by an administrator or by its owner: tag `rauthy_deleted_<name>`, text the account's id and whether its owner or an administrator deleted it, no address and no name. It cannot say which administrator, since nginx does not know who is signed in. The command takes only lines that nginx's own unit wrote, since any account on the host can write under the tag, and skips and counts what is no such line. It writes only when the server answered that the deletion happened; Rauthy's own log has the same line for refused requests, so it cannot be used. The virtual host writes no other access log.
  - Each night at 02:15 UTC, after the copy, `rauthy-<name>-deletions.service` adds the journal's lines with their times to `deletions.txt` in `backupDirectory`. The first line says when the list was written, because copying or unpacking changes a file's time. It only adds, so neither a rotated journal nor a new host empties the list. The host's encrypted job takes the file along with the copy.
  - What this does not cover: when the host is lost, the deletions since the last encrypted run; and a request that some process on the host sends to the loopback port, past nginx, with an administrator's session.
  - `rauthy-<name> deletions [<unix time>]` lists them from that file and the journal, and says of each whether the account is back.
- `rauthy-<name> restore <file>` stops the server, hands Rauthy the file for one start, and waits until it answers. The former database is kept aside until then. When the server does not start with the copy, the command puts the former one back, starts the server on it, says so and fails. What the command does in the state directory it does as the server's user, so that a link planted there cannot lead root to other files. It also works with an empty state directory, and takes in the `deletions.txt` that lies beside the copy. When that list is missing, or by its first line older than the copy's name says the copy is, it changes nothing and says so, because deleted accounts could come back unnamed; `--without-deletions` is the person's word to go on. It ends by printing what remains to be done:
  1. As an administrator, press "Invalidate All Sessions": sessions ended since the copy was made are valid again.
  2. Delete the accounts again that were deleted since; it prints them, and the command that lists them.

### D11: The package

- **Choice**: nixpkgs' package with the version and hashes of `pkgs/by-name/rauthy/pin.json`, Linux only.
- **What 0.38.5 has that we need, against nixpkgs' 0.38.3**:
  - "Invalidate All Sessions" works. In 0.38.3 it answers with a database error and ends nothing but the browser sessions (tried), and D10's restore ends with it.
  - An app can be removed from Nix (D8). 0.38.3 does not know the list this uses (tried).
  - An abandoned attempt to link a provider no longer makes the next sign-in go wrong or create a second account.
  - Forged sign-out messages no longer fill the memory of a server that has an upstream provider.
- **One build step is added**: since 0.38.4 the translations are written by a program of their own before anything that uses them compiles, which nixpkgs' recipe for 0.38.3 does not do.
- **The compile takes long, so its last step is cheaper than upstream's.** Upstream links the whole program at once from one code-generation unit per crate, which uses one core for a long time. The package sets no link-time optimisation and 16 units. The modules that run in the browser are built as upstream builds them. The price is a larger and somewhat slower program than upstream's; the runtime test ran with exactly this one. What runs is therefore not built as upstream builds its releases, and a fault reported there should say so.
- **Nothing is compiled twice but Rauthy's own crates.** Two tools run during the build, and nixpkgs' recipe builds them unoptimised, so cargo compiles their dependencies once for them and once more for the program. Here all three have the release settings and are built from the whole workspace, which lets cargo use the same dependencies; Rauthy's own crates stay unoptimised in the tools.

  | Magnetite, one run each | before | now |
  |---|---|---|
  | the two tools | 9:53 | 6:06 |
  | the program | 13:42 | 4:50 |
  | the whole build phase | 24:51 | 12:04 |

  That is 49 % of the time. The two page modules, the same work in both, took the same time. The cap of 6 instead of 4 things compiled at a time is part of the gain and not separated.
- **What the tools write is unchanged**: the passkey models' list and all 29 translations, in both compressions, are byte for byte the same in the two programs.
- **Rationale beyond today**: upstream repairs only its newest release and publishes the faults about two weeks later. The version must be ours to move. When nixpkgs has 0.38.5 or later, the directory and its rule for Renovate go.
- **The build takes about 5 GB of memory** with up to 6 things compiled at a time (Pyrite, 2026-12-25: 6.6 GB available before, 1.6 GB at the lowest, with other work on the host). The lowest point is not the link, but crates that compile side by side, and that part grows with the count. So the package compiles at most 6 at a time, on any host. On Magnetite an evaluation of up to 18 GB may run beside it, of 30 GB.
- **Linux only**: no Mac builds it, and the Mac's checks do not contain it. To try something on a Mac, nixpkgs' 0.38.3 from its cache serves, without what only 0.38.5 can do.
- **Fewer updates**: a release is taken at once when it closes a security fault or repairs something we need, otherwise once a month. Renovate waits for a person's approval, and no update of it merges by itself.
- **An update takes**, in this order: the approval on Renovate's dashboard, which opens the pull request; reading the changelog; **the runtime test, before the deploy**, because no pull request runs it and it alone guards D6 and `link`; the deploy, a restart of a few seconds. When after an update every start is refused with "An administrator changed the password policy", the layout of the database has changed and nobody changed the policy: do not run `forbid-passwords`, which would write the old layout, but go back to the former version.

### D12: Who may reach the address

- **Choice**: not in this module. The virtual host answers everybody who reaches nginx. On a host of this fleet `flake.fleet.webServices` says it, with one value per name, `mesh` or `everyone`, and an instance without an entry fails its host's check.
- **What this module gives it**: one virtual host with a certificate, named by `domain`, and no access rule that could contradict it.
- **With `mesh`**, `modules/nixos/web-reach.nix` writes the refusal into that virtual host, ahead of every location, so nothing an outsider sends reaches Rauthy. Both set `enableACME`; the refusal takes `onlySSL` from this module. It judges the address of the connection and no header. The host's machine check fails when the refusal is missing from the virtual host. On port 80 everybody gets the ACME challenge, and for every other path the same redirect.

### D13: The runtime test

- **Choice**: `vmTests.x86_64-linux.rauthy`, three systemd-nspawn containers, which need far less memory than virtual machines: the server at `auth.example.org`; `world`, with four apps, each at its own address and with its own secret, an OpenID server standing in for Google and a mail server that asks for a password over TLS; and `people`, with Chromium and virtual passkeys. The certificates come from an authority made for the test.
- `vmTests.x86_64-linux.rauthy-mesh` runs an instance at a name with reach `mesh` in three containers. A member signs in with a passkey, and the browser holds no cookie that another name of the domain would receive. A page of another name of the domain, open in the same browser, sends requests that would make new signing keys and end the session, by form and by `fetch`: the browser sends the session along, and Rauthy refuses each; from Rauthy's own page the same request is refused without the page's token and done with it. An outsider gets the same refusal on every path tried, whether it exists or not, with forged addresses too, and Rauthy receives no connection from it; a member who comes by the public address gets it as well. Port 80 answers the ACME challenge, and otherwise one redirect that names no path. No log of the server holds a one-time link, whoever opened it, with or without TLS, and with Rauthy down.
- What the cases do to the server itself, such as restart, restore, link and backup, goes through named functions in `modules/vm-tests/rauthy.nix`; `rauthy/cases.py` holds the cases and knows no systemd. A test of another rendering supplies the same functions.
- **Cases**:
  0. A first start whose second step fails: nothing listens, also after the retries; with an empty directory it starts.
  1. Without mail: the administrator's link from the command, a passkey, the administration page; the built-in account and the API key are gone.
  2. Registration closed shows no page and refuses a new person of a provider that does not make accounts by itself; open, a person registers through the mailed link with a passkey, signs in to the app, signs out, and signs in again without typing a name.
  3. Every way to a password is refused by the server: behind the link, on the account page with a passkey's proof, by the administrator.
  4. The provider's account: signs in, adds a passkey, signs in with it alone; loses it and is locked out although the provider vouches for it; signs in after the administrator deleted it. The other account does the same and gets a new link. A second passkey works after the first is lost. The mail about the deletion arrives.
  5. What an app learns and what it cannot, and the fresh passkey, as described below.
  6. Somebody signed in at one app opens another without a press or a question for the passkey. Each refuses the other's token. A code for one app is refused to another, also with a borrowed secret, and an app with another's secret is refused; with its own it is accepted. An app's request with another app's address is refused.
     Then: signing out, at the server and at one app, ends the sessions in both and nobody else's. And a restricted app refuses a person until an administrator puts them into its group, tells it the group, and refuses them again afterwards, while the session it had goes on.
  7. Sessions outlast a restart.
  8. A forged `X-Real-IP` does not reach Rauthy.
  9. An administrator deletes one account and a person their own; both are listed, a refused deletion, a forged line and a broken line are not. A copy that is no database is refused, and the server goes on with its own. The state directory is deleted and an earlier copy restored: the person signs in with the old passkey, the app is still registered, tokens signed before still verify, and both deleted accounts are named as back.
  10. A second encryption key is made active, the cluster secret replaced and an app removed, and everything else still works. A copy made under the first key is then restored while the second is active.
  11. An encryption key that replaced another of its number is refused.
  12. An administrator allows passwords and sets one: the next start is refused, and `forbid-passwords` puts it right.
  13. A link, a restore and `forbid-passwords` each leave their line and their mail; with the mail server down the link is still printed, and the line says that no mail went out. An administrator made since the backup gets the mail about the restore that removed them. The line is written also when the mail library refuses an address. Without a terminal there is no link, and `deletions` names no address.
  14. `restore` is not led out of the state directory by a link the server's user planted there, and what runs as that user keeps none of root's groups.
  15. No secret is in the journal, a unit or the configuration, and a planted one is found.
- **What it does not show**: the two timers, at 02:00 and 02:15 UTC; that copies older than three days go; that the ports are closed to other machines, beyond the listening addresses; a first start that fails at another step than the second; an app that is down when somebody signs out; Rauthy's limits on repeated attempts; an upgrade from one release to the next with a filled database; and what the header of the test names.

## Questions about sign-in

**What does a person see when an administrator deletes their passkey?** A mail, always: "Passkey removed from your account", with the key's name and the advice to contact the administrator if it was not expected (read). There is no history on the account page and no event for the operator; the server's log has a line with the administrator's address. Two gaps remain. Without a mail server nobody is told. And an administrator who first changes the account's e-mail address receives that mail himself; for this the module raises the event "e-mail address changed" to a warning, which is mailed to the operator.

**Does an app learn how somebody signed in?** Only partly. The ID token has `amr`, which says `mfa` when the account *has* a passkey and `pwd` when it has none, also for somebody who came through a provider and never had a password. An account with a passkey is always asked for it, so `mfa` means that a passkey was used when the session began, with one exception: a session that is older than the account's first passkey also says `mfa` from then on (tried). With `force_mfa` every admitted account has a passkey, with the same exception. What an app cannot learn is **when**. `auth_time` is the account's last sign-in on any device, not that of this session (tried). There is no `acr`, and `acr_values` is ignored (read).

**Can an app demand a fresh passkey?** Yes, with `prompt=login`: Rauthy then asks again, and an account that has a passkey must use it (tried). `max_age` works too, counted from the start of the session. Before a serious step an app should:
1. have the client set `force_mfa = true`, or use a second client that does, so that accounts without a passkey are refused;
2. send `prompt=login` with a fresh `nonce`;
3. accept only a token with that `nonce`, `mfa` in `amr`, and an `auth_time` not before its own request.

One gap stays: whoever has a stolen browser session can remove `prompt=login` from the address, and succeeds if the real person signs in anywhere between the app's request and the token.

**Can a text stand on the page with the leftover password form, without a patch?** Not through Rauthy, whose only texts to set are those of its e-mails. nginx could insert one into the page; Rauthy's rules for its own pages allow it (read). That is about four lines in the virtual host and not part of this design, which keeps the virtual host plain. The e-mail that leads to the page can say "choose Passkey" through `settings.templates`, and the module sets that text.

## What works without mail

| | Without a mail server |
|---|---|
| The server, the administrator, sign-in, apps | work |
| Another person's account | an administrator creates it, and `rauthy-<name> link` on the host prints its link |
| Registration by people themselves | does not work: the form says it succeeded, an account is created that has no passkey, and no link arrives (tried). Keep registration closed. |
| A new link after a lost passkey | only through `rauthy-<name> link` |
| Accounts through an upstream provider | need no mail from us |
| Warnings to the operator, the mail about a deleted passkey | are not sent |

So the first day can do without a mailbox as long as registration is closed. Mail is switched on by setting `mail` and entering the password.

### D15: The first server, at its final name and open to the mesh only

- **Choice**: the instance `main` on magnetite, at `auth.scientistexperience.net`, with reach `mesh` (D12). nginx on magnetite ends TLS with a public certificate. No mail, no apps, registration closed.
- **Why the final name from the start**: passkeys and every app's trust hang on it (D7). Who may reach it is a separate value and can change later without a new passkey.
- **Nothing depends on the name being secret or only internal.** It is public from the first day: the DNS record and the public log of certificates show it.
- **The name leads every device that signs in to magnetite's mesh address**, never to the public one, which refuses it. Where that is set, all of it from the entry in `flake.fleet.webServices`:

  | Device | Where |
  |---|---|
  | Mac | `/etc/hosts` (`modules/system/mesh-hosts.nix`) has the mesh address, which is IPv6. macOS still asks DNS for an IPv4 address; a cloaking rule in the Mac's own resolver (`modules/system/dnscrypt-proxy.nix`) answers that with nothing. Both come with the activation. |
  | NixOS host | `/etc/hosts`, by the same module, from which systemd-resolved answers for the whole name. It comes with the deploy. |
  | Phone | The mesh's resolvers, cinnabar and magnetite (`modules/nixos/mesh-dns.nix`), while its private network is on. They answer AAAA with the mesh address, and A and every other type with nothing, without asking further. With the private network off the phone gets the public address and the refusal. |
  | A program on a host | The host's `/etc/hosts`, and the program has to come from a mesh address. A process on a member does. So does one on magnetite, whose own entry names its mesh address: the kernel then takes that address as the source too. A container or pod with a network of its own reads another hosts file and comes from its own range, which is outside: on magnetite it gets the refusal, and on another host it gets through only where that host replaces its address by its own mesh address. Such an app has to use the host's network and hosts file, or reach the name through a process on the host. |

  A browser that asks a DNS service of its own can still find the public address; it then meets the refusal.
- **The other names of the domain are the same site for a browser.** `matrix`, `git` and the others show what strangers wrote, and `SameSite` does not keep their pages from sending requests here with the session of a member who has them open. Rauthy refuses these itself (read in 0.38.5, and tried):
  - **Every request that a browser marks as coming from another origin**, a sibling name included, gets 400 by its `Sec-Fetch-Site` header (`csrf_protection.rs`); the module sets `access.sec_header_block` by name. Let through are links that a person follows, images, and a list of paths with checks of their own.
  - **Every request but a GET needs the page's token** in a header (`principal.rs`); without it the session counts as absent. This holds for that list too, so a sibling's page can neither sign somebody in to an app, nor confirm a device, nor sign them out. Registering a passkey checks the token itself.
  - **The token cannot be read from there.** The request for it is refused, and there is no header that lets another origin read the answer. No page of Rauthy's can be put into a frame.
  - **A link to `/oidc/logout`** shows a question and ends nothing, unless it carries an ID token of the person. FedCM is off, and its paths refuse (D5).
  - **What stays**: a browser too old for that header has only the token against it, and a fault in Rauthy's own pages would get past both.
- **What an outsider learns**: that the name exists, that magnetite serves it, and from the refusal page that it is for devices on a private network. Neither the page nor the certificate says that it is Rauthy or which version. The refusal carries nothing of Rauthy, and its one-time links, discovery documents and keys are refused too.
- **Before it opens to everyone**: the review that `flake.fleet.webServices` asks for, of sign-in, rate limits and backup. Rauthy's own limits on repeated attempts then matter for the first time, and D13 does not test them.
- **The first app** is ironstar's stage, `ironstar-stage` (`modules/machines/nixos/magnetite/ironstar-stage-address.nix`). Its address has a certificate of the fleet's own root, which Rauthy is given for the message that somebody signed out. Rauthy cannot limit that trust to one name; whoever sets up a provider reads the risk below first.
- **What it costs**: root on magnetite can take over any account (D7). Every process on a mesh member counts as inside, agents included; they get the sign-in page, not an account. Without mail nobody is told when a link is made. No app depends on this server before its first copy has left magnetite (task 4.1).
- **An app's server must be in the mesh too**, because it fetches the discovery document, the keys and the tokens from this name.
- **Accounts**: the server takes any number of them. It begins with the administrator's, and since registration is closed, an administrator adds each further person.
- **What a further person needs**:
  1. an account, which an administrator makes on the administration page;
  2. the link to register a passkey. There is no mail, so somebody who is root on magnetite runs `rauthy-main link` and hands it over in private; the first one is valid for three days;
  3. a device in the mesh, with the private network on. A Mac or NixOS host must also have been activated since the name was added; until then it resolves the public address and gets the refusal page, which says so. A phone asks the mesh's resolvers and needs no change. The certificate is public, so no device has to trust an authority of ours.
- **A second administrator** should follow soon after the first. An administrator who has lost every passkey gets a new link only after another administrator has deleted the lost ones.

## Risks / Trade-offs

- [One person leads Rauthy, it has no version 1.0, and only the newest release is repaired] → the pin is ours to move (D11), and apps speak only OpenID Connect, so another server can take its place; people would then have to link their accounts again.
- [Whoever persuades an administrator to delete a passkey gets the account] → the mail and the warning above; people are asked to register two passkeys, so that the case is rare. Not solved technically.
- [An administrator can allow passwords] → found at the next start, which is refused (D7). Until then passwords can be set and used.
- [**Closed registration does not close sign-up through a provider**] Rauthy asks only the provider's own switch "Auto-Onboarding", not the setting for registration (read). → It is off for a new provider. Whoever sets up a provider leaves it off as long as registration is closed; an administrator can then still link existing accounts.
- [**A provider would be checked against the fleet's own root too**] Since D15 the server trusts that root beside the public ones, for every address it calls. Whoever holds the root's key, as cinnabar does, could then pose as the provider, whose word opens accounts. → Before a provider is set up, take the root out of `settings.http_client.root_ca_bundle`, which ends the message of a sign-out to apps in the private zone, or accept the risk knowingly.
- [Given a certificate authority of its own for mail, Rauthy speaks only STARTTLS, whatever `smtp_tls_mode` says, and hangs at a port that expects TLS from the first byte (read, and tried)] → a mail server with a public certificate is not affected. The runtime test has its own authority and so uses STARTTLS. The default way, port 465 with TLS from the first byte, cannot be tested without a certificate from a public authority: the authorities Rauthy trusts for mail are compiled into it. So the first host with `mail` is the check: with registration still closed, a mail is sent to an administrator there, and registration opens after it arrived.
- [A mail server that is down when Rauthy starts keeps sign-in down] → the unit tries again without limit; a running Rauthy is not affected.
- [Whoever is root on the host can take over any account (D7)] → true of every service whose database root can read; the runtime test guards the command, nothing guards against root.
- [Providers, colours and logo are set by hand] → they are in the backup; a new server without a restore needs them again (D1).
- [The encryption key is lost] → no backup can be used. It is in the repository, encrypted to the fleet's readers, as other data keys are.

## Migration Plan

magnetite's server (D15) needs, in this order:

1. its two generated secrets, which are in the repository;
2. the public DNS record, applied, and seen at the zone's own name servers and at two public resolvers **before a release with this server reaches magnetite**. The certificate is issued over it. Without it nginx starts all the same, with a certificate of the host's own, and the other sites go on, but `acme-order-renew-auth.scientistexperience.net.service` fails. When it fails before the switch ends, the switch reports it, the unit's next try is 15 minutes away, and the health check, which waits less, sends magnetite back to its former system and refuses that commit from then on. A resolver that was asked too early can hold "no such name" for the 30 minutes the zone gives such answers. Until magnetite is deployed the name shows an outsider whatever nginx there answers for an unknown name;
3. the release. cinnabar takes it before magnetite: it asks every minute from outside whether the name is refused, and answers phones. The two alert rules about its answers come with magnetite's own deploy, in which magnetite also starts the server and gets the certificate;
4. the activation of each Mac and each other NixOS host whose people sign in;
5. the administrator's link, opened on such a device within three days of the first start. After that the account is gone, and the server needs a fresh start (D7).

**From the first night after the release its accounts are copied off the host, and an account deleted later stays in the weekly and monthly copies for up to about six months.**

To take it back before anybody has a passkey, remove the import, the entry and the record. The state directory stays on the host until somebody deletes it.

Any other host needs, in this order: the value of D12; the DNS name; the import with the instance's values and its entries in the rotation registry; the generated secrets; the administrator's link; for each upstream provider the switch "Auto-Onboarding", off while registration is closed; an encrypted backup job for `backupDirectory` with the check of D10; and one restore tried on that host.

## Open Questions

None.
