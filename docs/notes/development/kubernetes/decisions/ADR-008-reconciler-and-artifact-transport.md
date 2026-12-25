# ADR-008: Reconciler and artifact transport

## Status

Proposed (2026-09-04; revision 2 the same day, narrowing every decision to the sibling cluster `cryolite`; charter v1 fold the same day, fixing the in-guest registry implementation in D8.6).
The programme-level view that places this record among ADR-007, ADR-009, and ADR-010 is `../cryolite-charter.md`.
Design only; no flake input, production module, or workflow changes land with this record.
Implemented by stages S0 and S2 of `openspec/changes/k3s-nixos-vm-tests/`; the `apps.k8s.oci-push` effect first runs in S4 of `openspec/changes/capi-hetzner-cluster/`.
Superseded in part (24 December 2026): those stages and `oci-push` are no longer planned; see below.

Scope after revision 2 (ADR-007 D7.15, recorded here as D8.15): every decision below governs `kubernetes/clusters/cryolite` and nothing else.
`local` and `local-k3d` are frozen prototypes that keep ArgoCD, nixidy, the `local-k3d-ci` environment, sops-secrets-operator, and ADR-006's manifest repository; ArgoCD and Flux coexist in the repository, one per cluster.
Revision 1 of this record reversed ADR-006 and retired ArgoCD, nixidy, and sops-secrets-operator for the fleet; those global retirements are Future Work for a later, separately authorized feedback change, and the decisions that carried them (D8.1, D8.9, D8.10) are retained below with their revision-2 status.
ADR-006 is not reversed by this revision.

### Superseded in part, 24 December 2026

On 24 December 2026 the repository owner agreed that every new cluster starts from Git: its machines run NixOS and k3s, NixOS installs Flux at boot, Flux follows a Git branch, our programs run from fixed Nix store paths through nixkube, and we build no container images.
He also agreed that commits are signed before the first real cluster.
The repository owner names the keys that are listed then.
The OpenSpec change `openspec/changes/k3s-nixos-vm-tests/` works this out and is the source of the replacements named below.
Where the first real cluster runs, and whether it is the one on Hetzner planned here, is not decided.

| Decided in September 2026 | Replaced by |
|---|---|
| an OCI artifact pinned by digest and signed with cosign (D8.3 to D8.7, D8.14) | a Git branch that Flux follows through a `GitRepository`; on a real cluster `spec.verify` requires a signed newest commit |
| nix-snapshotter and nix2container images for our programs (D8.5, D8.8) | nixkube with fixed store paths; no images of ours; nix-snapshotter is the fallback |
| a provenance report (D8.12) and a digest check after a push (D8.7) | before a commit, a program is built, uploaded, pinned and checked in our cache |

A decision or table row that this has overtaken carries a notice "Superseded (24 December 2026)" or "Superseded in part"; its text is kept as it was decided. A notice at the head of a section holds for the whole section. What carries no notice stands.

## Context

ADR-007 re-expresses the k3d `test-cluster` workflow as NixOS VM tests and pure checks.
Doing so exposed that the reconciler and the transport of desired state were the k3d workflow's least hermetic parts: ArgoCD read a git repository mounted from the Docker host, nixidy rendered it, secrets arrived through `SOPS_AGE_KEY` from GitHub Secrets, and the private manifest repository of ADR-006 existed to keep Helm-generated Secrets out of the public tree.
None of those pieces can be expressed as a store path with a known digest, so none of them can be regulated by a `checks.<system>.<name>` leaf without a network.

Superseded in part (24 December 2026): in the next paragraph, the cosign key, the OCI parts of the module tree and the registry pushes. The keys used now are the age key and the public keys that sign commits.

This record fixes how desired state reaches `cryolite`, which reconciler applies it, how images and configuration are packaged, and where the only effects (registry pushes) live.
The node-management and networking half of the design is ADR-009; the identity material this record consumes (the SOPS age key, the cosign key) is T0 cluster identity as defined in ADR-010.
The module tree that places these pieces is ADR-007 D7.17: `modules/kubernetes/artifacts.nix` (`k8s-manifests-cryolite`, `k8s-oci-cryolite`), `modules/kubernetes/oci-lib.nix` (`mkOciLayout`, `mkNixSnapshotterImage`, `readDigest`), `modules/kubernetes/flux/{install,root}.nix`, `modules/nixos/k3s-flux.nix`, `kubernetes/modules/flux/`, and `modules/apps/k8s/{oci-push,cosign-sign}`.

Paths under `~/ghq/` refer to the reference trees listed in ADR-007's appendix at the revisions recorded there.
Claims read in source are stated as facts; claims that were not executed are marked as inferred and listed in the open-risk table.

## Findings

### F8.1: Flux can be installed offline from Nixpkgs, and can pin an OCI artifact by digest

Nixpkgs' `fluxcd` package (2.9.3) fetches the release `manifests.tar.gz` as a fixed-output `fetchzip` and copies it into the build (`~/ghq/github.com/NixOS/nixpkgs/pkgs/by-name/fl/fluxcd/package.nix:12`, `15-19`, `36`), so `flux install --export` runs with no network and its output is a function of the package revision.
The source-controller's `OCIRepository` accepts `.spec.ref.digest`, which selects an immutable artifact and takes precedence over `.spec.ref.tag` and `.spec.ref.semver` (`~/ghq/github.com/fluxcd/source-controller/docs/spec/v1/ocirepositories.md:495-504`).
`.spec.verify` enables Cosign or Notation signature verification, keyed through a Secret holding public keys or keyless through an OIDC identity match (`ocirepositories.md:548-549`, `563`).
Note (24 December 2026): these facts about `OCIRepository` still hold and are no longer used. A `GitRepository` verifies the newest commit of a branch with PGP or SSH keys.

### F8.2: two artifact kinds, two consumers

The rendered Kubernetes tree is one artifact kind: a set of manifests Flux applies.
Container images are another: filesystems containerd unpacks.
A tool that serves one need not serve the other.
nix-snapshotter's `buildImage` writes the image and its manifest to the store and produces a reference of the form `nix:0<store path>` that only a node running the `nix` snapshotter can resolve (`~/ghq/github.com/pdtpartners/nix-snapshotter/package.nix:31-38`, `76`); it exposes `copyToRegistry` and `copyToContainerd` passthrus (`85-86`, `101`, `117`).
nix2container describes layers as JSON of store paths with precomputed digests and streams tarballs at push time, exposing `copyToRegistry`, `copyToDockerDaemon`, `copyToPodman`, and `copyTo` (`~/ghq/github.com/nlewo/nix2container/default.nix:73-88`); it targets any OCI runtime.
nixpod's `modules/containers/build-image.nix` declares explicit layers ordered by change frequency and `manifest-builder.nix` pushes per-architecture images with Skopeo and appends them into an index with Crane (`~/ghq/github.com/cameronraysmith/nixpod/modules/containers/`).

### F8.3: k3s preloads images from a directory, so a store path is a legitimate image source

`services.k3s.images` links each image into `/var/lib/rancher/k3s/agent/images` before the unit starts (`~/ghq/github.com/NixOS/nixpkgs/nixos/modules/services/cluster/rancher/default.nix:648-667`, `854`).
The VM leaf never needs a registry for images; it needs one only for the Flux configuration artifact, because `OCIRepository` has no file-URL source type.
Superseded (24 December 2026): no registry is needed, because Git is served inside the test and nothing uses an `OCIRepository`.

### F8.4: Timoni renders offline but reconciles online

`timoni build INSTANCE ./module --values v.cue --output yaml` renders a module with no cluster (`~/ghq/github.com/stefanprodan/timoni/cmd/timoni/build.go`).
Its runtime features — instance inventory Secrets, `timoni apply`, bundle runtime values read from the cluster, and the `flux-aio` distribution (`~/ghq/github.com/stefanprodan/timoni/skills/timoni/SKILL.md`) — form a second reconciler beside Flux.
The value Timoni adds over a Nix module is a typed schema for authors writing CUE; the repository's configuration is already typed by the NixOS module system through easykubenix.

### F8.5: the k3d envelope's image references are not all pinned

The rendered `local-k3d-ci` tree contains `alpine/curl:latest` (ADR-007 Q4).
Nothing in the current check set rejects a floating tag; the property is regulated by review alone.

## Decisions

### D8.1: Flux is the reconciler of `cryolite` [narrowed, rev 2]

Superseded in part (24 December 2026): the reasons that rest on digest-pinned OCI sources. Flux stays the reconciler, because it installs offline, follows a branch from the first minute and verifies commit signatures. The runtime tests assert the applied commit, and the Chainsaw files assert that Flux and the other parts are healthy.

Flux (source-controller, kustomize-controller, notification-controller) is the reconciler of `cryolite`.
The reasons are the three F8.1 properties: offline install from a Nixpkgs package, digest-pinned OCI sources, and signature verification with a key that can live in the node closure.
ArgoCD has no equivalent of `.spec.ref.digest` for a git source and would require an ADR-006-style repository for `cryolite`.
The `cryolite` Chainsaw suite asserts `Kustomization` readiness and `status.lastAppliedRevision` equality with the pinned digest where the `local-k3d` suite asserts ArgoCD sync.
Revision 1 wrote "replaces ArgoCD" for the fleet; ArgoCD continues to reconcile `local-k3d`, and its replacement there is Future Work (D8.15).

### D8.2: Flux is installed by the Flux Operator from one `FluxInstance`, three controllers, images preloaded

Superseded in part (24 December 2026): the reason for leaving out image automation. The choice stands; a commit names each version.
Superseded in part (25 December 2026): the installation. Until then a derivation captured `flux install --export` and no operator ran. The repository owner asked for the Flux Operator to be installed first and to install Flux; the text below is what holds now, tried in `cluster-local`.

The server's files hold the Flux Operator, one `FluxInstance` named `flux`, and our own `GitRepository` and first `Kustomization` (`modules/kubernetes/flux.nix`).
The operator installs source-controller, kustomize-controller and notification-controller from it, at the version that the `FluxInstance` names exactly, and puts them back once an hour or when asked.
No helm-controller (charts are rendered in a build) and no image-reflector or image-automation controllers (a commit names each version).

- **Its program is the released image**, pinned by digest and preloaded like Flux's own images. A store path mounted from the node was the alternative and was not taken: in a pod the operator refuses to install Flux unless `/etc/os-release` names the distroless image and `/data` holds Flux's manifests, so it would need a copy of the image's surroundings, and the node's store as a second way for a program into a pod.
- **It fetches nothing.** The manifests are in its image, because `distribution.artifact` is not set; that also leaves nothing for automatic upgrades to follow. The operator names Flux's images by tag and digest, and a preloaded image has only its tag, so a node would ask the registry. Patches in the `FluxInstance` name them by tag. The build compares the pinned tags and digests with those that the operator's release lists for that version of Flux, and fails when they differ.
- **What it makes is judged before it merges.** `modules/clusters/judge-objects.sh` runs the operator's program, built from the same release, against the API server that judges the cluster's files. The operator's command `build instance` was not used: it only takes manifests from a registry, and it prints images without the digests that the operator itself adds, so it would have hidden that a node goes to the registry.
- **It is an administrator of the cluster**, as kustomize-controller already is, through the role `cluster-admin`. What it adds is a second program with that right, and a way to use it: whoever may write a `FluxInstance` or a `ResourceSet` has the operator create anything. Upstream's roles that hand `ResourceSet`s to everyone with the role `edit` are therefore left out, and only administrators may write either.
- **Smaller rights were tried and are not smaller in effect.** All four forms ran against an API server without nodes, the third also in a running `cluster-local`.
  - Rights on what it writes, and on roles and bindings without `bind` and `escalate`: the installation fails. Kubernetes refuses the first of Flux's roles, because nobody may grant a right that he does not hold.
  - The same with `bind` and `escalate`: it works, and the operator may then bind itself to `cluster-admin`, which is the same right by one more step.
  - No right on roles at all, with Flux's three roles and two bindings laid in by us and taken out of the `FluxInstance` by patches: it installs Flux and puts it back. It can no longer give rights or write into other namespaces itself. But it has to write Deployments in `flux-system`, and one that runs under the account kustomize-controller is an administrator again; and it does not start unless it may list every Secret and ConfigMap of the cluster, which it does for `ResourceSet`s and cannot be told to leave.
  - Full rights only during the installation: Flux runs on, and the operator does nothing any more, also not at the next version, while the `FluxInstance` goes on saying `Ready`, because the operator may not write its status either. That is an operator that is switched off, and `replicas: 0` does the same where everyone can see it.

  The third form would only keep a mistake in a `ResourceSet` or in the operator from reaching other namespaces directly. It would cost a copy of Flux's roles that has to follow each version, and a list of rights that has to follow each version of the operator. We keep `cluster-admin`; what protects the cluster is who may write the operator's objects and the namespace `flux-system`.
- **What it costs.** Before, nothing in the cluster but a person could remove Flux; now the operator can remove what it installed. A change made by hand in Flux's own objects lives for an hour at most, so a repair of Flux in an emergency begins with disabling the `FluxInstance`.
- **The source stays our own object** and is not the `FluxInstance`'s `sync`, which was tried and starts as fast. `sync` has no field for `spec.verify`, for the retry interval or for the interval of the `Kustomization`; each would be a patch, and a patch whose target does not match is ignored without a word. A signature check must not get lost that way.
- **Deleting the `FluxInstance` removes Flux**, its definitions and with them the source and every unit. What the units hold keeps running and follows nothing. A `ValidatingAdmissionPolicy` refuses the deletion, which guards against the accident and nothing else: a `kubectl delete`, or k3s when its file is still there and no longer holds the object. (A file that is renamed deletes nothing: k3s applies it under its new name.) Disabling the `FluxInstance` first is the intended way; then only that object goes. The guard does not stop somebody who deletes the definition of the kind `FluxInstance`, or who deletes the policy or its binding, which every administrator can, the operator's own account included. A restart of k3s then lays in again what its files hold.
- **Deleting the namespace `flux-system` is not guarded**, and the policy makes nothing better there. The operator and Flux's controllers are gone within a minute, the `FluxInstance` is held by the policy and the source and the units by their finalizers, which nobody is left to remove, and the namespace stays `Terminating`; so long as it does, k3s cannot lay anything in again. The other workloads go on running. Disabling the `FluxInstance` then does not free it. What does: take the finalizers off the `FluxInstance`, the units and the source by hand (`kubectl patch … --type=merge -p '{"metadata":{"finalizers":null}}'`), wait until the namespace is gone, and restart k3s; every unit was ready again afterwards.
- **Without the operator** Flux goes on applying commits; only nobody puts Flux itself back.
- **The page stays a program of its own** (`modules/kubernetes/flux-page.nix`) with a read-only account. The operator's own web server answers without a sign-in with the operator's rights: it shows every ConfigMap, and of a Secret it hides `data` but not the annotation in which k3s keeps what it applied, the first 64 characters of each value among it. The page in the image also makes the visitor's browser report to fluxoperator.dev, which `pkgs.flux-web-ui` does not. Both can only be had apart from the image.

The license, as we read it and without a decision taken on it: the operator is under the AGPL-3.0, and Flux itself is not.
Section 2 lets anyone run the unmodified program without conditions, and pinning, configuring or patching what it installs does not modify the program in the sense of section 0.
Section 13 speaks of modified versions that people use over a network; we run the released image, and the page is built from the released source as it is.
Section 5 concerns conveying a modified version, which we do not have; that the operator stands beside other programs in a cluster or on a disk makes an aggregate and does not extend its license to them.
Section 6 applies once a copy is conveyed, that is, once someone else can receive it, which running it on machines of our own is not. A public binary cache that serves the image or `pkgs.flux-web-ui` conveys it, and then has to say next to it where the source is; both are exact releases whose source is public, and the package names its page and version. A cluster handed to somebody else conveys it as well.
A change to the operator's source would alter this reading.

### D8.3: bootstrap from `services.k3s.manifests`; the root `OCIRepository` carries a digest

Superseded in part (24 December 2026): the server's files hold Flux, one `GitRepository` and the first `Kustomization`. They name a branch, not a digest, so a change of configuration is a commit and rolls no node. The install through `services.k3s.manifests` stands.

Superseded in part (25 December 2026): the install manifest is the Flux Operator with a `FluxInstance` (D8.2).

Flux's install manifest and the CRDs it needs are placed in the node closure through `services.k3s.manifests`, which k3s applies from `/var/lib/rancher/k3s/server/manifests` at start (`rancher/default.nix:533`).
The root `OCIRepository` and root `Kustomization` are also rendered in Nix.
`OCIRepository.spec.ref.digest` is the digest of the OCI layout built in the sandbox (D8.5), so the node closure names the exact configuration the cluster will converge on.
Where the root object lives differs by target: in VM leaves it is baked into the same `services.k3s.manifests` (one hash, the VM is rebuilt anyway); on CAPI-managed nodes it is delivered per cluster through `KThreesConfig.spec.files` (ADR-009 D9.7), and the hash chain of ADR-007 D7.17 (`clusters/cryolite` → `k8s-manifests-cryolite` → `k8s-oci-cryolite` digest → `k3s-flux.nix` → node closure) means a configuration change is a flake bump and rolls nodes; accepting that was ambiguity 1 of the first revision.

### D8.4: the artifact is hosted on GHCR; the tag is the flake revision; consumers use the digest

Superseded (24 December 2026): the configuration is a Git branch; no artifact is pushed and no `OCIRepository` is rendered. A check requires `spec.verify` on a real cluster.

The configuration artifact is pushed to `ghcr.io/<owner>/<repo>/<cluster>` tagged with the flake revision.
Tags are aliases for humans and CI logs only.
Every consumer — Flux `OCIRepository`, `services.k3s.images`, `KThreesConfig` files, CAPH `imageName` (ADR-009 D9.6) — refers by digest or by a Nix store path.
A T1 leaf rejects any `OCIRepository` whose `spec.ref` lacks `digest`.

### D8.5: three artifact producers, split by consumer

Superseded (24 December 2026): we build no images. Our programs run from fixed store paths through nixkube, and nix-snapshotter is the fallback. The rule about pinning in niks3 stands for every store path that a branch names, before the commit and for as long as the branch names it.

- Nix-native workload images run only on nodes with the `nix` snapshotter (ADR-007 D7.1): `nix-snapshotter.buildImage`, referenced as `nix:0<store path>`. No push; the store path is the transport.
- Portable images that must run on non-nix-snapshotter nodes or be public: nix2container, pushed with `copyToRegistry`.
- Flux configuration artifacts: a Nix derivation that writes an OCI image layout (`oci-layout`, `index.json`, `blobs/sha256/`) from the rendered easykubenix tree using `oras` or `crane` on store inputs. The manifest digest is a file in the derivation output and is therefore known inside the sandbox before any push.

`dockerTools.buildLayeredImage` is the baseline for anything that fits none of the three; it is not forbidden, but every new image names which of the three consumers it serves.

Every `nix:0` image that a `cryolite` manifest references is pinned in niks3 through `POST /api/pins/{name}` (Mic92/niks3 `server/server.go:684-686` at `2bbb03e`).
nix-snapshotter realises the store path from the binary cache when a node pulls the image, and niks3 drops a closure 30 days after its last reference (`gc.olderThan` defaults to `720h`, `nix/nixosModules/niks3.nix:679-681` at the same revision), so an unpinned image can disappear while a manifest still runs it.

### D8.6: VM leaves seed an in-guest registry from the OCI layout, offline

Superseded (24 December 2026): the runtime tests serve Git over plain http and a Nix cache inside the test, and have no registry.

The `vm-k3s-platform` leaf runs a registry service in the guest, loads the OCI layout from the store into it with `crane push --index` or `oras cp` against `localhost`, and points the root `OCIRepository` at `oci://localhost:<port>/<name>` with the same digest the derivation reported.
The pattern is nix-snapshotter's push-and-pull test (`~/ghq/github.com/pdtpartners/nix-snapshotter/modules/nixos/tests/push-n-pull.nix`).
Images do not pass through the registry; they are preloaded (F8.3).
Nothing in `checks` opens a network connection outside the VM.

The registry is the NixOS module `services.dockerRegistry` (`nixos/modules/services/misc/docker-registry.nix` in the pinned nixpkgs, `044bfe75`), whose `package` option defaults to `pkgs.distribution` (CNCF Distribution 3.1.1); the older attribute name `pkgs.docker-distribution` is a throwing alias in that revision, so no artifact may name it.
The module exists only in the S2 guest: `cryolite` on Hetzner pulls the artifact from GHCR (D8.4) or from whatever registry `openspec/changes/capi-hetzner-cluster/` selects, and no production node closure carries a registry service.
This resolves the parent change's open question A4 (design.md) and ADR-007's B2.

### D8.7: publishing is an `apps` effect that asserts digest equality

Superseded (24 December 2026): nothing is pushed to a registry. Before a commit reaches the branch, its program is built, uploaded and pinned, and the cache is asked for every path of the closure; a failure keeps the commit off the branch.

`nix run .#apps.<system>.k8s.oci-push` (the tree of ADR-007 D7.17; revision 1 called it `push-cluster-artifact`) pushes the OCI layout to GHCR and then reads back the digest of the pushed manifest.
The effect fails if the registry's digest differs from the digest recorded in the derivation.
This is the only place the configuration artifact touches a network, and it never runs under `nix flake check`; it is written in S0 and first run against GHCR in S4.
The same shape applies to `copyToRegistry` for portable images.

### D8.8: nixpod layering is carried over; a multi-architecture index only when arm64 is real

Superseded (24 December 2026): we publish no images.

Portable images use nixpod's explicit layer ordering by change frequency.
The Crane `index append` step is adopted only when a second architecture is actually targeted (Hetzner arm64 CAX instances); until then every push is single-architecture and the manifest digest, not an index digest, is what consumers pin.

### D8.9: Flux SOPS decryption with a per-cluster age key [narrowed, rev 2]

Superseded in part (24 December 2026): the Secrets are in the branch, not in an artifact, and the runtime test makes its age key while it runs. Decryption by Flux with an age key for each cluster stands.

The kustomize-controller decrypts SOPS-encrypted Secrets inside the artifact using `spec.decryption.provider: sops` with a `flux-system/sops-age` Secret.
The per-cluster age key is T0 cluster identity (ADR-010 D10.1): generated once by a Clan vars generator and sops-encrypted in the repository under `secrets/clusters/cryolite/`.
On CAPI-managed nodes it reaches a server node at first boot through `KThreesConfig.spec.files[].contentFrom.secret` (ADR-010 D10.4), and the server drops the `flux-system/sops-age` Secret manifest into `/var/lib/rancher/k3s/server/manifests/`; the node closure never contains the private key, so the snapshot is secret-free.
Revision 1 delivered the key by sops-nix and mirrored it at activation; that path is what `vm-k3s-platform` still exercises with a committed test-only age keypair in place of the Clan generator (ADR-007 Q5), and it is retained as the VM-leaf shape only.
sops-secrets-operator is not deployed in `cryolite`; revision 1's clause "deleted together with its Chainsaw assertion" referred to `local-k3d`, where the operator stays, and that retirement is Future Work (D8.15).

### D8.10: `cryolite` needs no private manifest repository; the reversal of ADR-006 is Future Work [Superseded in its global form by D-a (rev 2, D8.15)]

Superseded in part (24 December 2026): the Secrets are encrypted in the branch, not in an artifact. That `cryolite` needs no private manifest repository stands.

ADR-006 introduced a private manifest repository because nixidy rendered Helm-generated Secrets into the tree.
With Secrets SOPS-encrypted inside the OCI artifact and decrypted only in the cluster, the `cryolite` artifact can be public and needs no such repository.
Revision 1 concluded from this that ADR-006 is reversed and that the `file:///manifests` pattern, the `local-k3d-ci` nixidy environment, and the T1 grep for it are retired.
Rationale for superseding: those artifacts belong to the frozen `local-k3d` prototype, which this plan does not edit; ADR-006 stands for `local-k3d` until the feedback change decides its fate.

### D8.11: purity regulators, no runtime Nix

Superseded in part (24 December 2026): nixkube is used, through a committed manifest generated from one named commit, with its building and evaluating features off. Images named by a cluster are compared with the images that Nix fetches by digest; there are no `nix:0` references. The ban on `flakeRef`, `nixExpr` and `latest` stands.

Rendered manifests are checked by a T1 leaf for the absence of `flakeRef`, `nixExpr`, `:latest`, and any image reference that is neither digest-pinned nor a `nix:0` store-path reference, and for the inclusion of every rendered image reference in the preload set derived from the same tree.
nixkube is not added as a flake input and its runtime-injection mechanisms are forbidden in hermetic regulators (ADR-007 D7.1); the purity leaf is what makes that a failing check.
Manifests are rendered so that Nix string context is preserved from the image derivation to the manifest, which is what lets the preload set be derived rather than listed.

### D8.12: closure provenance report

Superseded (24 December 2026): dropped; the cache is asked for the closure before the commit instead.

A T1 derivation emits `nix path-info -r` for the rendered manifest closure together with an inventory of every image reference and its digest.
The report is a check output, not a document; a downstream comparison leaf fails when the inventory contains an entry absent from the preload set, which is the same predicate as D8.11 stated from the closure side.

### D8.13: Timoni is an ingest renderer at most

Custom charts are easykubenix modules, not Timoni modules.
If an upstream project ships a Timoni module the repository wants, it is rendered inside a derivation with `timoni build` from a digest-pinned module reference, and the output enters the easykubenix tree like a rendered Helm chart.
`timoni apply`, bundle runtime values, instance inventory, and `flux-aio` are excluded.
Timoni's idea of CRD-schema validation of rendered manifests is adopted as a KVM-free leaf (kubeconform against vendored CRD schemas), without the tool.

### D8.14: keyed cosign at push; Flux verifies with a public key from Clan vars

Superseded (24 December 2026): commits are signed, not an artifact. `GitRepository.spec.verify` with `mode: HEAD` checks the newest commit against PGP or SSH public keys. No runtime test shows this yet.

The `apps.k8s.cosign-sign` effect signs the artifact with a cosign key pair generated by a Clan vars generator; the key pair is T0 cluster identity (ADR-010 D10.1), the public half is baked into the node closure (public material may be, ADR-010 D10.4) and mirrored into a Secret referenced by `OCIRepository.spec.verify.secretRef`.
Keyless (OIDC) verification is rejected because it requires network access to Fulcio and Rekor at verification time, which the VM leaf cannot provide.
The VM leaf signs the in-guest artifact with a test-only key pair and verifies against its public half.

### D8.15: this record governs `cryolite` only; ArgoCD and Flux coexist [new, rev 2]

Superseded in part (24 December 2026): the list of what stands for `cryolite`. It is now: Flux at boot, installed by the Flux Operator (D8.2), a signed branch, nixkube with fixed store paths, and Flux SOPS with an age key. The coexistence with ArgoCD in `local-k3d` stands.

Every decision D8.1–D8.14 is scoped to `kubernetes/clusters/cryolite`.
What stands for `cryolite`: Flux from `flux install --export` with exactly source-controller, kustomize-controller, and notification-controller (D8.2); bootstrap through `services.k3s.manifests` (D8.3); the root `OCIRepository` pinned by digest (D8.3, D8.4); GHCR tagged by flake revision, consumers by digest (D8.4); nix-snapshotter images for Nix-native workloads and nix2container for portable images (D8.5); the OCI-layout derivation for Flux configuration (D8.5); in-VM registry seeding (D8.6); push as an `apps` effect asserting digest equality (D8.7); keyed cosign (D8.14); Flux SOPS with a per-cluster Clan-vars age key (D8.9); Timoni only as a digest-pinned offline ingest renderer (D8.13); no runtime `flakeRef` or `nixExpr` (D8.11).
What this record no longer claims: ArgoCD retirement, nixidy retirement, sops-secrets-operator retirement, and the reversal of ADR-006.
ArgoCD reconciles `local-k3d` from its nixidy-rendered tree; Flux reconciles `cryolite` from its easykubenix-rendered OCI artifact; `modules/nixidy.nix` and `kubernetes/nixidy/` are `[keep]` in the module tree, and the nixidy and `local-k3d` builds are outside `checks` because their evaluation needs import-from-derivation.
The global retirements and the reversal are Future Work for a later, separately authorized feedback change that migrates or retires the prototypes with the evidence `cryolite` produces.

## Requirements carried into the OpenSpec delta specs

Superseded in part (24 December 2026): the rows so marked. The requirements now stand in the delta specs of `openspec/changes/k3s-nixos-vm-tests/`.

| Code | Requirement | Regulator | Tier |
|---|---|---|---|
| R8.1 | rendered tree contains no `flakeRef`, `nixExpr`, `:latest`, or unpinned image reference | `k8s-manifest-purity` | T1 |
| R8.2 | rendered image references ⊆ preload set | `k8s-images-preloaded` | T1; superseded 24 December 2026: rendered images ⊆ images that Nix fetches by digest |
| R8.3 | closure provenance report exists and agrees with R8.2 | `k8s-closure-provenance` | T1; superseded 24 December 2026: the cache serves every path of a closure before its commit |
| R8.4 | every `OCIRepository` carries `spec.ref.digest` and `spec.verify` | `flux-sources-pinned` | T1; superseded 24 December 2026: the only source is a `GitRepository`, with `spec.verify` on a real cluster |
| R8.5 | Flux install manifest contains exactly the three controllers | `flux-install-rendered` | T1; superseded 25 December 2026: what the Flux Operator installs names only pinned images, `package-cluster-<name>-files` |
| R8.6 | OCI-layout digest equals registry digest after push | `apps.k8s.oci-push` | E; superseded 24 December 2026: dropped with the artifact |
| R8.7 | Flux converges from the in-guest registry with SOPS decryption and signature verification, on the two-guest `cryolite` core | `vm-k3s-platform` | T3; superseded 24 December 2026: `cluster-from-git`, from a Git server in the test, without signatures |
| R8.8 | the `local-k3d` rendered tree, nixidy environments, and Chainsaw suite are byte-identical before and after each `cryolite` stage | `git diff --stat` over the frozen paths in each stage PR | T1 |

## Verified versus inferred

Superseded in part (24 December 2026): the rows so marked.

| Code | Claim | Status | Discharging regulator |
|---|---|---|---|
| R8.a | `flux install --export` from `pkgs.fluxcd` needs no network | read in source (F8.1) | `flux-install-rendered` (S0); superseded 25 December 2026: no longer used; that the Flux Operator needs none was tried in `cluster-local` |
| R8.b | `OCIRepository.spec.ref.digest` selects an immutable artifact | read in docs (F8.1) | `vm-k3s-platform` (S2); superseded 24 December 2026: no longer used |
| R8.c | an OCI layout built by `oras`/`crane` in the sandbox has the same manifest digest after `crane push` | inferred; digests are content-addressed but the push tool must not re-encode the manifest | `apps.k8s.oci-push` digest-equality assertion (S4 is the first real push; S2 proves it against the in-guest registry); superseded 24 December 2026: no longer used |
| R8.d | kustomize-controller decrypts SOPS with an age key from `flux-system/sops-age` | read in Flux docs | `vm-k3s-platform` (S2); superseded 24 December 2026: for `cluster-from-git` to show, not `vm-k3s-platform` |
| R8.e | keyed cosign verification needs no network | read in docs (`ocirepositories.md:563`) | `vm-k3s-platform` (S2); superseded 24 December 2026: no longer used |
| R8.f | a `services.k3s.manifests` entry can mirror a sops-nix–delivered file into a Secret at activation | inferred from `rancher/default.nix:533` and sops-nix's activation ordering | `vm-k3s-platform` (S2) with the fixture key; superseded 24 December 2026: the key is made in the test and is not delivered by sops-nix |
| R8.g | a file written by cloud-init `write_files` into `/var/lib/rancher/k3s/server/manifests/` before `k3s.service` starts is applied by k3s like a `services.k3s.manifests` entry | inferred from `rancher/default.nix:533` (k3s reads the directory at start) | `vm-k3s-capi-bootstrap` (S3, `capi-hetzner-cluster`) |
| R8.h | `services.dockerRegistry` exists in the pinned nixpkgs and its default package is `pkgs.distribution` | read in source (`nixos/modules/services/misc/docker-registry.nix`, `pkgs/by-name/di/distribution/package.nix`, `pkgs/top-level/aliases.nix` at `044bfe75`) | `vm-k3s-platform` (S2); superseded 24 December 2026: no longer used |

## Provenance

| ADR decision | Design-review code | Note |
|---|---|---|
| D8.1 | D10 | `k8s-architecture-current-vs-nixified.md` §3, §4 D10 |
| D8.2 | D14 | `k8s-architecture-current-vs-nixified.md` D14; `oci-caph-timoni-decisions.md` F16 |
| D8.3 | D10, D22 | `k8s-architecture-current-vs-nixified.md` D10; `oci-caph-timoni-decisions.md` D22 |
| D8.4 | D12, D17 | `k8s-architecture-current-vs-nixified.md` D12; `oci-caph-timoni-decisions.md` D17 |
| D8.5 | D15 | `oci-caph-timoni-decisions.md` F12–F14, O1–O4, D15 |
| D8.6 | D12, R2 | `k8s-architecture-current-vs-nixified.md` D12; `oci-caph-timoni-decisions.md` R2 |
| D8.7 | D15, R1 | `oci-caph-timoni-decisions.md` D15, R1 |
| D8.8 | D16 | `oci-caph-timoni-decisions.md` F15, D16 |
| D8.9 | D13 | `k8s-architecture-current-vs-nixified.md` D13 |
| D8.10 | D11 | `k8s-architecture-current-vs-nixified.md` D11 |
| D8.11 | D1, D7, D8 | `k3s-nixkube-decisions.md` §1, R1, D7, D8 |
| D8.12 | D7, R5 | `k3s-nixkube-decisions.md` R5, D7 |
| D8.13 | D24, D25, D26 | `oci-caph-timoni-decisions.md` F23–F25, D24–D26 |
| D8.14 | D18 | `oci-caph-timoni-decisions.md` F17, D18 |
| D8.15 | D-a | revision-2 dispatch §D-a; narrows D8.1, D8.9, D8.10 |

## Related

Superseded in part (24 December 2026): the cosign key and `oci-push` named below no longer exist in the plan; ADR-009 takes from D8.3 the server's files.

- ADR-006: nixidy manifest distribution; stands for `local-k3d`; its reversal is Future Work (D8.10, D8.15).
- ADR-007: the VM-test and stage plan this record's decisions are placed into; D7.15 is the scope decision D8.15 records here; D7.17 is the module tree.
- ADR-009: node management; consumes D8.3 (root object delivery) and D8.4 (digest references) at the CAPI bootstrap seam.
- ADR-010: identity tiers; the SOPS age key and cosign key of D8.9 and D8.14 are T0 material and travel by `contentFrom.secret`.
- `openspec/changes/k3s-nixos-vm-tests/specs/k3s-manifest-purity-regulator/spec.md` and `specs/k3s-platform-vm-regulator/spec.md`.
- `openspec/changes/capi-hetzner-cluster/`: the S4 stage in which `apps.k8s.oci-push` first touches GHCR.
