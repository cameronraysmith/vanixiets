---
title: Deploy delegation
description: "How an agent session asks cinnabar's fleet deployer to redeploy a host at a merged commit, what the answer means, and how requesters, targets and the deployer itself are added, revoked or moved."
---

<!-- withdrawn: delete this block, down to the closing colons, once flake.lib.fleetDeployer.keys is set again -->
:::caution[Withdrawn]
**No host trusts the fleet deployer now, and every deploy it is asked for fails.**
`flake.lib.fleetDeployer.keys` is null, because its key was root on every server and lay on cinnabar, the server that is reached from outside.
Servers take [signed releases](/development/operations/releasing/) by themselves. A single server gets the release with `just host update-ask`, and any other commit with `just host repair`.
:::

An agent session redeploys a fleet host by asking the fleet deployer on cinnabar, not by holding any key that reads the host's secrets.
The deployer deploys only commits already on `main`, only to hosts the requester may reach, one deploy per host at a time.
It answers with the log and one exit status that covers the deploy and a health check after it.
The design is the `delegate-fleet-deploys` change (CAM-115).
What the operator does, from releasing a commit to answering a post, is in [Releasing to the servers](/development/operations/releasing/).

## Asking for a deploy

From an omnigent worker whose owner holds a request credential:

```bash
fleet-deploy <host>                      # at the head of main
fleet-deploy <host> <commit>             # at a merged commit
fleet-deploy <host> --session <id>       # the id is logged, not verified
fleet-deploy <host> --hold 48            # hold the host for 48 h instead of 24 h (at most 72)
ssh fleet-deployer release <host> --session <id>   # end this session's hold on the host
```

`fleet-deploy` is `ssh fleet-deployer deploy …`. The SSH alias names `cinnabar.sciexp.internal`, the account `fleet-deployer` and the worker's request key, with no agent.
Nothing else can be run through it: any other command is refused.

Before it activates, a deploy appends a hold line to the host's deploy record, 24 h long unless `--hold <hours>` asks for 1 to 72, and reads the record after it.
An older deploy of the host has not finished when its hold is active and its system was not activated since. A hand deploy has not finished while its hold is active. The new deploy then releases its own hold, activates nothing and ends busy, naming the older hold.
Otherwise it waits until no rollback watcher of an earlier deploy or convergence runs on the host, and comin there has no evaluation, build or deployment in progress (a host without comin counts as idle). It also waits until no `switch-to-configuration` runs there, which can go on after the watcher of the deploy that started it has ended.
It activates only while its own hold is active and its own rollback watcher runs on the host, so a deploy whose hold someone released, or whose host restarted in between, ends failed with nothing activated.

While any hold on the host is active, comin's gate converges nothing there, so the session can keep working on what it deployed.
A hold ends only when it expires or is released; a merge to `main` does not end it.
`release <host>` ends every active hold on the host that its caller may release: for a session the holds it set (the same requester and the same `--session`), for the person steering, through their steering key, which releases holds and deploys nothing, all of them.
Neither ends the hold of a hand deploy whose system was not activated since; it ends with that deploy or expires, 24 h after it was set.
Once that system was activated the steering key ends it, which is for a hand deploy known to have died: one that goes on would switch the host beside the next deploy.
While a deploy of the host holds its lock, a release ends busy.
A deploy that ends without activating (busy, or failed before or during the activation while the host is read running another system) releases its own hold, and says so; one whose host runs the new system, or cannot be read, after a failed activation keeps it.

On a NixOS host the new system becomes the one the host starts from only as the last step, after the host confirmed the deploy and the health check passed.
Until then a restart returns the host to the system it started from before, and the message of a deploy that ends earlier says so.
The step gives way when another deploy's hold followed this one's, or when the host runs another system by then: the deploy ends failed, saying that a later deploy took over.
When a rollback watcher on the host had ended failed, the first line of the log names it, because a return to an earlier system may not have completed.

A person's own `just host update-ask <host>` holds the host too, with the session `hand`, only while it runs. It releases the hold when its update ends, activated or not, and the hold expires after 24 h if the run dies or the host no longer answers.
It gives way to an older unfinished deploy as well, and then prints how to tell whether that deploy is dead. For a deploy through the fleet deployer it also prints the command that releases its hold as root on the host, and what follows from running it. For another hand deploy it prints that command only once that deploy's system was activated, to be run when that deploy is known to have ended.
Only an account holding a root key can run the update, because it uploads the host's stored machine key, which only the root keys and the recovery key open; the fleet deployer opens no machine key and uploads nothing.

It serves cinnabar, magnetite, pyrite, argentum and rosegold.
Run it from orbifold's `platform/vanixiets`; in a clone of the public repository it refuses, because nobody has judged that `origin/main`.
It fetches the newest signed release from the branch `deploy` of the source setting's repository (`modules/lib/fleet-convergence.nix`), with your own git credentials.
From a clean clone at that release it runs `with-root-key --alone clan machines update <host>`, and asks for the key's PIN and one touch.
Before your yes it names the commit and the time it was signed. If that is older than you expect, answer no: an earlier release passes the check too.

It stops before building anything where no root identity is available, as in an agent's session elsewhere.
It also stops where the fetch fails: nothing local is deployed instead.
It refuses when no release key signed the newest commit of `deploy`.
It also refuses when that commit does not hold the files of the commit of `main` it names.
It refuses a release that does not descend from the floor in `modules/lib/secret-rotation/activation-floor.nix`, the one `vanixiets-activate --rev` has.
It also refuses to update when the clone is no longer the fetched commit unchanged.

The recipe also runs the program of the release: the local `origin/main` selects only the program that fetches and checks the release.
A release from before this rule has a program that takes `main`; it is not run, and the command asks for a newer release.
A checkout whose working tree and `origin/main` are both older than this rule still deploys `main`: fetch and update it first.
The fetches leave the checkout's refs as they are.

A Mac activates whether or not its primary user is logged in at its desktop.
Without that login, the agents under `launchd.user.agents` are installed but not loaded; the activation names each, and macOS loads it at the next login.
A home-manager agent in the `gui` domain is different: its home, and with it the Mac, activates only while that person is logged in at the desktop. Of argentum and rosegold, neither has such an agent.
A Mac's activation restarts its tincr daemon whenever its mesh host files change, and clan runs that activation in the foreground of the ssh session, so a remote deploy of a Mac whose change touches its mesh host files goes over a path outside the mesh, the Mac's LAN address set as its `HostName` in `~/.ssh/custom_config`, with ssh keep-alives (`ServerAliveInterval`).
`hand` is a reserved session name that no request may use.

`just host repair <host> <commit>` puts a commit of a clone on a NixOS server without the deployer, the forge or the mesh ([Break-glass recovery](/development/operations/break-glass-recovery/#repair-a-server-from-a-clone-on-your-disk)).
Its hold stays for 72 h, names the last commit attributed to the server as `commit`, and has the session `repair <first 12 digits of its own commit>`, which no request can name, since a session id holds no space.

| Exit | Outcome | Meaning |
|---|---|---|
| 0 | deployed | the host runs the commit's configuration, answers, and reports no failed unit or job, and a NixOS host starts from it |
| 0 | released | the holds the reason names are released |
| 3 | refused | malformed request, host outside the requester's reach, commit not on `main`, NixOS closure not built by CI, a failed `clan vars check`, a hold over 72 h, the reserved session `hand`, a Mac, or a release when no hold is active or none of the active ones is the caller's to release; nothing was contacted for such a deploy. Also a commit that names no machine key the host holds, which is read on the host after the deploy's hold was set: the hold is released and nothing is activated |
| 4 | busy | another deploy of the host held its lock for 10 minutes, or an older deploy of it has not finished. Or a rollback watcher, comin or a running switch on the host kept it busy for an hour, or another activation was running on it when this one was to start. The deploy's hold is released. For a watcher the reason names the command that ends it, for a switch the one that shows what it waits for. For a release: a deploy of the host holds its lock |
| 5 | unreachable | the host did not answer within 10 s (asleep or away); nothing was queued |
| 6 | failed | the reason says which: nothing was activated; the activation failed and the host's watcher was stopped, the deploy's hold being released only when the host was read running another system; or the host runs the commit's configuration, confirmed and healthy, but the step that makes it the start-up system failed, gave way to a later deploy, or did not end within its 2 minutes and was stopped, which leaves unknown what the host starts from |
| 7 | unhealthy | deployed and answering, but a unit or job failed, or the newest activation line of the deploy record names another closure; the host keeps the configuration, and a NixOS host restarts into its earlier one |
| 8 | rolled back | the host was not confirmed after activation, usually because it stopped answering, and was read back on its previous system |
| 9 | unconfirmed | the host was not confirmed after activation and was not read back on its previous system |

Every request is appended to `/var/lib/fleet-deployer/requests.jsonl` on cinnabar and posted to the ntfy topic `fleet-deploy`, with refusals, unhealthy deploys and rollbacks at high priority.
The telemetry store gets a copy of each ended deploy, without who asked, in which session, with which command and why it ended so ([`deploy_request`](/development/operations/fleet-observability/#the-tables)).
The host's own deploy record (`/var/log/deploy-record.jsonl`) is the second witness, and carries the hold and release lines.

## Who may deploy what

Targets are derived, never listed (`flake.lib.fleetDeployer.targets`): every NixOS or darwin machine that is enabled, except stibnite and blackphos.
A cloud machine is enabled by its `enabled` flag in `modules/lib/cloud-machines.nix`, which terranix provisions from; any other inventory machine is enabled.
Re-enabling a cloud machine makes it a target with no other change.

Reach follows each machine's `primaryUser`, which `modules/lib/hosts.nix` derives from the host's one attachment with `primary = true` (`modules/lib/host-users.nix`):

- a shared server (no primary user) is reachable by every operator (`operators` in `modules/lib/fleet-deployer.nix`);
- a personal machine is reachable by its primary user and by the admin.

`nix eval .#lib.fleetDeployer.requesters` prints each requester's reach.
The machine checks fail when a disabled or excluded machine would be in reach, or when any host other than a target accepts the deployer's key.

## Adding a requester

1. Make the person an operator in `modules/lib/fleet-deployer.nix`, or the primary user of their machine (`primary = true` on their attachment in `modules/lib/host-users.nix`). The requesters are the owners in `flake.fleet.workers` (`modules/lib/fleet-workers.nix`), so a person with an omnigent worker is a requester with nothing more to declare.
2. Enable `deployRequestKey` for their worker, generate its vars on stibnite with `clan vars generate <agent host> --generator omnigent-<user>-deploy-request`, and commit both together.
3. Deploy cinnabar, which picks up the new forced-command line, and the agent hosts, which deliver the key.
4. To let the person release holds themselves, have them generate a steering key on each security key they carry, with user verification (`ssh-keygen -t ed25519-sk -O verify-required`), add the public halves to their `flake.users.<account>.meta.steeringKeys` and deploy cinnabar. No clan vars generator holds them, so no agent session can read them, and each use needs the key's PIN and touch. Losing one security key leaves the others. A steering key shares its security key's FIDO2 PIN retry counter with anything else that uses the token (pyrite's lock screen uses the PIN and touch of YubiKey 32720759), so a mistyped PIN at either spends the same count. To use a key from a Mac, attach only that security key while running `ssh-keygen-sk -K` (from the `ssh-sk` package): every steering key has the application `ssh:vanixiets-steering`, so two tokens download to the same file name.

## Revoking

- **A requester:** remove their worker owner entry from `flake.fleet.workers` (which also removes their workers) and deploy cinnabar. Their key no longer opens the account.
- **A target's trust:** a machine that stops being a target loses the deployer's key at its next deploy. To withdraw all trust at once, set `flake.lib.fleetDeployer.keys = null` and deploy the targets from stibnite.
- **Read access:** there is none to withdraw. A deploy uploads nothing, so no secret is encrypted to the deployer's age key, and `sops-correspondence` fails on one that names its user, its group or its key. The key still opens earlier revisions of the targets' stored machine keys, which have been replaced since (`modules/lib/secret-rotation/machines.nix`).

## Moving the deployer

The deployer's keys are generated on its host by `fleet-deployer-keys` and never leave it.
To move it, for example to cinnabar's successor:

1. Import `flake.modules.nixos.fleet-deployer` on the new host, set `deployerHost` in `modules/lib/fleet-deployer.nix`, and deploy the new host from stibnite.
2. Read the new public halves there, as `fleet-deployer`: the age one from `/var/lib/fleet-deployer/keys/age-pq.pub`, the SSH one with `ssh-keygen -y`. Commit them to `flake.lib.fleetDeployer.keys` and `sops/users/fleet-deployer/key.json`.
3. Replace `sops/users/fleet-deployer/key.json` with the new age key (`clan secrets users add -f`); no secret is encrypted to it, so none is re-encrypted. Then deploy each target from stibnite so it trusts the new address and key.

The move rotates both keys.

The sops group `fleet-deployers` holds the deployer's user alone and reads no secret.
An activation-phase var reaches a host only at install or by an upload under a root key (`just host update-ask <host>`, `clan vars upload`), never through the deployer.
`fleet-deployer-keycheck` fails daily, and at start, while the keys' modes, owner or public halves differ from the flake.
