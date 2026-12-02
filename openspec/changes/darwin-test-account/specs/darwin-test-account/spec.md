## ADDED Requirements

### Requirement: The test account exists because stibnite's configuration declares it

stibnite SHALL have exactly the test accounts its configuration declares, each with the uid the repository records for it; a deploy SHALL create a declared test account that does not exist, and SHALL fail before it changes the host when a declared test account exists with another uid, naming the host, the account, its uid and the recorded one.
No other host SHALL gain a test account from this declaration.

#### Scenario: The account exists with its recorded uid

- **WHEN** the operator deploys stibnite and `runner` exists with uid 502
- **THEN** the deploy keeps the account, its private home and its uid, and the account's full name reads "Test account"

#### Scenario: The account exists with another uid

- **WHEN** the operator deploys stibnite while `runner` has a uid other than 502
- **THEN** the deploy fails before it changes the host, naming stibnite, `runner`, its uid and 502

#### Scenario: The account does not exist

- **WHEN** the operator deploys stibnite on which no `runner` account exists
- **THEN** the deploy creates it with uid 502, a private home and macOS's own login shell, visible at the login screen

#### Scenario: Another host

- **WHEN** argentum, rosegold or blackphos is deployed
- **THEN** it gains no test account and changes in nothing this requirement adds

### Requirement: The test account holds no administrative authority

The test account SHALL NOT be an administrator after any deploy of its host, SHALL NOT be able to run a program as another account, and SHALL NOT be trusted by the host's Nix to change how software is built or fetched for other accounts. This relies on A552 and A563.

#### Scenario: After a deploy

- **WHEN** stibnite has been deployed with the test account declared
- **THEN** `runner` is not an administrator, `sudo` refuses it, and the host's Nix treats it as an untrusted user

#### Scenario: Made an administrator by hand

- **WHEN** someone makes `runner` an administrator again and stibnite is deployed
- **THEN** the deploy removes that authority again and says so

### Requirement: The test account holds no unlock token

After the operator action that removes it, the test account SHALL hold no unlock token, while at least one other account on the host SHALL keep one; until that operator action is recorded, every deploy of the host SHALL warn that the test account holds an unlock token and name the action. This relies on A553 and A554.

#### Scenario: Before the operator action

- **WHEN** stibnite is deployed while `runner` holds an unlock token
- **THEN** the deploy completes and warns, naming `runner` and the action that removes the token

#### Scenario: After the operator action

- **WHEN** the operator has removed `runner`'s unlock token, having first confirmed that crs58 holds one and that the startup disk has a personal recovery key
- **THEN** `runner` holds no unlock token, crs58 holds one, and later deploys do not warn

### Requirement: Only the test account's own standalone activation writes its home configuration

The test account's home configuration SHALL be activated only by a standalone activation the test account itself runs; no deploy of any host SHALL activate a home configuration for it, deliver a secret to it or start anything as it.
The home configuration SHALL be one the repository declares for the test account, on the host's platform only.

#### Scenario: A deploy of stibnite

- **WHEN** stibnite is deployed
- **THEN** `runner`'s private home is unchanged by the deploy, apart from what macOS itself writes

#### Scenario: The test account activates its home configuration

- **WHEN** `runner`, from a copy of the repository it can read, runs the repository's home activation for itself in the test shell
- **THEN** its home configuration is activated as a person's would be on a borrowed host, without an administrator's help

#### Scenario: Someone attaches the test account

- **WHEN** a change would make `runner` an attached account on stibnite
- **THEN** the repository's checks fail before it lands

### Requirement: The test account reads secrets only with its own personal key

The test account SHALL read its secrets with a personal key of its own, kept in the key store and in its private home, and SHALL hold no copy of any person's personal key; every secret delivered to it SHALL be a canary secret.

#### Scenario: Its secrets are delivered

- **WHEN** `runner`'s home configuration is activated
- **THEN** its secrets are readable with `runner`'s own key and with the operator's identity, and with no person's personal key

#### Scenario: Its key is disclosed

- **WHEN** `runner`'s personal key is disclosed
- **THEN** the discloser can act as no one, because every secret readable with it is a canary secret

### Requirement: A test on the test account runs without the removable system contributions and records the rest

The repository SHALL keep an inventory of the system contributions stibnite gives every account, each marked as removed, absent, residual or macOS's own; the test account SHALL be able to run a command-line test in a shell from which every removed contribution is gone, with the upstream Nix installation's settings in their place, and SHALL be able to print every residual contribution with its current value. This relies on A555, A559, A561 and A564.

#### Scenario: A shell without stibnite's shell contributions

- **WHEN** `runner` starts the test shell
- **THEN** its search path holds macOS's own directories, Nix's default profile and its own home configuration's programs, and none of stibnite's system programs; nix-darwin's shell start-up settings have not run, and its own home configuration's have

#### Scenario: A desktop application under test

- **WHEN** an application is launched in `runner`'s desktop session for a first-launch test
- **THEN** the test shell has no effect on it, and its report states the residual contributions only

#### Scenario: The residual contributions are printed

- **WHEN** `runner` asks the test shell for its report
- **THEN** it prints every inventory row with its marking, and for each residual row what the host holds now, such as the Nix substituters and builders, the keyboard mapping and the name resolution for fleet names

#### Scenario: Another account starts the test shell

- **WHEN** an account other than a declared test account on its host starts the test shell
- **THEN** it refuses, naming the account, and starts nothing

### Requirement: One application's state can be reset on the test account

The test account SHALL be able to remove one application's state, leaving the application at a fresh start for the test account, only while the test account is not logged in and the application is not running for it; any other account, any other host, a logged-in test account, or state recorded in a location macOS guards with a privacy prompt or Full Disk Access SHALL be refused before anything is removed. This relies on A556, A558 and A567.

#### Scenario: Raycast is reset

- **WHEN** `runner`, not logged in, resets Raycast
- **THEN** Raycast's preferences, its seeded ones included, its files and keychain items in `runner`'s private home and Spotlight's shortcut setting are removed, and its privacy grants are left alone; after `runner`'s home is activated again, which writes the seeded preferences back, Raycast's next first launch in `runner` starts from its seeded settings and its factory settings only

#### Scenario: Privacy grants are left alone

- **WHEN** any reset of the test account runs
- **THEN** it changes no privacy grant of any account, since a `tccutil reset` run by any account reaches the system privacy database and every account's grants (A567)

#### Scenario: The test account is logged in

- **WHEN** a reset is asked for while `runner` is logged in, in front or switched away from
- **THEN** it is refused, naming the session, and nothing is removed

#### Scenario: Another account asks for a reset

- **WHEN** crs58, or any account but a declared test account on its host, asks for a reset
- **THEN** it is refused, naming the account, and nothing is removed

#### Scenario: An application without an entry

- **WHEN** a reset is asked for an application the repository records no state for
- **THEN** it is refused, listing the applications that can be reset

#### Scenario: An application's state lies in a protected location

- **WHEN** a reset is asked for an application whose recorded state is, lies in or holds a location macOS guards with a privacy prompt or opens only with Full Disk Access, such as `~/Library/Containers`, `~/Desktop` or `~/Library/Mail`, by its name or through a symlink
- **THEN** it is refused, naming the path and the protected location, before anything is read, created or removed in that location

### Requirement: The test account's whole home can be reset

The test account SHALL be able to remove everything in its private home except what macOS needs, its own key, the locations macOS guards with a privacy prompt or opens only with Full Disk Access, and the folders macOS will not list, under the same refusals as an application reset and without touching a protected location; each one left and every other entry macOS refuses to remove SHALL be named, and a refused entry SHALL make the reset fail. This relies on A557, A558 and A567.

#### Scenario: A whole-home reset

- **WHEN** `runner`, not logged in, resets its whole home
- **THEN** its private home holds only its own key, macOS's standard folders and the protected and unlistable locations the reset named; `Library` and `Public` hold nothing but macOS's stock folders, emptied in place, and the protected and unlistable locations left, each named; privacy grants are left alone; its next login starts as a fresh start apart from its key, its privacy grants and what the named locations hold; and no privacy prompt was raised

#### Scenario: The reset meets a protected location

- **WHEN** a whole-home reset finds a location macOS guards with a prompt, such as `~/Desktop` or `~/Library/Containers`, or one it opens only with Full Disk Access, such as `~/.Trash` or `~/Library/Application Support/com.apple.TCC`
- **THEN** it reads, creates and removes nothing there, names it, and does not fail for it, since a prompt needs a desktop session of the account, which the account lacks while it is reset, and every account that has logged in holds a Full Disk Access-only location

#### Scenario: The reset meets a stock or unlistable folder

- **WHEN** a whole-home reset finds a folder carrying macOS's stock `group:everyone deny delete` ACL, such as `~/Library/Caches` or `~/Public/Drop Box`, or a folder whose listing macOS refuses with `Operation not permitted`, even to its owner, such as `~/Library/Biome`
- **THEN** it empties the first in place and keeps it, and leaves the second and names it under its own heading; neither fails the reset, while a folder whose listing fails for another reason is refused

#### Scenario: macOS refuses an entry

- **WHEN** macOS refuses to remove an entry outside the protected locations during a whole-home reset
- **THEN** the reset names every refused entry and fails, so no residue goes unrecorded

### Requirement: Other accounts and hosts are unchanged

Adding the test account SHALL NOT change any person's home configuration, any attached account, or any host other than stibnite, except that every Mac's uid comparison names the accounts it compares as recorded accounts.

#### Scenario: The homes of people are compared

- **WHEN** every person's home configuration and every host's configuration are compared before and after the change
- **THEN** only stibnite's configuration, the test account's home configuration, the repository's checks and the uid comparison's wording on argentum, rosegold and blackphos differ
