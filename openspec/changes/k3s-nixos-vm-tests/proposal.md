## Why

This repository describes no Kubernetes cluster that starts the way our clusters should: from Git, from the first minute. Its one integration test runs the `local-k3d` development cluster, whose nodes are containers, not NixOS machines, and which is set up by hand before ArgoCD takes over. Whatever is set up by hand at the start has to be maintained by hand afterwards.

On 24 December 2026 the repository owner agreed to another start for every new cluster: its machines run NixOS and k3s, NixOS installs Flux at boot, and Flux takes everything else from a Git branch. Our own programs come from the Nix store, so we build no container images. A trial with three virtual machines had shown this working the evening before, on k3s's own network and without secrets. This change turns that trial into a lasting test, and writes down what a real cluster needs beyond it.

## What Changes

The terms used here: *Flux* is a program inside the cluster that reads a Git branch and makes the cluster match it. *nixkube* is a Kubernetes storage plugin (a CSI driver) that mounts programs from the Nix store into containers. A *fixed store path* is the full `/nix/store/…` path of one built program, so it names exactly one version.

**How a cluster starts**
- From: a person installs the network, the secrets, the certificates and ArgoCD with command-line tools; the earlier plan for new clusters packed the cluster's files into an OCI artifact whose digest was written into the machine.
- To: k3s applies a few files that NixOS put on the server. They hold Flux, one `GitRepository` naming the branch, and the `Kustomization` that starts from it. Everything else comes from the branch. Four things cannot, because something needs them before Flux applies the branch: the cluster's network where it is not k3s's own, the Gateway API's definitions where that network runs a Gateway, the key that decrypts the secrets, and on a real cluster the public keys that commits are checked against.
- Reason: a new version of a program is then one commit, and does not change the machine.

**How programs reach the cluster**
- From: the earlier plan gave each of our programs an image description, which a containerd plugin turned into a container.
- To: nixkube mounts fixed store paths, which each machine downloads from our Nix cache. Nothing is built or evaluated in the cluster. The images that others publish, for k3s, Flux, nixkube and the network, are fetched by Nix by digest.
- Reason: no image or image description of ours has to be maintained. That plugin, nix-snapshotter, stays the way back if nixkube fails us, because k3s already contains it.

**Where a cluster is described**
- From: `kubernetes/clusters/`, `kubernetes/modules/` and `kubernetes/tests/`, a stopgap for the k3d experiment.
- To: one directory for each cluster, `modules/clusters/<name>/`, with `default.nix` (its parts), `nodes.nix` (its machines), `git.nix` (what goes to Git) and `tests/` (its runtime tests). The parts themselves are deferred modules in `modules/kubernetes/`, with their Chainsaw tests in `modules/kubernetes/tests/<part>/`. The old tree stays until the k3d cluster goes.
- Files that name our store paths are not committed on `main`, because a store path changes with every update of nixpkgs. What Flux follows is open. The recommendation is a branch for each cluster that the build service writes from `main` once every program in it is in the cache.

**What must be true before a commit**
- A program is built, uploaded to the cache, pinned there, and checked to be downloadable before the commit that names it reaches the branch. Otherwise the update fails, and the cache deletes unpinned programs after 30 days.

**How a program is replaced**
- Each Deployment has a readiness probe, sets `maxUnavailable: 0`, and lets the old copy wait five seconds before it ends (`lifecycle.preStop.sleep`).
- Reason: Kubernetes ends the old copy and redirects its traffic at the same time, and the redirection takes longer. In ten moves between two machines, 176 requests were lost without the wait and none with it.

**Who may change a cluster**
- Whoever can push to the branch can change the cluster. Before the first real cluster runs, its commits are signed and Flux refuses a branch whose newest commit is not signed by a key we listed (`GitRepository` `spec.verify`, which takes PGP and SSH keys). The tests do not show this: they serve Git over plain http, inside the test, without signatures.

**Four runtime tests**, on NixOS virtual machines without internet, show the following: `cluster-from-git` steps 1 to 5 on k3s's own network, `cluster-from-git-cilium` step 6, `cluster-from-git-stream` step 7, and `cluster-local` step 8.
1. Flux runs first, from the server's own files, and applies the first commit.
2. A program from the cache runs on a machine that did not hold it.
3. A commit moves it to a new version on another machine.
4. A commit that names a missing path leaves the old version answering.
5. A Secret encrypted with sops in the branch is decrypted in the cluster, with a throwaway age key made during the test.
6. With Cilium as the network, a policy refuses a pod and, after a commit, allows it.
7. Also with Cilium, a commit replaces a program that holds event streams open (server-sent events). A client that names the last event it saw when it connects again, as a browser does, misses none; one that does not loses some. The clients are a small program of the test, not a browser.

8. The equivalent of the whole k3d cluster runs from Git through Flux: Cilium with a Gateway, cert-manager, step-ca, certificates and a route. The k3d cluster's Chainsaw assertions pass there, and a machine outside the cluster gets a page over HTTPS.

All eight steps passed on pyrite on 24 December 2026. Not shown: a machine's restart, and the renewal of a certificate.

**How a healthy cluster is recognised**
- Chainsaw files state what a healthy cluster is, and the same files run against the virtual cluster and every real one. A runtime test's script keeps only what changes the cluster, and watches what happens. It also demands the number of Chainsaw tests that passed, because Chainsaw succeeds when it finds none.

**Both processors**
- The runtime tests exist for x86_64-linux and aarch64-linux from one source. pyrite runs the first with KVM. The second can be run by hand with a Mac as the host; so far those variants only evaluate.

**Unchanged**: the `local-k3d` cluster, its ArgoCD and its workflow.

## Capabilities

### New Capabilities
- `cluster-from-git` (stratum: interface): what every new cluster of ours does: Flux at boot, a Git branch whose commits are signed before the first real cluster, one directory in `modules/clusters/`, fixed store paths, images by digest, programs in the cache before their commit, and the replacement of a program without lost requests. Trust boundary: Flux, nixkube, k3s and the cache are other people's software, whose documented behaviour is relied on; a machine that fails suddenly is not covered.
- `k3s-platform-vm-regulator` (stratum: interface): what the runtime tests must show, in the steps above, how Chainsaw files state a cluster's health, and what they must not be cited for.
- `k3s-manifest-purity-regulator` (stratum: interface): what is checked about a cluster's files before they merge, without starting a machine.
- `k3s-substrate-vm-regulator` (stratum: interface): tests of the repository's own k3s module, `flake.modules.nixos.k3s-server`, which no machine and no test imports today.
- `k3s-integration-ci-execution` (stratum: interface): where these tests run, and on which processors. Trust boundary: a pull request evaluates a runtime test and does not run it, so a green pull request is no evidence that the test passes.

### Modified Capabilities
- `world-assumptions` (stratum: world): what is assumed of the Nix sandbox, of Gateways, of Kubernetes when it replaces a pod, of Flux's signature check, of k3s's manifests directory and of the cache's cleanup; and the words used for clusters.

## Impact

- Code: two clusters, `modules/clusters/from-git/` and `modules/clusters/local/`, with their four runtime tests; the parts and their Chainsaw tests in `modules/kubernetes/`; a NixOS module that lays in Flux; checks under `modules/checks/`; nixkube's manifest and image list as generated files that name the nixkube commit they come from, with the command that regenerates them; and three corrections to the k3s module: a containerd block without effect, a firewall port that does not fit our Cilium settings, and server options that it passes to agents.
- Build service: nixbot today does not stop when an upload to the cache fails; the steps before a commit need that.
- Records: ADR-007 to ADR-010 and the cryolite charter, under `docs/notes/development/kubernetes/`, still describe the earlier plan in places, and so does the change `capi-hetzner-cluster`, which depends on this one. Both are corrected before work on `capi-hetzner-cluster` starts.
- Not decided here: where the first real cluster runs, and whose signatures it accepts, what Flux follows, and whether a cluster's encrypted secrets may one day lie beside it. Nothing in this change rents a machine.
