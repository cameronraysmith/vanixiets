## ADDED Requirements

### Requirement: Instances are apart

`flake.modules.nixos.ironstar` SHALL define `vanixiets.ironstar.<name>`, and two instances on a host SHALL share no systemd unit, user, state directory, port, public name, client or command. The module SHALL refuse, by an assertion, two instances that share a port, a state directory, a public name or a client, and a name of more than 15 characters.

#### Scenario: two instances are evaluated

- **WHEN** `checks.x86_64-linux.ironstar-instances` evaluates two instances
- **THEN** what they occupy has nothing in common, and each planted overlap gives exactly one failed assertion

### Requirement: The description knows no host

`flake.modules.service.ironstar` SHALL define one ironstar without reference to a host, a unit, a user or nginx, and SHALL give its arguments, environment, health path, stop time, memory, secrets and client registration as values, given the address, port and directories it runs with. `flake.modules.nixos.ironstar` SHALL render these values.

#### Scenario: another rendering is written

- **WHEN** a file beside `nixos.nix` renders the service for another manager
- **THEN** it needs no change to `instance.nix`

### Requirement: Sign-in is absent or complete

`signIn` SHALL be null or hold the public name and the issuer. Evaluation SHALL fail for a sign-in without either, a public name with a scheme, an issuer without `https://`, an empty id of the first administrator, and a collector with `https://`. An assertion SHALL refuse an instance with neither or both of `package` and `followsLink`. `signIn.admin` SHALL be allowed to be null.

#### Scenario: each beside its legal twin

- **WHEN** `checks.x86_64-linux.ironstar-instances` evaluates each of these and a twin that differs in that one thing
- **THEN** the first fails and the twin does not

#### Scenario: no sign-in

- **WHEN** an instance has `signIn = null`
- **THEN** the host has no virtual host for it, and the program is started with `--local`

### Requirement: The client is declared once

`registration` SHALL hold, in the format of Rauthy's `clients.json`, the return address `https://<domain>/callback`, the back-channel logout address `https://<domain>/sign-out/server`, the scope `openid` and `force_mfa = true`. With `signIn.clientSecret` set, the module SHALL read that `vanixiets.secrets` entry and declare none; otherwise it SHALL declare `ironstar-<name>-client`, which a person enters. A change of the secret SHALL restart ironstar.

#### Scenario: ironstar and Rauthy on one host

- **WHEN** a host assigns `registration` to a client of `vanixiets.rauthy` and names that client's entry as `signIn.clientSecret`
- **THEN** no assertion fails, the secret is declared once, and its change restarts both servers

#### Scenario: an entry nobody declares

- **WHEN** `signIn.clientSecret` names an entry that nothing on the host declares
- **THEN** an assertion fails and names it

### Requirement: ironstar is reached through a proxy under its name only

`ironstar-<name>.service` SHALL listen on 127.0.0.1 at `port` and on nothing else. With `signIn.nginx`, the default, the virtual host SHALL answer 421 to a request under any other host name, SHALL answer 404 to `/health`, SHALL pass answers on without collecting them, and SHALL carry no rule about who may reach it. With `signIn.nginx = false` the module SHALL write nothing for nginx.

#### Scenario: another name

- **WHEN** ironstar's virtual host is nginx's first, and a request names `localhost` or a host that nginx does not know
- **THEN** it gets 421, and ironstar does not see it

#### Scenario: an open page

- **WHEN** somebody adds an entry while the same list is open on another page
- **THEN** that page shows it within 3 seconds, also when a proxy on another host ends TLS

### Requirement: People sign in, and rights need a fresh passkey

With `signIn` set, ironstar SHALL let people sign in at the issuer, SHALL change a right only after the giver used the passkey again, and SHALL end a session when the person signs out at Rauthy.

#### Scenario: a right is given

- **WHEN** the first administrator gives another the right to use ironstar
- **THEN** Rauthy asks for the passkey although its session is still valid, its token has `mfa` in `amr` and an `auth_time` not before the question, and the right does not exist before that

#### Scenario: somebody signs out at Rauthy

- **WHEN** a person signs out on Rauthy's page
- **THEN** the same browser's next request to ironstar is answered as one of somebody who has not signed in

### Requirement: The bundled datasets are there

With `bundledDatasets`, the default, the dashboards SHALL show the datasets that come with ironstar after the first start.

#### Scenario: a first start

- **WHEN** the first administrator opens the list of data on a new server
- **THEN** it names the datasets, and a dashboard draws them

### Requirement: A trial copy says that it is one

With `madeUpData = true`, and only then, the module SHALL give the program the notice that its pages show.

#### Scenario: a trial copy beside the real one

- **WHEN** `checks.x86_64-linux.ironstar-instances` evaluates one instance with `madeUpData` and one without
- **THEN** only the first gets `IRONSTAR_NOTICE`

### Requirement: A trial copy reaches nothing but its sign-in server

With `reachesOnly` the unit SHALL be able to open connections only to port 443 of the given address, to its own port and to the port of its `collector`, and SHALL see nothing in `/run` but its own. No instance SHALL see a process but its own, a device beyond the pseudo-devices, or the socket of the Nix daemon.

**Trust boundary**: whatever else answers at that address and port can be reached too.

#### Scenario: another server on the host

- **WHEN** the code of such an instance asks a server on the loopback interface, at another port of the sign-in server's address, or at port 443 of another address
- **THEN** the connection is refused, while the sign-in server answers it

### Requirement: A trial copy can follow a link to its build

An instance with `followsLink` SHALL need `madeUpData` and `reachesOnly`, and SHALL have neither the nightly copy nor the command. No switch of the system SHALL start it or wait for it.

#### Scenario: no build yet

- **WHEN** the link leads nowhere
- **THEN** the server does not start, and no unit fails

#### Scenario: a new build

- **WHEN** the link leads to another build of ironstar
- **THEN** the server starts again on it within about five minutes, with the data it had

### Requirement: Telemetry names app, environment and build

What an instance with `collector` sends SHALL reach the store with `service.name`, with the environment that its receiver on the host names, and with the hash of ironstar's store path as `service.version`. It SHALL reach no database but `app`.

#### Scenario: a trial copy goes to a new build

- **WHEN** a trial copy starts on another build and somebody asks it for a page
- **THEN** spans and measurements arrive in `app` with `staging` and the hash of that build

### Requirement: Starting and stopping are bounded

The unit's start SHALL succeed only once the program answers its health path. The unit SHALL allow the program 40 seconds to stop and 2 GiB of memory.

#### Scenario: a page is open while it stops

- **WHEN** the unit is stopped while a browser has a live page open
- **THEN** the program ends by itself within 5 seconds

### Requirement: Analysis programs are fixed by the configuration

`programs` SHALL name each analysis program that people can choose, and SHALL be optional: an instance without one SHALL start. A name SHALL consist of 1 to 64 lower-case letters, digits, `-` and `_`. The program SHALL find them in one folder of the Nix store, each under its name.

#### Scenario: a name that leads out of the folder

- **WHEN** a configuration names a program `../escape`
- **THEN** its evaluation fails

### Requirement: A run survives its server

A run that somebody asked for SHALL end once, also when the server was killed while it worked.

#### Scenario: the server is killed

- **WHEN** the server is killed while one run counts the rows of a table and an analysis program computes another
- **THEN** systemd starts it again, and each run ends with one result

### Requirement: A nightly copy lies in one directory

Each night at 02:00 UTC `ironstar-<name>-copy.service` SHALL have the program copy its database to `backupDirectory` as `ironstar_<unix time>.db`, SHALL put the tables beside it as the folder `tables`, and SHALL then delete copies older than three days and unfinished ones, and nothing else. The running server SHALL make the copy of the database; no unit and no command SHALL open the database while the server runs. Without a running server the unit SHALL fail.

#### Scenario: old copies

- **WHEN** the unit runs while the directory holds an old copy, an unfinished one and another file
- **THEN** a new copy, the tables and the other file remain

#### Scenario: the server is down

- **WHEN** the unit is started while the server is stopped
- **THEN** it fails, makes no file, and the server starts afterwards

### Requirement: The restore command changes nothing until the copy is judged

`ironstar-<name> restore <file>`, run as root, SHALL read the copy through before it stops the server, SHALL restore the folder `tables` beside the file with it, SHALL end every session in the copy before it starts the server, SHALL keep what was there before in the folder `replaced`, SHALL return after the server answers, also when the state directory was gone, and SHALL print what remains to be done.

#### Scenario: a file that is no copy

- **WHEN** the command is given another file, or the database itself
- **THEN** it fails, and the server and its database are as before

#### Scenario: the server refuses the copy

- **WHEN** the copy is whole, but a newer version made it
- **THEN** the command fails and says that the server runs on what it had before, and people find everything in it

#### Scenario: the state directory is lost

- **WHEN** the state directory is gone and a copy is restored from the host's backup
- **THEN** people have to sign in again, find what they had written before the copy and nothing of what came after, and each run shows its result and its table

#### Scenario: a restore is undone

- **WHEN** the database in `replaced` is restored after a restore
- **THEN** database and tables are as before the first one
