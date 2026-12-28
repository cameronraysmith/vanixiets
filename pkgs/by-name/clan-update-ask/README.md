# clan-update-ask

`just host update-ask <host>` deploys the `main` of the source setting's repository (`modules/lib/_fleet-source.nix`), as fetched when the command runs, to one host by hand under a root key, and uploads the host's stored machine key.
[Deploy delegation](../../../packages/docs/src/content/docs/development/operations/deploy-delegation.md) describes the hold it writes.

The hold lasts while the command runs: it is written before the wait below and released when the update ends, whether that activated or not.
Its expiry, 24 h after it was written, bounds a run that dies or can no longer reach the host.
It must outlast every run, because the host takes a release once it passes, and clan evaluates, builds and switches in one command.

When an older deploy of the host has not finished, the command releases its own hold, activates nothing and exits 4.
It then prints how to tell whether that deploy is dead, the command that releases its hold, and that hold alone, as root on the host, and what follows from running it.
Another hand deploy's hold counts for as long as it is active, also once its system was activated, because a restart into that system writes the activation line while the run may still switch.
It ends when that run ends, or at its expiry, and no `release` through the fleet deployer ends it earlier while that deploy has not activated.
Once it has, the command also prints how to release the hold, for a run that is known to have ended.
For a hold whose id is not 12 hexadecimal digits it prints no command, since no deploy program writes one.

Just before `clan machines update` it reads whether its own hold still stands, and stops when someone released it; a release after that read goes unseen, because clan evaluates and asks for the key before it activates.

Before it activates, the command waits, at most an hour, until no rollback watcher (`fleet-deploy-watch`) runs on the host, its comin has nothing in progress and, on NixOS, no `switch-to-configuration` holds its lock. Past that it releases its hold, activates nothing and exits 4.
A watcher can outlast that wait: one whose deployer died runs for up to 9,900 s.
Of these, up to 1,200 s are its wait for the new system's switch to end, and up to 1,200 s its wait for a running switch before it returns the host.
A switch that hangs can outlast its watcher, and an update beside it would set the system profile and then fail before the boot entry; the message names its process, and `systemctl status <process>` on the host shows what it waits for.
No option skips the wait; to end the watcher on purpose, run the command the message gives as root on the host, then run `just host update-ask <host>` again:

- NixOS: `systemctl stop fleet-deploy-watch-<id>`
- a Mac: `launchctl bootout system/org.vanixiets.fleet-deploy-watch`

After that nothing returns the host to its previous system, and a return already under way may stop partway, so read what the host runs (`readlink -f /run/current-system`) first.
When the watcher's state cannot be read, the message says so and gives no command.

A checkout whose working tree predates `--from-main` still has the old recipe, which runs the program of its local `origin/main` directly; when that `origin/main` predates the fetch too, the deploy gets neither the fetch nor the floor and nothing says so.
The protection starts at the first checkout whose working tree has the recipe with `--from-main`.
