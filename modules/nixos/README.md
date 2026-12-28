# NixOS aspects

This folder has the modules that only NixOS hosts take.
Three of them change how people work on a server, and are explained here.
Paths in this file are relative to `modules/`.

## Rented servers

Both provider aspects import `nixos/rented-server.nix`, so every rented server takes it with its provider and no host is named.
clan-core's recommended defaults (`nixosModules/clanCore/networking.nix`) open UDP 5353, multicast DNS, on every interface of every NixOS host, which suits a machine on a home or office network, where neighbours find it by its `.local` name; pyrite keeps it.
A rented server has no such neighbours on its uplink, so the aspect leaves 5353 out of the ports its firewall opens on every interface.

`nixos/closed-ports.nix` does the removal: an aspect imports it and adds a port to `vanixiets.closedPorts.tcp` or `.udp`.
A list definition cannot take an element out of `networking.firewall.allowedUDPPorts`, and replacing the list would drop every port a later module adds.
The firewall builds its rules from `networking.firewall.allInterfaces`, so the module restates that option from its own default with the closed ports filtered out.
It is the only definition of that option, since a second restatement of the default would double its port ranges.
`allowedUDPPorts` itself therefore still reads 5353 on these hosts, and the ports a host opens are read from `allInterfaces.default`.

An assertion fails the host when a closed port is in no `allowed…Ports` list, and evaluation fails if nixpkgs renames `allInterfaces`, so the removal cannot stay behind unnoticed.
Another fails the host when a port range or one interface's list opens a closed port again.

With 5353 closed a server neither answers multicast DNS queries nor receives answers to its own, on any interface: its `<host>.local` name does not resolve for ZeroTier members, the one link on which clan's ZeroTier service turns multicast DNS on.
Fleet names come from the hosts files and the mesh resolvers and do not use it.

## The build lock

Builds have a lock of their own.
On every NixOS host with the evaluation lock (magnetite, pyrite, cinnabar and electrum as of 2026-11-27; galena and scheelite once provisioned), `nixos/nix-build-lock.nix` installs `nix-build-locked`.
A build started in a shell on such a host, by root or an ordinary user, runs through it: `nix-build-locked nix build -L --no-link .#checks.x86_64-linux.<name>`, `nix-build-locked nix-fast-build …`.

It enforces the host's two build rules, and this is where they are stated:
- one build at a time, under an exclusive flock on `/etc/nix/build.lock`;
- no build started while `some avg60` in `/proc/pressure/memory` is 20 or more.

It checks pressure, takes the lock, checks again and releases the lock if pressure rose, so a build waiting on pressure does not hold up the queue.
While waiting it prints one of these every 30 seconds:
- `nix-build-locked: waiting for the host build lock held by <user> pid <pid> since <time> (<command>)`
- `nix-build-locked: waiting for memory pressure to fall: some avg60 … is <value>, at or above 20`

After an hour of waiting it exits 75 without building; otherwise it execs the build, whose exit status is its own, and the lock is released when the build and everything it forked exit.
`services.nixBuildLock` holds the lock path, the threshold (`pressureThreshold`) and the bound (`maxWait`, seconds).
The lock files are tmpfiles `f` lines at 0444 root, like the evaluation lock's.
Every user can take the lock on a read-only descriptor, none can truncate, replace or remove it, and the wrapper never creates or deletes them.

On magnetite `/tmp/cam124-build.lock`, which sessions took with `flock` before the command existed, is a root-owned symlink to `/etc/nix/build.lock` (`services.nixBuildLock.legacyLockFile`, excluded from the /tmp age cleanup).
A session still doing `exec 9</tmp/cam124-build.lock; flock 9` and `nix-build-locked` therefore wait for each other.
Such a session appears in the waiting line only as a build whose process is not visible, and it checks no pressure, so new sessions use the command.

Only builds started through the command take the lock; nixbot's builds, builds dispatched to the host as a remote builder and `nix build --store ssh-ng://…` from another host go to its daemon directly.
So does `just host repair`, on purpose: a repair of magnetite or pyrite does not wait for the build lock, and may run beside a build that holds it.
`checks.x86_64-linux.nix-build-lock-rehearsal` (`checks/nix-build-lock-rehearsal.nix`) runs the wrapper against a stub build and a pressure fixture.

While a round of builds runs, nobody copies anything large to a builder's store or deletes it from there by hand, because that holds up the store and the disk for all its builds.
The automatic collections are outside this rule and take no build lock, since a disk that fills during a round stops every build on it.
They run at the lowest disk and processor priority, on magnetite for one minute as a rule and six at most.

## When the store's disk fills

`nixos/nix-store-relief.nix`, on magnetite, looks at the disk of `/nix` every minute.
Above 85 % it starts a collection at once, the hourly one of `system/harmonia-gc.nix` with one difference: it keeps unused results of the last 6 hours instead of 12.
What is in use or rooted stays, as in every collection.
At 80 % or less afterwards the run helped, and only its metrics tell of it.

- After a run that did not help the next one waits three hours, after one that helped an hour, after one that failed ten minutes, and between 80 and 85 % none starts.
- None starts while another collection has Nix's `gc.lock`.
- To keep it from starting while you publish or sign: `sudo nix-store-relief hold 3 "signing a release"`, for at most 12 hours.
  The hold lapses by itself, at a restart too; `sudo nix-store-relief release` ends it early, and `/run/nix-store-relief/hold.json` says who set it and until when.
  It stops neither a run that has begun nor the hourly collection, which deletes unused results older than 12 hours.
  `systemctl mask --runtime nix-store-relief.timer` would lapse only at a restart, and stops the metrics too.
- The numbers are those of the dataset `zroot/root/nix`.
  It can be stopped by its own quota or by the pool it shares with everything else on the host, whichever has less left, so the metrics carry both (`limit="quota"`, `limit="pool"`).

The program sends no message.
`vanixiets_nix_store_relief_*` in the telemetry store says what the last run did (`result`: helped, not-enough, failed, held, waiting) and the bytes before and after.
It also says how long the disk lasts at the rate of the last three hours.
An alert rule reads these series beside the disk's own.
`checks.x86_64-linux.nix-store-relief` runs the program against a stand-in disk, with a mutant for each rule.

## Alerts for agents

Some alerts are for the agents that work on the fleet and do not go to a person's phone: those of a rule with `audience = "agents"` in `nixos/fleet-alert/rules.nix`.
`fleet-alert.service` on magnetite judges all alert rules every minute.
When such a rule fires, it posts nothing and records the alert in the table `devloop.alert_event` of the telemetry store.
This command shows them:

```sh
just obs agent-alerts
```

It lists every open alert for agents, the oldest first, and then those that ended in the last day.
The first agent that works on the fleet in the morning runs it before anything else, and every agent runs it after a deploy.
Take the open alerts in turn: find the cause, then repair it or record it as work to do, and check later that the alert has ended.
There is nothing to acknowledge or close, because an alert ends when its condition is gone.

An alert for agents is also posted to a person, once, when one of these is true:

- it has been open for the rule's `tellPersonAfter`, 24 hours unless the rule sets another time;
- the rule has a second query, `tellNow`, and it returns a result;
- it has ended and begun again so often that it began more than six times within `tellPersonAfter`;
- its row is still missing from the table 15 minutes after it began, most often because the store did not answer.

`told_person_at` is the time of that post.
It is empty when there was none, and also in rows written before the column existed, where it means not known.
