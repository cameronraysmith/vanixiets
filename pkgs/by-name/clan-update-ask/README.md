# clan-update-ask

`just host update-ask <host>` deploys origin's `main`, as fetched when the command runs, to one host by hand under a root key, and uploads the host's stored machine key.
[Deploy delegation](../../../packages/docs/src/content/docs/development/operations/deploy-delegation.md) describes the hold it writes and what it refuses.

Before it activates, the command waits, at most an hour, until no rollback watcher (`fleet-deploy-watch`) runs on the host and its comin has nothing in progress; past that it releases its hold, activates nothing and exits 4.
A watcher whose deployer died can run for up to 7,500 s, longer than that wait.
No option skips the wait; to end the watcher on purpose, run the command the message gives as root on the host, then run `just host update-ask <host>` again:

- NixOS: `systemctl stop fleet-deploy-watch-<id>`
- a Mac: `launchctl bootout system/org.vanixiets.fleet-deploy-watch`

After that nothing returns the host to its previous system, and a return already under way may stop partway, so read what the host runs (`readlink -f /run/current-system`) first.
When the watcher's state cannot be read, the message says so and gives no command.

A checkout whose working tree predates `--from-main` still has the old recipe, which runs the program of its local `origin/main` directly; when that `origin/main` predates the fetch too, the deploy gets neither the fetch nor the floor and nothing says so.
The protection starts at the first checkout whose working tree has the recipe with `--from-main`.
