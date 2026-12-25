# Tasks

A task is ticked only when `main` holds its result.
Each task names how it is verified.
None of them spends money or touches `kubernetes/clusters/local*`, `kubernetes/nixidy/`, `kubernetes/tests/local-k3d/` or `modules/apps/cluster/`.
Runtime tests with x86_64-linux machines run on pyrite, those with aarch64-linux machines can be run by hand on a Mac; either way with the whole output kept in a log.

## 1. Records

- [x] 1.1 Record the findings about k3s, Cilium and the `k3s-server` module, and the September 2026 plan, in ADR-007 to ADR-010 and the cryolite charter — verify: the five files are under `docs/notes/development/kubernetes/` and listed in its README
- [ ] 1.2 Correct the sentences of ADR-007 to ADR-010 and of the charter that the agreement of 24 December 2026 has overtaken — verify: `rg -n 'OCIRepository|cosign|oci-push' docs/notes/development/kubernetes` finds only text marked as superseded
- [ ] 1.3 Correct `openspec/changes/capi-hetzner-cluster`, which still delivers an `OCIRepository` digest to the nodes, runs our programs through image descriptions and depends on tests this change no longer plans — verify: `openspec validate capi-hetzner-cluster` passes and it names a `GitRepository` instead
- [ ] 1.4 Name every runtime test of this change in `docs/notes/development/kubernetes/workflows/06-testing.md` and in `modules/README.md` §On-demand VM tests — verify: each `vmTests` attribute of this change appears in both

## 2. Runtime test: a cluster from Git, on k3s's own network

- [ ] 2.1 Commit nixkube's manifest and image list as generated files that name one nixkube commit, with one command that regenerates both, and add the check, which does not exist yet, on the host that runs the runtime tests that the manifest still equals what that commit renders — verify: the command leaves both files unchanged, the check fails after an edit by hand, the manifest contains neither `flakeRef` nor `nixExpr`, and `flake.lock` has no nixkube entry
- [ ] 2.2 Fetch the images of k3s, Flux and nixkube by digest, with one hash for each processor, and give them to every node — verify: every image that a pod of the test uses is in the list of fetched images
- [ ] 2.3 Add `vmTests.x86_64-linux.cluster-from-git` in `modules/clusters/from-git/tests/` with one server, two agents, Git over plain http and a Nix cache inside the test, and Flux in the server's files; build the old and the new version from our own nixpkgs, with the old one marked; declare its size class and its `vm-test-evaluates-<name>` entry — verify: `checks.x86_64-linux.test-size-classes` and the evaluation check build
- [ ] 2.4 Show Flux first: it applies the first commit without a command from the test — verify: a run's log
- [ ] 2.5 Show a program from the cache on an agent that lacked it — verify: a run's log, with the assertion that no agent held the path before
- [ ] 2.6 Show a commit that moves the program to a new version on the other agent — verify: a run's log
- [ ] 2.7 Show a commit with a missing path that leaves the old version answering, and Flux reporting the failure — verify: a run's log
- [ ] 2.8 Show a sops-encrypted Secret from the branch, decrypted with an age key made during the test; make the cache's signing key during the test too — verify: a run's log, and `checks.x86_64-linux.gitleaks` passes
- [ ] 2.9 Give every Deployment of the test the five-second wait, a readiness probe and `maxUnavailable: 0`, and ask the program continuously during 2.6 — verify: a run's log shows no unanswered request
- [ ] 2.10 State beside the tests what they do not show — verify: the description names each item of the requirement `What the runtime tests do not show is stated beside them`
- [ ] 2.11 Describe the virtual clusters of the runtime tests in `modules/clusters/from-git/` and `modules/clusters/local/`, each with `default.nix`, `nodes.nix`, `git.nix` and `tests/`, and their parts as deferred modules in `modules/kubernetes/` — verify: the runtime tests take their clusters from there, and nothing new is in `kubernetes/`

## 3. Runtime tests: Cilium, an open connection, and the whole local cluster

- [ ] 3.1 Add `vmTests.x86_64-linux.cluster-from-git-cilium`: render Cilium from the `cilium-src` input, fetch its images by digest, and lay it in beside Flux — verify: every node is `Ready` with Cilium and Flux applies the first commit, in a run's log
- [ ] 3.2 Show a network policy that refuses a pod and, after a commit, allows it, while a second pod is allowed throughout — verify: a run's log
- [ ] 3.3 Add `vmTests.x86_64-linux.cluster-from-git-stream`: with Cilium, a commit replaces a program that holds server-sent-events connections open; the client that names its last event resumes on the new copy without a missing event, and the client that does not name it misses some — verify: a run's log
- [ ] 3.4 Repeat the ten moves with the five-second wait under Cilium — verify: a run's log shows no unanswered request, or the wait is corrected to what the run shows
- [ ] 3.5 State the health of each part in read-only Chainsaw files in `modules/kubernetes/tests/<part>/`, each naming a namespace that exists, and run them in the virtual cluster; take out of the scripts what the files assert, and demand the number of tests that passed — verify: a run's log shows Chainsaw passing with that number, an empty test directory makes the runtime test fail, a part that is scaled to zero makes it fail and name the object, and the list of namespaces is the same before and after
- [ ] 3.6 Make it possible to run the runtime tests by hand with a Mac as the host and aarch64-linux machines, from the same source (`vmTests.aarch64-darwin`), and say which machine builds the aarch64-linux programs — verify: a run's log from a Mac for one test
- [ ] 3.7 Describe the equivalent of the whole k3d cluster in `modules/clusters/local/`, with Flux in ArgoCD's place, k3s's load balancer and local disks, and an issuer that checks step-ca against its root — verify: `vmTests.x86_64-linux.cluster-local` passes on pyrite with 11 Chainsaw tests
- [ ] 3.8 Bring the k3d cluster's nine assertion files over: four unchanged, two with new names, three replaced — verify: a comparison of the old and the new files shows nothing else, and all pass in the run of 3.7
- [ ] 3.9 Bring the Gateway API's definitions before Cilium's operator — verify: the run of 3.7 shows them older than the operator's start, and the operator not restarted
- [ ] 3.10 Ask for a page over HTTPS from a machine that is no node — verify: the run of 3.7 shows the answer with the root certificate and the refusal without it
- [ ] 3.11 Restart a machine of the local cluster — verify: a run's log shows every Chainsaw test passing again afterwards
- [ ] 3.12 Show the renewal of a certificate — verify: a run's log shows a new certificate before the old one ends, and the page answered with it

## 4. The k3s module

- [ ] 4.1 Remove the `virtualisation.containerd.settings` block, which has no effect, from `modules/nixos/k3s-server/networking.nix` — verify: a k3s node's evaluated configuration is unchanged apart from that option
- [ ] 4.2 Add `checks.x86_64-linux.k3s-server-eval` — verify: it builds, and fails when `--disable-kube-proxy` is removed from the module
- [ ] 4.3 Add the runtime test of the module on one machine without a network plugin — verify: a run's log, and two recorded changes to the module that make it fail
- [ ] 4.4 Add a NixOS module, `flake.modules.nixos.cluster-node`, that lays in what a cluster needs before Git, and take the nodes of the runtime tests from it — verify: the runtime tests pass with it

- [ ] 4.5 Open the tunnel port that our Cilium settings use: `modules/nixos/k3s-server/networking.nix:46-49` opens UDP 8472 and 4789 for VXLAN, while `kubernetes/modules/cilium/default.nix:80` sets `tunnelProtocol = "geneve"`, whose default port is UDP 6081 — verify: `k3s-server-eval` fails without 6081, and pods on two nodes that use the module and Cilium with Geneve reach each other with the firewall on, in a run's log
- [ ] 4.6 Pass server-only options to servers only: `modules/nixos/k3s-server/default.nix:84-97` gives every role the `--disable=` entries, `--flannel-backend`, `--disable-network-policy`, `--disable-kube-proxy` and `--disable-cloud-controller`, which k3s defines for `k3s server` and not for `k3s agent`; `clusterInit` also defaults to true, which nixpkgs refuses for an agent — verify: `k3s-server-eval` compares an agent's command line, and an agent that uses the module joins a server, in a run's log

## 5. Checks before a merge

- [ ] 5.1 Check a cluster's rendered files for `flakeRef`, `nixExpr`, floating tags, images that Nix does not fetch, and Deployments without the safe replacement — verify: the check builds, and fails for one example of each
- [ ] 5.2 Check the files that install Flux, and `spec.verify` for a real cluster — verify: the check fails with a fourth controller, and for a real cluster without `spec.verify`
- [ ] 5.3 Add `k8s-node-identity-free-<cluster>` and `k8s-closure-secret-free-<cluster>` once a real cluster is described — verify: each fails for the example in its requirement

## 6. Before the first real cluster

- [ ] 6.1 Make nixbot fail when an upload to the cache fails — verify: a build whose upload is refused is reported as failed
- [ ] 6.2 Pin a program in the cache while the cluster branch names it, and release the pin afterwards — verify: the cache lists the pin
- [ ] 6.3 Ask the cache for every path of a program's closure before its commit may reach the branch — verify: with one path missing, the step fails and names it
- [ ] 6.4 Ask the repository owner what Flux follows, with the recommendation of `design.md`, whose signature the branch's newest commit then carries, and which keys are listed — verify: the answers are in `design.md`
- [ ] 6.5 Switch on `spec.verify` and show that an unsigned commit and one signed by an unlisted key are refused — verify: a run's log shows `SourceVerified=False` and the cluster unchanged for both
- [ ] 6.6 Deliver the age key and the public keys to a server without putting the private key in its Nix store — verify: `k8s-closure-secret-free-<cluster>` passes and Flux decrypts a Secret
- [ ] 6.7 Make the three Secrets of a real local cluster, GreptimeDB's users, step-ca's password and the intermediate key, and commit them encrypted — verify: Flux decrypts them there, and the Chainsaw tests for step-ca, the Secrets and GreptimeDB pass
- [ ] 6.8 Write the cluster's files to what 6.4 settles, so that no store path of ours is committed on `main` — verify: a merge on `main` changes the cluster's branch only after 6.3 has passed for every program in it
- [ ] 6.9 Ask the repository owner whether a cluster's encrypted secrets may lie in `modules/clusters/<name>/` — verify: the answer is in `design.md`; until then the real cluster uses `secrets/clusters/<name>/`
- [ ] 6.10 Add a rule for the real cluster's secrets to `.sops.yaml`, with the keys that `design.md` settles — verify: a file in `secrets/clusters/<name>/` is encrypted to those keys and no others
- [ ] 6.11 Run the Chainsaw files of the virtual cluster against the real one — verify: their output, and nothing in the cluster was created or changed by them
- [ ] 6.12 Move the root and the intermediate certificate out of `kubernetes/clusters/local/pki/` before that tree goes with k3d — verify: nothing in `modules/clusters/` reads from `kubernetes/`

## 7. Verification of the whole change

- [ ] 7.1 Run every runtime test of this change from the merged revision, once on pyrite — verify: one log for each, ending in success
- [ ] 7.2 Check each requirement of the delta specs against a log, a check or a review rule, and record those without one as open — verify: `openspec validate k3s-nixos-vm-tests --strict` passes and the list is in the change's verification record
- [ ] 7.3 Confirm that the k3d cluster's paths are unchanged — verify: `git diff --stat` over them is empty
