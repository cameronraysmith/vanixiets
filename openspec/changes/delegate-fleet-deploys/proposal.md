---
linear_story_id: CAM-115
linear_story_identifier: CAM-115
linear_story_title: "Delegate fleet deploys to agent sessions through a scoped deployer"
linear_story_url: https://linear.app/cameronraysmith/issue/CAM-115/delegate-fleet-deploys-to-agent-sessions-through-a-scoped-deployer
linear_story_state: In Progress
linear_team: CAM
linear_project: nixbot-herculesci-cicd
last_synced_state: In Progress
last_synced_at: "2026-11-18T22:28:54Z"
review_round: 0
max_review_rounds: 3
attempt_log:
  - { at: "2026-11-18T21:34:28Z", transition: "Backlog->Todo", outcome: "posted", note: "Created in Backlog with the seeded description, related to CAM-112 and CAM-109, moved to Todo, bind comment posted" }
  - { at: "2026-11-18T22:28:54Z", transition: "Todo->In Progress", outcome: "posted", note: "Gate 1 approved by the operator (Q33); the issue was already In Progress, the update was re-applied and confirmed by read-only view" }
  - { at: "2026-12-23T20:07:20Z", transition: "proposal->description", outcome: "dropped", note: "proposal.md revised on 2026-12-23: the deployer reads no secret and uploads nothing (decided 2026-12-21, built), its age identities are unused and their deletion awaits the operator's word, and by his decision of 2026-12-23 it deploys only what he has released, which is not built. The issue description was not re-synced, because the revising session made no Linear write; re-sync it from proposal.md when the revision lands. State unchanged, In Progress" }
---

## Why

Before this change only stibnite could deploy the fleet. It held the one clan admin age key that unlocked machine keys, and the SSH identities the targets accept. Agent forwarding is off fleet-wide, and copying personal keys is ruled out. So an agent session on any other host could not redeploy or reactivate a host without the operator at stibnite, and work stalled whenever stibnite slept.
Sessions are now multi-user (cameron, later janettesmith), and CAM-112 is planning the agent host and cinnabar's successor, so where deploy power lives has to be settled now.
The goal is that sessions can deploy what the merge gates already admitted, unattended and with feedback. No session or agent host should ever hold the admin key or root on a target.

## What Changes

The operator decided Q1–Q8 and Q30–Q33 on 2026-11-18 (`brainstorm.md`, "Operator decisions"). The change implements O4, deploys as a service. The decisions D1–D17 are in `design.md`.

The plan as it stands on 2026-12-23:
- A deploy uploads nothing to its target and reads no secret; the operator decided that on 2026-12-21, and it is built. The deployer's age identities are therefore unused. They still exist, and deleting them waits for the operator's explicit word.
- Only the servers are deployed; a request for a Mac is refused for now.
- The deployer deploys only what the operator has released. He decided on 2026-12-23 that the rule of `converge-fleet-to-main-by-pull`, that a merge alone changes no host, covers the deployer: "Yes, if this seems most reasonable and in line with our security posture." This is not built. Its check lands switched off, and switching it on is his act after his first release.
- A deployed system is to become the system its host starts from only after the host is confirmed, and the rollback watcher is to be told which system to return to. Neither is built.

**A deployer that deploys on request**
- From: a deploy is `clan machines update` or `just activate`, run by the operator on stibnite with the operator's admin key.
- To: a requester asks one deployer to deploy one machine at one commit that is already on `main`. The deployer checks that the requester may deploy that machine, holds a per-machine lock, checks that the machine holds the machine key the commit names, activates the machine without uploading anything to it, waits a settle period, and checks the host's health. It returns the log and a single outcome to the requester.
- Reason: deploy power sits in one place that runs no untrusted or session code. A requester's credential can only redeploy what CI and the merge queue already admitted.
- Impact: non-breaking. The operator can still deploy unmerged work from a workstation.

**Requesters and their credentials**
- Each user's sessions get a deploy-request credential delivered the same way as the other omnigent worker credentials. A role policy decides which hosts each requester may deploy. Shared servers are open to every operator; a personal machine is open to its primary user and to the admin. Disabled hosts are never deployable.
- Every request is recorded with requester, machine, commit, closure and outcome, and announced through the fleet's ntfy path. Refusals and failed verifications are included.

**A deployer key that reads nothing**
- As first built, the deployer had its own age identity, generated on the deployer, which read the machine keys and activation-phase vars of in-scope machines, because clan's update uploads the machine key at every deploy. Since 2026-12-21 a deploy uploads nothing: the deployer compares the public halves of the keys a target holds with the key the commit names, and no secret file names the deployer as a reader. The age identity still exists on the deployer and is used for nothing.
- The deployer's SSH key is accepted only from the deployer's mesh address, without agent forwarding, port forwarding or a PTY. Targets are resolved from the host registry and passed explicitly, so clan's network selection (F36) is never consulted.

**Out of scope**
- Pull-based self-activation (O6) and deploy-on-merge from a nixbot effect (O7). O7 can later be added as a second requester without changing the deployer.
- Key-file permissions on other hosts (brainstorm F12, Q8). The operator chose to fix permissions rather than rotate keys, and a separate hardening change covers that. This change applies the lesson only to the deployer's own keys.

## Capabilities

### New Capabilities
- `fleet-deploy-delegation` (behavioral): a requester other than the operator can have a fleet host redeployed at a merged commit, and gets back the outcome of the deploy and of its health check. Every request is authorized per requester and machine, recorded, and announced. Deploys of the same host never overlap. A host that is asleep or unreachable is reported as such, and no deploy is attempted. Once the operator has switched the release check on, only a commit he has released is deployed.
- `fleet-deploy-delegation-interface` (interface): the request channel and its forced command, the commit gate against `main` and CI status, the release check, the per-machine lock, the deployer's target SSH restrictions, and the audit and notification records. Trust boundary: the property ends at the deployer's account and its SSH key. Root on the deployer host, or a compromised merge gate, defeats it, and no guarantee is claimed past the activation the target performs.

### Modified Capabilities
- `secret-custody` (behavioral): the deployer is named as a reader of no secret file. Operator credentials stay readable by the operator alone. Until 2026-12-21 this delta made the deployer a reader of the in-scope machines' machine keys and activation-phase vars.
- `secret-custody-interface` (interface): the correspondence check fails any secret that names the deployer's key, user or group, and compares each secret file under `vars/` with its reading machine's key.
- `world-assumptions` (world): eleven new designation rows and five assumptions, A155–A159:
  - with the sops backend, a machine key opens all of that machine's secrets;
  - clan's update always sends the machine key and checks every machine first, which is why the deployer no longer runs it;
  - laptops are often unreachable;
  - CI builds darwin closures only best-effort;
  - a job handed to the service manager outlives the connection that started it.

## Impact

- New:
  - a `fleet-deployer` account and request command on cinnabar, moving with its CAM-112 successor;
  - a `fleet-deployer` sops user and a `fleet-deployers` group, which since 2026-12-21 read no secret and remain in the tree until the operator has them deleted (deploy targets: enabled NixOS and darwin machines except stibnite and blackphos; today argentum, cinnabar, magnetite, pyrite, rosegold);
  - per-user deploy-request credentials among the omnigent worker credentials;
  - the ntfy topic `fleet-deploy`.
- Changed: `authorized_keys` for root on in-scope NixOS hosts and for the primary user on in-scope darwin hosts. The `secret-custody` correspondence check. The recipients of the targets' `sops/secrets/<machine>-age.key` gained the deployer on 2026-11-18 and lost it again with the decision of 2026-12-21.
- Interacts with: CAM-109/tincr (target names and `deployUser` come from `flake.lib.hosts`), CAM-112 (where the deployer and agent hosts live), CAM-87's verifying `ntfy-send`, and ADR-005's deploy record as the host-side witness.
- Unchanged: nixbot, gitea-mq and the merge gates; stibnite's own `just activate`; how sops-nix decrypts on the target.
