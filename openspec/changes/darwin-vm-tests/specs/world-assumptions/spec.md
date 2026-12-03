## ADDED Requirements

### Requirement: A568 — A Tart clone is copy-on-write and carries a suspended source's saved state and MAC address

It is true of Tart on stibnite, independent of what this fleet builds, that `tart clone` copies a local VM's configuration, NVRAM and disk with copy-on-write on APFS, copies the saved state of a suspended source, and keeps the source's MAC address when the source is suspended, so every clone of one suspended VM has the same MAC address.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: The source read

- **WHEN** Tart's source at `2c9bfc44`, at the 2.37.0 tag (`9bb2af24`) the nixpkgs pin packages and at the 2.42.0 tag (`6430e84a`) the app runs is read
- **THEN** at the 2.42.0 tag `VMDirectory.swift:207-217` copies `config.json`, `nvram.bin`, `disk.img` and `state.vzvmsave`, `Commands/Clone.swift:118-119` regenerates the MAC address only when another local VM holds it and the source is not suspended, `Commands/Clone.swift:139` makes the copy, and `Commands/Clone.swift:8-16` describes the clone as copy-on-write

#### Scenario: A clone loses the state or the address

- **WHEN** a clone of a suspended base starts with a cold boot, or two clones of one suspended base report different MAC addresses, or a clone claims the source's full disk size at once
- **THEN** this assumption is void; the `darwin-clone-tests` requirements on first activation and on the test account's reset lose the boot avoidance their time rests on, and the one-clone-at-a-time rule is re-examined

### Requirement: A569 — Running a suspended Tart VM restores its saved state

It is true of Tart and Virtualization.framework on macOS 14 or later, independent of what this fleet builds, that `tart run` on a VM with saved state restores and resumes it instead of booting, and believed that the restore succeeds only for a configuration equivalent to the one saved.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: The source read

- **WHEN** Tart's source at the 2.42.0 tag is read
- **THEN** `Commands/Run.swift:372-374` forces suspendable mode for a suspended VM and `Commands/Run.swift:561-569` restores from `state.vzvmsave`, deletes it and resumes, behind `#available(macOS 14, *)`; the equivalence condition is not recorded in Tart's source and is believed from Virtualization.framework's save and restore contract

#### Scenario: A resume boots or fails

- **WHEN** a clone of the base boots from firmware, or its restore fails, with the base's own devices and shares
- **THEN** this assumption is void; every `darwin-clone-tests` requirement loses the run time its class was measured with, and the classes are measured again

### Requirement: A570 — `tart exec` returns the guest command's exit status and output over the guest agent's socket

It is true of Tart on stibnite, independent of what this fleet builds, that `tart exec <vm> <cmd>` runs the command through the Tart guest agent over the VM's virtio socket, with no network, returning its standard output and standard error separately and exiting with its exit status.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: The source read

- **WHEN** Tart's source at the 2.42.0 tag is read
- **THEN** `Commands/Exec.swift:10-27`, :99-161 and :188-202, `ControlSocket.swift:20` (port 8080) and :61-171, `GuestAgentChannel.swift:10-31` and `Root.swift:163-185` show this. `GuestAgentChannel.swift:19-20` holds the agent channel's HTTP/2 window at 64 KiB to work around data loss in the virtio socket device, and `ControlSocket.swift:117-171` passes each side's EOF on to the other, so a `tart exec` no longer leaks a descriptor; the 2.37.0 tag had neither. `tart exec` takes the guest's status only from the agent's exit event (`Exec.swift:195-196`, `Root.swift:164-169`): a stream that ends without one leaves it exiting 0, and Tart's own errors exit with Tart's codes (:171-185), so its status alone does not tell a lost stream from the guest's result, and `TartMachine` reads the guest's status from its command's `EXIT` trap

#### Scenario: A status or output is lost

- **WHEN** a command known to exit with status N makes `tart exec` exit with another status, or its output arrives truncated or interleaved with standard error
- **THEN** this assumption is void; every `darwin-clone-tests` requirement loses its discharge until the transport is replaced

### Requirement: A571 — Apple's licence allows at most two macOS guests on one Mac

It is true of the macOS 26 software licence agreement, independent of what this fleet builds, that a licensee may run up to two additional virtual copies of macOS on each Apple-branded computer it runs on, for purposes including software development and testing, and of Virtualization.framework that it refuses a VM beyond its limit.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: The sources read

- **WHEN** the sources are read
- **THEN** Tart's `docs/orchard/using-orchard-cli.md:75` names the "internal Apple EULA limit"; Tart's `Commands/Run.swift:578-600` at the 2.42.0 tag reports `virtualMachineLimitExceeded` with the running VMs; the prior art `nazarewk-iac/nix-configs` `docs/tasks/2026-09/darwin-vm-testing/tart.research.md` verdict 2 quotes the SLA's "two (2)" copies

#### Scenario: The licence changes

- **WHEN** a macOS release's licence allows fewer copies or excludes testing, or Virtualization.framework refuses a second guest on stibnite
- **THEN** this assumption is void; the one-clone-at-a-time rule stands but the room left for the operator is re-examined

### Requirement: A572 — Tart's licence permits the fleet's internal use, and the app runs a signed upstream release

It is true, independent of what this fleet builds, that Tart from 2.33.0 is licensed FSL-1.1-ALv2, whose permitted purposes include internal use, and that the fleet's nixpkgs pin packages Tart 2.37.0 from the upstream release archive under `licenses.fsl11Asl20`, which `pkgs/by-name/darwin-vm-test` overrides to the 2.42.0 release archive.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: The sources read

- **WHEN** the sources are read
- **THEN** nixpkgs `bd5b7d01` `pkgs/by-name/ta/tart/package.nix` holds `version = "2.37.0"` (:17), fetches `https://github.com/openai/tart/releases/download/${version}/tart.tar.gz` (:20) and sets `license = lib.licenses.fsl11Asl20` (:51); `lib/licenses/licenses.nix:666-671` marks that licence `free = false`, which the fleet's `allowUnfree` admits; the licence text at Tart's `LICENSE:45`, unchanged at the 2.37.0 and 2.42.0 tags, names "your internal use and access" a permitted purpose

#### Scenario: The licence or package changes

- **WHEN** a Tart release under a licence without an internal-use permission is packaged by the pin, or the package stops shipping a binary Virtualization.framework accepts
- **THEN** this assumption is void; no `darwin-clone-tests` run is made until the licence is reviewed or the package replaced

### Requirement: A573 — Cirrus's vanilla Tahoe image is stock macOS past setup, with an administrator, and with System Integrity Protection on

It is true of the image Cirrus publishes as `macos-tahoe-vanilla` at the digest the base pins, independent of what this fleet builds, that it is macOS 26.6.2 past setup with System Integrity Protection on, and changed from stock only as its template, read below, says.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: What the template adds

- **WHEN** the image's contents beyond stock macOS are listed
- **THEN** they are:
  - an account `admin` with password `admin` that logs in automatically and may run `sudo` without a password;
  - FileVault, Apple ID, Location Services, Siri and analytics skipped;
  - Screen Sharing and Remote Login on, and Gatekeeper off;
  - no Homebrew and no Tart guest agent.
  The digest is `sha256:eeec54bfe1f076e27786c5d92b89187a05b1d109b5071eb2dcdf02d596e34640`.

#### Scenario: The template and registry read

- **WHEN** `cirruslabs/macos-image-templates` at `d6a3774b` and the registry are read
- **THEN** the following hold, and the digest was uploaded 2026-08-18 with 23,990,480,836 compressed bytes and a 50 GB disk:
  - `templates/vanilla-tahoe.pkr.hcl:15` names `UniversalMac_26.6.2_25G83_Restore.ipsw`;
  - :23-113 answer Setup Assistant (the account at :45), enable Screen Sharing and Remote Login (:90-99) and disable Gatekeeper (:100-112);
  - :128-153 set the sudoers rule, `/etc/kcpassword`, `autoLoginUser admin`, Safari's remote automation, and sleep and screen lock off;
  - nothing in the template changes System Integrity Protection or installs Homebrew or the agent.

#### Scenario: A clone of the digest read

- **WHEN** a clone of the pinned digest is booted under Tart 2.42.0 on stibnite and read through Apple's `/usr/bin/ssh` as `admin`
- **THEN** it reports macOS 26.6.2 (25G83), `csrutil status` enabled, `spctl --status` assessments disabled and FileVault off; `/opt/homebrew` is absent; `sudo -n true` succeeds; `admin` is logged in at the console with no setup screen; `/etc/kcpassword` and `autoLoginUser admin` are present; `/Library/LaunchAgents` is empty and `/Library/LaunchDaemons` holds no agent

#### Scenario: The image differs

- **WHEN** a clone of the pinned digest reports `csrutil status` disabled, holds `/opt/homebrew`, needs a password for `sudo`, or stops at a setup screen
- **THEN** this assumption is void; the `darwin-clone-tests` requirements lose their discharge until the bake supplies or removes what the image differs by

### Requirement: A574 — A guest on Tart's default network reaches a host service at its default gateway

It is true of Tart's default shared network on stibnite, independent of what this fleet builds, that a guest gets a vmnet address by DHCP and reaches a service the host binds on the vmnet bridge, or on all addresses, at the guest's default gateway, and that Softnet networking removes that reach.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: The sources read

- **WHEN** Tart's source and documentation at `2c9bfc44`, at the 2.37.0 tag and at the 2.42.0 tag are read
- **THEN** `Network/NetworkShared.swift:7` attaches `VZNATNetworkDeviceAttachment`, and `docs/faq.md:66-78` documents host access at the router's address on the default network only

#### Scenario: A guest fetched from its gateway

- **WHEN** measurement M3 is read
- **THEN** a clone on the default network got `192.168.64.2` by DHCP, its default route is `192.168.64.1`, the address of stibnite's `bridge100`, and it fetched `nix-cache-info` and a closure from a harmonia listener bound there

#### Scenario: The guest cannot reach the host

- **WHEN** a guest on the default network cannot fetch from a host listener bound to its gateway address
- **THEN** this assumption is void; the cache path of the closure transfer loses its discharge and every run takes the fallback

### Requirement: A575 — macOS Local Network privacy may stop a Nix-built client on the host from reaching a guest

It is believed of macOS 15 and later on stibnite, independent of what this fleet builds, that a host process connecting to a guest's private address may be refused for want of the Local Network permission, and that a guest's connection to a listener on the host is not.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Evidence recorded so far

- **WHEN** the evidence is read
- **THEN** it is Tart's `docs/faq.md:80-89` and the prior art `nazarewk-iac/nix-configs` `docs/tasks/2026-09/darwin-vm-testing/definition.md`, row "A Nix-built `ssh` reaches the guest" (disproved for a lume guest on macOS 26.6.2, 2026-09-10); for the host-listener half, measurement M3 on stibnite: the pin's harmonia, started from an ssh session and bound to the vmnet gateway, served a guest's `curl` and `nix copy`, and no Local Network prompt, refusal or tccd entry for it was logged

#### Scenario: The host listener is held

- **WHEN** the guest's fetch from the host cache fails while a Local Network prompt or refusal for the cache process is logged on stibnite
- **THEN** this assumption is void in its second half; the cache path loses its discharge and the fallback carries every run until the operator decides the exemption

### Requirement: A576 — Nix's darwin build sandbox cannot host a Virtualization.framework guest

It is believed of Nix on macOS, independent of what this fleet builds, that its sandbox profile admits no Mach service lookup but Open Directory's, so a build cannot start a Virtualization.framework guest, whose machine runs in an XPC service.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: The source read

- **WHEN** Nix's source at `a842a882` is read
- **THEN** `src/libstore/darwin/build/sandbox-defaults.sb:30` allows `mach-lookup` of `com.apple.system.opendirectoryd.libinfo` alone, and `apple-virt` is detected as a system feature (`src/libstore/globals.cc:235-238`) for Hypervisor.framework guests such as QEMU's

#### Scenario: A sandboxed build starts a guest

- **WHEN** a sandboxed derivation on stibnite starts a Virtualization.framework guest
- **THEN** this assumption is void; the decision that clone tests are not derivations is re-examined, and the requirement that a clone test leaves stibnite as it found it is restated for a sandboxed form

### Requirement: A577 — A macOS guest cannot run a virtual machine of its own

It is true of Virtualization.framework on Apple silicon, independent of what this fleet builds, that nested virtualization is offered to Linux guests only, so a macOS guest reports no hypervisor support.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: The sources read

- **WHEN** the sources are read
- **THEN** Tart's `docs/faq.md:59-62` and `Commands/Run.swift:362-368` at the 2.42.0 tag restrict `--nested` to Linux guests on M3 or later with macOS 15, and the prior art `nazarewk-iac/nix-configs` `definition.md` blocker 13 reads `kern.hv_support: 0` inside a macOS guest

#### Scenario: A guest supports nesting

- **WHEN** `sysctl kern.hv_support` reads 1 in a clone
- **THEN** this assumption is void; modules that start a Linux VM on a Mac may join a clone test's configuration

### Requirement: A578 — Tart's read-write virtiofs shares can corrupt data

It is believed of Tart's directory shares, independent of what this fleet builds, that a read-write virtiofs share can corrupt files written through it, git repositories especially, while read-only shares are not reported to.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Evidence recorded so far

- **WHEN** the evidence is read
- **THEN** it is openai/tart issue #1271, open since 2026-06-18, as cited by the prior art `nazarewk-iac/nix-configs` `tart.research.md:546-547`

#### Scenario: The issue is resolved

- **WHEN** issue #1271 is closed with a fix in the Tart version the pin packages
- **THEN** this assumption is void; read-write shares may be reconsidered for result collection

### Requirement: A579 — A clone's restart runs launchd's boot jobs as a Mac's does, apart from hardware and disk timing

It is believed of a macOS guest, independent of what this fleet builds, that its restart runs launchd's boot sequence and system daemons as a Mac's does, differing in hardware, FileVault unlock and when the Nix store volume mounts.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Evidence recorded so far

- **WHEN** the evidence is read
- **THEN** none is recorded yet; the first run of `darwin-first-activation-reboot` records which `org.nixos.*` daemons ran after its restart, and whether the wait4path mutant failed

#### Scenario: A clone and a Mac disagree

- **WHEN** a configuration's boot-time behaviour passes in a clone at a revision and fails on a person's Mac at the same revision, for a cause other than hardware, FileVault or the store volume's timing
- **THEN** this assumption is void; the `darwin-clone-tests` requirement on first activation and restart loses its discharge for boot-time behaviour until the difference is found

### Requirement: A580 — A suspended VM's saved state is bound to the Mac that saved it

It is true of Virtualization.framework's saved state as Tart uses it, independent of what this fleet builds, that it is encrypted for the Mac that saved it and is not pushed with the VM, so a suspended base is baked on the Mac that runs it.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: The source read

- **WHEN** Tart's `docs/blog/posts/2023-09-20-tart-2.0.0.md:84-87` is read
- **THEN** it states that snapshots are locally encrypted, cannot be shared between physical hosts, and are not pushed by `tart push`

#### Scenario: State travels

- **WHEN** a base suspended on one Mac resumes on another
- **THEN** this assumption is void; a base may be baked once and shared, and the bake's placement is re-examined

### Requirement: A581 — A resumed guest's clock is stale until corrected

It is true of a macOS guest resumed from saved state under Tart on stibnite, independent of what this fleet builds, that its clock continues from the moment it was saved until time synchronisation or a set corrects it.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Evidence recorded so far

- **WHEN** the evidence is read
- **THEN** it is measurement M2: a clone suspended at 03:39:33 UTC and resumed 61 minutes later reads 03:39:33 at its first answered `tart exec`, 3,647 s behind stibnite, and is still that far behind 70 s later; its `en0` keeps `192.168.64.2` from its one-hour lease, which `tart ip` reports at once

#### Scenario: The clock is right at resume

- **WHEN** a clone resumed from a base saved more than an hour earlier reads within a second of the host's time before any correction
- **THEN** this assumption is void; the clock correction before time-dependent cases is removed

### Requirement: A582 — The Tart guest agent serves `exec` only in its RPC mode, which Cirrus runs from admin's desktop session

It is true of openai/tart-guest-agent, independent of what this fleet builds, that only its `--run-rpc` or `--run-agent` mode serves `tart exec`, which Cirrus's images start from admin's desktop session, and that `--run-rpc` under a root LaunchDaemon serves it before any login.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: The sources read

- **WHEN** openai/tart-guest-agent at `6d4bd9c7` and cirruslabs/macos-image-templates at `d6a3774b` are read
- **THEN**:
  - `internal/command/root.go:76-83` maps `--run-daemon` to disk resizing and `--run-agent` to the vdagent and the RPC server;
  - :87-94 signal the agent's parent to stop on macOS unless Tart's version device is found, so an image with the agent boots only under Tart;
  - :190-217 listen on virtio socket port 8080, through `internal/vsock/listener.go:17-40`, an `AF_VSOCK` listener and nothing else, so `--run-rpc` alone needs no desktop session;
  - `data/tart-guest-agent.plist` (`/Library/LaunchAgents`, `--run-agent`) and `data/tart-guest-daemon.plist` (`/Library/LaunchDaemons`, `--run-daemon`) are installed by `templates/base.pkr.hcl:174-199`.
  Measurement M6 observed it: with `/etc/kcpassword` and `autoLoginUser` removed and the agent installed only as a root LaunchDaemon with `--run-rpc`, `tart exec` answers after a cold boot and after a suspend and resume while no account is logged in (`who` empty, `/dev/console` owned by root, no Finder), and its commands run as `root` with `PATH=/usr/bin:/bin:/usr/sbin:/sbin`, `HOME` unset and the working directory `/`.

#### Scenario: The root daemon does not serve exec

- **WHEN** in a clone whose agent runs only as the bake's root LaunchDaemon with `--run-rpc`, `tart exec <clone> true` fails after resume or after a restart with no login
- **THEN** this assumption is void in its last part; the bake installs Cirrus's LaunchAgent layout instead, `exec` runs as `admin` after its automatic login, and the restart cases wait for that login

### Requirement: A583 — A TCC database is unreadable without Full Disk Access, and tccd logs every reset request it takes

It is true of macOS 26 with System Integrity Protection on, independent of what this fleet builds, that reading a TCC database needs Full Disk Access even as root, and that tccd records each reset request it takes in the unified log as `TCCAccessReset…` with the sender's uid.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Evidence recorded so far

- **WHEN** the evidence is read
- **THEN** the log half is the stibnite log of 2026-12-02 cited by A567, where the system `tccd` took `TCCAccessResetInternal` requests from `sender_uid=502`; the Full Disk Access half is the platform's documented protection of the TCC databases. Both are to be observed in a clone at task 7.1, by `sqlite3` on the system database refused as root and by the `tccutil` mutant's log line

#### Scenario: The database is readable, or the reset is silent

- **WHEN** root without Full Disk Access reads a TCC database in a clone, or a `tccutil reset` in a clone leaves no `TCCAccessReset` line in tccd's log
- **THEN** this assumption is void; the `darwin-clone-tests` requirement on the test account's reset loses its discharge until its assertion is rebuilt on what the clone does show

### Requirement: Designations for clone tests

The corpus SHALL provide one designation record for each term the `darwin-clone-tests` requirements introduce, recording the term, the phenomenon it denotes and whether that phenomenon is world-only, shared or machine-only, in addition to the records of the requirement `Grounded vocabulary for behavioral requirements`.

#### Scenario: The added designation records are read

- **WHEN** the designation records this requirement adds are read
- **THEN** they are the rows of this table

| Term | Sense | Phenomenon it denotes | Status |
|---|---|---|---|
| person's Mac | — | a host running macOS on which a person works under their own account: stibnite, argentum, rosegold and blackphos | world-only |
| clone | — | a disposable macOS virtual machine on stibnite, copied from a prepared base, used for one test run and deleted after it | shared |
| base | clone | the prepared macOS virtual machine every clone is copied from, holding Nix and no host configuration, suspended so a clone resumes rather than boots | shared |
| fresh Mac | — | a Mac with Nix installed on which no host configuration has ever been activated | world-only |
| clone test | — | a runtime test whose machine is a clone, run by hand on stibnite, whose outcome is recorded | shared |
| live step | — | an action the operator or an agent takes on a person's Mac itself, rather than in a clone | world-only |
| system-level effect | — | a change that reaches beyond the acting account's own home, preferences and keychain: another account's state, privacy grants, the system's accounts and groups, the services the system starts, the system's own files, or what happens at the Mac's next start | world-only |
| restart | Mac | the Mac's shutdown and start again, after which its services start without anyone logging in | shared |
| passing record | clone test | the record a clone test leaves when every case passed, naming what it tried by its exact build | shared |
| mutant | clone test | a deliberately broken variant of what a clone test tries, which that test must fail | shared |

#### Scenario: A term resolves to two phenomena

- **WHEN** a term in this table is found to denote two phenomena in the repository's vocabulary
- **THEN** it is split into two rows with senses, as the requirement `Grounded vocabulary for behavioral requirements` requires
