## ADDED Requirements

### Requirement: Instances are apart

`flake.modules.nixos.rauthy` SHALL define `vanixiets.rauthy.<name>`, and two instances on a host SHALL share no systemd unit, user, state directory, runtime directory, port, domain, journal tag, command or `vanixiets.secrets` entry. The module SHALL refuse, by an assertion, two instances that share a port, a state directory or a domain, and a name of more than 15 characters.

#### Scenario: two instances are evaluated

- **WHEN** `checks.x86_64-linux.rauthy-instances` evaluates an instance `one` and an instance `other`
- **THEN** what they occupy has nothing in common, and each of four planted overlaps gives exactly one failed assertion

### Requirement: The description knows no host

`flake.modules.service.rauthy` SHALL define one server without reference to a host, a unit, a user or nginx, and SHALL give its configuration file, arguments, environment and secrets as values, given the address, ports and directories it runs with. `flake.modules.nixos.rauthy` SHALL render these values.

#### Scenario: the description is evaluated without a host

- **WHEN** the description is evaluated in a submodule with nothing but `pkgs`
- **THEN** every option and value of it evaluates

### Requirement: Illegal settings have no spelling

Evaluation SHALL fail for: open registration without mail, a mail server without a sender or an operator, no encryption key in use, a client without a return address, a client's secret in the configuration, a key in `settings` that the module or another option sets, and an API key or password in `settings.bootstrap`.

#### Scenario: each beside its legal twin

- **WHEN** `checks.x86_64-linux.rauthy-instances` evaluates each of these and a twin that differs in that one thing
- **THEN** the first fails and the twin does not

### Requirement: The server listens on the loopback interface only

`rauthy-<name>.service` SHALL listen on 127.0.0.1 only, at `port` and the next two ports, and the nginx virtual host `domain` SHALL proxy to `port`, setting `X-Real-IP` and `X-Forwarded-For` to the address of the connection and clearing `X-Forwarded-Host`, `X-Forwarded-Port` and `Forwarded`. The module SHALL refuse, by an assertion, a virtual host that answers without TLS. The module SHALL give the virtual host no rule about who may reach it.

#### Scenario: a client sends the headers itself

- **WHEN** a request to the virtual host carries `X-Real-IP: 192.0.2.9` and `X-Forwarded-For: 192.0.2.9`
- **THEN** `/auth/v1/whoami` answers with the address of the connection

### Requirement: No log of nginx holds a one-time link

The virtual host `domain` SHALL write no access log but the line for a deleted account, and SHALL log errors from `crit` only. Port 80 SHALL be answered by the virtual host `rauthy-<name>-http`, which SHALL write no access log, SHALL answer the ACME challenge, and SHALL redirect everything else to `https://<domain>/` without naming the path asked for.

#### Scenario: a link is opened

- **WHEN** somebody opens a one-time link, with `https://` or `http://`, while Rauthy runs or while it is down
- **THEN** neither the journal nor nginx's log directory holds the link

### Requirement: An instance with reach `mesh` answers the mesh only

When `domain` has the reach `mesh` in `flake.fleet.webServices`, every request with TLS from outside the mesh SHALL get the refusal of `flake.modules.nixos.base-web-reach`, whatever its path and headers and whether the path exists, and SHALL cause no connection to Rauthy. The ACME challenge on port 80 SHALL be answered to everybody. The machine check of the host SHALL fail when the virtual host lacks the refusal.

**Trust boundary**: it says which machine connects, not which person. Every process on a mesh member, and on the server itself, counts as inside.

#### Scenario: an outsider tries

- **WHEN** a machine outside the mesh asks for the sign-in page, a discovery document or an unused one-time link, also with a member's address in `X-Real-IP` or `X-Forwarded-For`
- **THEN** it gets 403 with the refusal, Rauthy receives nothing, and the link still works for a member

#### Scenario: a member signs in

- **WHEN** a member opens the link, registers a passkey and signs in with it
- **THEN** the administration page answers

### Requirement: A page of another name cannot use a person's session

A request that changes something and comes from a page of another origin, another name of the same domain included, SHALL be refused although the browser sends the person's session with it.

**Trust boundary**: Rauthy refuses it; the module sets `access.sec_header_block` and the runtime test `rauthy-mesh` shows it with one browser engine.

#### Scenario: a sibling's page sends a request

- **WHEN** a page of another name of the domain sends an administrator's browser to make new signing keys or to sign out, by form or by `fetch` with credentials
- **THEN** the server answers 400, the keys are the same, and the session goes on

### Requirement: The settings have safe defaults

The generated `config.toml` SHALL set `user_registration.enable` to `false` unless `mail.registration` is `open`, and SHALL switch off by name dynamic and ephemeral clients, `auth_headers`, LDAP, FedCM, ATProto, one-time codes, PAM keys, metrics, the API browser, user pictures and the version check.

#### Scenario: a host sets nothing

- **WHEN** an instance has only `domain` and `administrator`
- **THEN** `/auth/v1/users/register` answers 404

### Requirement: The first start is part of the server's start

On a start without a database, the unit's `ExecStartPost` SHALL set the password policy with `length_min` 1024 and `length_max` 8, create the administrator with the role `rauthy_admin`, delete the account Rauthy made, and last delete the API key it used, which SHALL also expire after an hour. When one of these calls is refused, the unit SHALL fail, and the next start SHALL fail before Rauthy runs, and SHALL not be repeated, until the state directory is emptied.

#### Scenario: the second step fails

- **WHEN** the runtime test makes the creation of the administrator fail
- **THEN** none of the instance's three ports is listened on during the next 12 seconds, and the journal names the call and the remedy

#### Scenario: the first start succeeds

- **WHEN** the unit has started for the first time
- **THEN** the only account is `administrator`, and Rauthy lists no API key

### Requirement: Every start refuses passwords

A start with a database SHALL end before Rauthy runs, with status 78 and without being repeated, when the stored password policy is not the one of the first start or an account has a password. `rauthy-<name> forbid-passwords`, run as root, SHALL set the policy, remove the passwords, print the accounts that had one, and start the server.

#### Scenario: an administrator allowed passwords

- **WHEN** an administrator changed the policy and set a password, and the unit is restarted
- **THEN** the unit fails and stays down, the journal names the command, and after the command a password is refused again

### Requirement: The host's administrator can print a one-time link

`rauthy-<name> link`, run as root, SHALL ask for an account's e-mail address, SHALL print the newest unused and unexpired link of that account, and SHALL fail when there is none. It SHALL accept no address as an argument, and SHALL refuse, with the reason and without a link, when its input or output is not a terminal. `deletions`, `restore` and `forbid-passwords` SHALL then name accounts by number only.

**Trust boundary**: it guards against accident, not against intent, since a pseudo-terminal gets past it.

#### Scenario: an agent runs the command

- **WHEN** `link` runs without a terminal
- **THEN** it fails, says that it works at a terminal only, and prints no link

#### Scenario: without a mail server

- **WHEN** an instance without `mail` has started for the first time
- **THEN** the printed link of `administrator` lets a browser register a passkey

### Requirement: Each use of the command leaves a line in the journal

Before `rauthy-<name> link` prints a link, and when `restore` or `forbid-passwords` ends, however it ends, the command SHALL write one line to the journal with the identifier `rauthy_used_<name>`. The line SHALL hold the command, the account's id for a link, who ran it, the outcome and what became of the mail, and neither an e-mail address nor the link.

**Trust boundary**: it shows the use of the command, not what root does past it, and root can change the journal.

#### Scenario: a link is made

- **WHEN** somebody runs `link` for a person's account
- **THEN** the journal has a line with the account's id and who ran it, and no address

### Requirement: Each use of the command is told by mail

For a link the command SHALL send a mail to the account's owner, and for `restore` and `forbid-passwords` to the administrators, those from before the command and those after it. When mail is not configured or fails, the command SHALL say so and go on, and the line in the journal SHALL say it too.

#### Scenario: the owner did not ask

- **WHEN** somebody runs `link` for a person's account
- **THEN** the person receives a mail that says so and what to do if they did not ask for it

#### Scenario: the mail server does not answer

- **WHEN** `link` runs while the mail server is down
- **THEN** the link is printed, and the line says `mail=failed`

#### Scenario: a restore

- **WHEN** a backup was restored
- **THEN** the administrators receive a mail that says so

### Requirement: Apps are declared in Rauthy's format

`clients.<id>` SHALL be written to Rauthy's `clients.json` with the module's defaults for the keys the host leaves unset, and a client with `confidential` true SHALL get the secret `rauthy-<name>-client-<id>`. A client with `enable = false` SHALL be deleted from the server at the next start. Evaluation SHALL fail for a client that does not say its `backchannel_logout_uri`, which is an address or `false`.

#### Scenario: an app is removed

- **WHEN** a registered client gets `enable = false` and the unit restarts
- **THEN** the server refuses its sign-in requests

### Requirement: An app can be restricted to a group of its own

A client with `restricted = true` SHALL admit only people in a group whose name begins with its id and a colon. The server SHALL have the group `<id>:member` after its start, and no start SHALL change who is in a group. The key `restrict_group_prefix` SHALL be refused in the configuration.

#### Scenario: a person is put into the group and taken out

- **WHEN** a person who is signed in opens a restricted app before, while and after an administrator has them in its group
- **THEN** the app gets a token only while they are in it, and with the scope `groups` the token names the group

### Requirement: Nothing of one app works for another

A code, a secret or an address of one client SHALL be refused for another, and a token SHALL name the client it was made for as its `aud`.

#### Scenario: an app uses what belongs to another

- **WHEN** an app redeems a code with the secret of another, or a code made for another
- **THEN** the server refuses it, and accepts the same request with the app's own code and secret

### Requirement: An encryption key is added and never regenerated

`encryptionKey` SHALL name the encryption key in use by number, and `olderEncryptionKeys` those that only decrypt. The generator of a committed key SHALL fail without output, its rotation entry SHALL have the procedure `event-only`, and the unit SHALL refuse to start when the key of a number differs from the one used before.

#### Scenario: a generator runs again

- **WHEN** the generator's script for a committed key runs
- **THEN** it exits non-zero and writes no file

#### Scenario: a key was replaced in place

- **WHEN** the unit starts with another key under the number 1
- **THEN** it fails, and the journal says that key 1 is not the one the database was written with

#### Scenario: an old copy after a second key

- **WHEN** a copy made under key 1 is restored while key 2 is active and key 1 is still listed
- **THEN** people sign in as before

### Requirement: Rotation entries match the secrets

`flake.lib.rauthy.secretRotation` SHALL return, for an instance, one entry per `vanixiets.secrets` entry the module declares for it, and no other.

#### Scenario: an instance with mail, an app and two encryption keys

- **WHEN** `checks.x86_64-linux.rauthy-instances` compares both
- **THEN** the names are equal

### Requirement: A nightly copy lies in one directory

Rauthy SHALL write a copy of its database to `backupDirectory` each night at 02:00 UTC, named `backup_node_1_<unix time>.sqlite` once it is complete, and keep copies for three days.

#### Scenario: a copy is asked for

- **WHEN** an administrator starts a backup while the server runs
- **THEN** a file of that name appears in `backupDirectory`, and the server can be restored from it

### Requirement: Deletions are recorded outside the database

For each request that deleted an account, by an administrator or by its owner, nginx SHALL write one line to the journal with the identifier `rauthy_deleted_<name>` and as its text the account's id and `owner` or `administrator`. A refused request SHALL leave no such line. The module's commands SHALL take only lines written by `nginx.service`, and SHALL skip and count those of another form. A request that does not pass nginx leaves no line.

#### Scenario: one deleted, one closed, one refused

- **WHEN** an administrator deletes an account, a person deletes their own, and another person's request to delete a third is refused
- **THEN** the command lists exactly the first two, with `administrator` and `owner`

#### Scenario: another account writes under the tag

- **WHEN** a process outside `nginx.service` writes a well-formed and a malformed line with the identifier
- **THEN** neither is listed or recorded

### Requirement: The list of deletions lies beside the copies

Each night at 02:15 UTC `rauthy-<name>-deletions.service` SHALL add these lines, with their times, to `deletions.txt` in `backupDirectory`, SHALL remove none, and SHALL write the time of writing into its first line, `# written <unix time>`. `rauthy-<name> deletions [<unix time>]` SHALL list them from that file and the journal and name each account that exists in the database now.

#### Scenario: the journal is gone

- **WHEN** the nightly unit ran, and the journal is emptied afterwards
- **THEN** `deletions.txt` still holds every earlier line

### Requirement: The restore command says what remains

`rauthy-<name> restore <file>`, run as root, SHALL replace the database by the copy, also when the state directory is gone, SHALL return after the server answers, SHALL take in the `deletions.txt` that lies beside the copy, and SHALL print the remaining steps: ending all sessions, and deleting again the accounts it lists as deleted since the copy was made. When the server does not start with the copy, the command SHALL put the former database back, start the server on it, say so, and fail.

#### Scenario: the copy is no database

- **WHEN** a file that is no database is restored
- **THEN** the command fails and says that the server runs on the database it had before, and people are still signed in

#### Scenario: the state directory is lost

- **WHEN** the state directory and the journal are gone, and a copy with its `deletions.txt` is restored
- **THEN** a person signs in with the passkey they had, a token signed before verifies against the server's keys, and the accounts deleted since are printed as back

### Requirement: A restore without a current list of deletions needs the person's word

`rauthy-<name> restore <file>` SHALL change nothing and fail, naming the list, when `deletions.txt` beside the copy is missing or its first line is missing or earlier than the time in the copy's name, unless `--without-deletions` is given.

#### Scenario: the list is from before the copy

- **WHEN** a copy is restored beside which lies a list that was written before the copy
- **THEN** the command fails, the server runs on as before, and the message names the list and the option

### Requirement: The runtime test signs people in

`vmTests.x86_64-linux.rauthy` SHALL run the module's instance, four apps, an OpenID provider, a mail server that requires TLS and a password, and a browser with virtual passkeys, and SHALL fail when any scenario of `product-account-sign-in` does not hold. It SHALL be run on a new version of the package before that version is deployed.

**Trust boundary**: it shows one browser engine and stand-ins for provider and mail server. It does not show a real passkey, provider, mail server or certificate.

#### Scenario: a release accepts a password

- **WHEN** a version of the package saves a password for an account
- **THEN** the test fails, naming the way by which it was accepted

#### Scenario: what an app learns

- **WHEN** an app signs a person in
- **THEN** the test records that `amr` is `["mfa"]` for an account with a passkey and `["pwd"]` for one without, that a session older than the account's first passkey also gives `["mfa"]`, and that `auth_time` follows a sign-in on another device

#### Scenario: an app demands a fresh passkey

- **WHEN** an app sends `prompt=login` for a person who is signed in
- **THEN** the server asks for the passkey, and the token's `auth_time` is not before the app's request
