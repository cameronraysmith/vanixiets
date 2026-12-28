# Clusters

Each directory here describes one Kubernetes cluster: its parts, its machines and its tests.
The parts themselves are in `kubernetes/`.
Paths in this file are relative to `modules/`.

## `cluster-from-git`, `cluster-from-git-cilium`, `cluster-from-git-stream` and `cluster-local`

`cluster-from-git`, a large test on Pyrite (`kvm`), boots three NixOS VMs with k3s, one server and two agents, 5 GB of memory together, and lets Flux take everything after itself from a Git branch.
What it establishes, and what only stands in for a real cluster: the header of `modules/clusters/from-git/tests/default.nix`; what it is cited for: `openspec/changes/k3s-nixos-vm-tests`.
Its script ran 536.70 s on Pyrite on 2026-12-24.

`cluster-from-git-cilium`, also large, is the same cluster with Cilium in the place of k3s's own network and of kube-proxy; commits add and change a network policy that refuses one of two clients.
It does not repeat the change of version or the missing path.
Its server has 3 GB of memory instead of 2, so its VMs take 6 GB together.
Its script ran 524.70 s and 524.39 s on Pyrite on 2026-12-24.

`cluster-from-git-stream`, also large, is the cluster with Cilium again, with a program that holds streams of server-sent events open.
A commit replaces the program's pod.
A client that names the last event it saw when it connects again misses none, while one that does not loses some.
The event log is a file on the server node, in the place of a database that both pods can read; the test's other limits: the header of `modules/clusters/from-git/tests/stream.nix`.
Its script ran 529.98 s on Pyrite on 2026-12-24.

`cluster-local`, also large, is another cluster, `modules/clusters/local/`: a server and one agent with Cilium, the Gateway API, cert-manager, step-ca and, behind a gateway, GreptimeDB and a page that shows what Flux reconciles, everything after the network and Flux from Git.
Every part passes its Chainsaw test.
A third machine that is no node gets both pages over HTTPS, checked against the root certificate, and gets no Secret, ConfigMap, log or action from Flux's page.
The Flux Operator puts back a flag taken from Flux, and its FluxInstance cannot be deleted.
Then a commit updates GreptimeDB on the one agent.
The test's stand-ins: the header of `modules/clusters/local/tests/default.nix`.
Its script ran 511.13 s on Pyrite on 2026-12-24, before Flux's page was added.

Flux's page, `https://flux.<domain>/` (`modules/kubernetes/flux-page.nix`), has no sign-in: whoever reaches the gateway sees Flux's objects, the nodes and the specifications of pods and workloads, though no content of a Secret or ConfigMap.
A cluster whose gateway others reach needs a sign-in in front of the page first.

In every cluster k3s installs the Flux Operator, and the operator installs Flux from one FluxInstance (`modules/kubernetes/flux.nix`).
Why so, and what the operator may do: `docs/notes/development/kubernetes/decisions/ADR-008-reconciler-and-artifact-transport.md`, D8.2.
To remove a cluster's FluxInstance and keep its Flux, first run `kubectl annotate fluxinstance -n flux-system flux fluxcd.controlplane.io/reconcile=disabled`; without that the cluster refuses.

Give no controller or person `list` on Secrets "for the names only": it shows the contents.
Even a tool that hides `data` shows the annotation `objectset.rio.cattle.io/applied`, in which k3s keeps the first 64 characters of every value of a Secret from its own files.
`sops-age` is one such Secret.

To move Flux, change `version` in `modules/kubernetes/flux.nix` and the tags and digests of its three images in `modules/kubernetes/images.json`, which `config/data/flux-images/v<version>/upstream-alpine.yaml` of the operator's source lists.
A version that the operator's release does not hold needs a newer operator first: its image in the same file and `nix run .#realize-pin -- flux-web-ui <version>`, both at the same version.
Take `hashes` out of every image changed, and `nix run .#regenerate-nixkube` fills them in again.
The build fails when the images, the versions or the operator's release do not match.
A running cluster gets the change with its nodes' configuration, the agents before the server, because the image has to be there first; the operator then replaces Flux's controllers one by one.
It refuses to go back to a lower minor version.

`checks.x86_64-linux.package-cluster-<name>-files` renders every manifest of a cluster on the gate, those of its repository and those that k3s applies itself.
It fails unless the API server of the cluster's own k3s, started in the build without a node, accepts each object as a dry run (`modules/clusters/judge-objects.sh`).
The Flux Operator runs there too and makes what it would make in the cluster.
The images of what it makes have to be pinned ones, and each patch of the FluxInstance has to have taken effect there.
The check does not see the operator's health checks, its later corrections or what Flux's controllers do.

The cluster's other objects are judged one by one.
The check refuses:
- unknown fields, wrong types, and kinds and namespaces that nothing in the cluster creates;
- selectors that miss their labels, and mounts of undeclared volumes;
- a Service whose port no container behind it declares, unless the workload behind it declares no port at all and the Service gives a number, as GreptimeDB's does;
- an object that appears twice in one unit;
- a file that ends in neither `.yaml` nor `.yml`, which nothing would judge.

The check does not see a cluster's encrypted Secrets, which are not in the package, nor whether an object names a Secret or a ConfigMap that exists; whether the parts work together only the runtime tests show.

What healthy means for a part is written as a Chainsaw test in `modules/kubernetes/tests/<part>/`; the runtime tests run them, and `chainsaw test modules/kubernetes/tests` runs the same against the cluster of the current kubeconfig, which it only reads.

All four cluster tests also exist as `vmTests.aarch64-darwin.<name>`, whose machines are aarch64-linux and whose driver runs QEMU on the Mac; building one needs an aarch64-linux builder.
`cluster-local` ran 252.08 s and 236.97 s there on 2026-12-24, on a Mac with 18 cores and little else running; no check on the gate evaluates them.
How to run them at a desk: §Clusters on the computer one sits at.

To move nixkube, run `nix run .#regenerate-nixkube -- <commit>`, which writes `nixkube.yaml` and nixkube's entries in `modules/kubernetes/images.json`, each with one hash per processor; without a commit it writes them again from the one they came from.
No check and no test compares them with nixkube's source: only a run of that command without a commit that changes neither file shows that they are what the commit gives.
A pull request that moves nixkube names the log of such a run.

## Clusters on the computer one sits at

`just cluster test <name>` runs `cluster-<name>` for this computer, `aarch64-darwin` on a Mac and `x86_64-linux` on Linux with `kvm`, where it waits for the build lock if the host has one. `<name>` is `local`, `from-git`, `from-git-cilium` or `from-git-stream`. It shows the cases as they pass, keeps the whole output under `logs/cluster/`, and runs a test that has passed with the same inputs only when given `--again`.
On a Mac the driver runs with the priority of an ordinary program instead of nix-daemon's Background class. With every core of an 18-core Mac kept busy by ordinary programs on 2026-12-24, `cluster-local` reached its 900 s limit before Flux had started without this, and passed in 458 s with it.

`just cluster up <name>` starts the same machines and leaves them running until Ctrl-C, which removes them and all they stored. It prints a kubeconfig, an ssh command for a shell on the server and, for `local`, the pages' addresses, such as `https://greptimedb.127.0.0.1.sslip.io:8443/dashboard/`, which any browser on that computer opens. sslip.io answers with the address in the name, 127.0.0.1, whose port 8443 leads to the gateway; the port is open to that computer only. A browser warns about the certificate, because the cluster makes its own root at each start.
What `up` changes in the machines stands under the test's `interactive` options (`modules/clusters/visit.nix`, `modules/clusters/local/tests/default.nix`), so the test itself stays as it is.
