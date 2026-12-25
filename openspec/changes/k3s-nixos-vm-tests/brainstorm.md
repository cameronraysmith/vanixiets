<!--
Decision log of this change. The interactive brainstorming dialogue was not run: the first
version (4 September 2026) was written from a brief and two design reviews, and this version
from a trial and the repository owner's agreement of 24 December 2026.
The reasoning of the September plan is kept in ADR-007 to ADR-010 under
docs/notes/development/kubernetes/decisions/, not here.
-->

# Background

In September 2026 this change planned tests for a cluster whose files travel as a signed OCI artifact, named by digest in the node, and whose programs run through a containerd plugin.
None of it was built.
On 23 December 2026 the repository owner asked that a cluster be run from Git from the beginning, as the local k3d cluster hands itself to ArgoCD at once, and asked for a CSI plugin that brings programs from the Nix store into containers.
A trial the same evening ran one server and two agents with NixOS and k3s, Flux as the only thing installed at boot, and nixkube and a database from a Git branch.
On 24 December 2026 at 01:52 he agreed to that way of starting for every new cluster.

# Questions and answers

## Q1: what is installed before Git takes over?

Agreed: Flux, by NixOS, while the machine boots.
The trial needed nothing else.
A real cluster also needs its network and the key that decrypts its secrets before Flux can work; the trial left both out.

## Q2: a Git branch or an OCI artifact?

Agreed: a branch.
An artifact pinned by digest in the node makes every change of configuration a change of the machine.
A branch makes it one commit.
What is given up is the digest in the node: the branch decides what runs, so commits must be signed.

## Q3: how do our programs reach a container?

Agreed: nixkube, with fixed store paths only.
Against it: one person writes most of it, it has full administrator rights on every machine, and the trial had to change two small things in it.
The alternative, nix-snapshotter, needs an image description for each program; it stays as the fallback.
nixkube can also build and evaluate in the cluster; that is not used, because what runs would then no longer be fixed by the commit.

## Q4: do we build images?

Agreed: no.
Kubernetes, Flux, nixkube and the network still come as images made by others, fetched by Nix by digest.

## Q5: what happens when a commit names a program that the cache does not have?

Tried: the update fails, and the old version keeps answering, because Kubernetes starts the new copy before it stops the old one.
So the program must be in the cache, pinned and checked there before the commit.

## Q6: are requests lost while a program is replaced?

Tried separately, with k3s's own network and without Flux or nixkube: 176 lost requests in ten moves, none in ten moves when the old copy waits five seconds before it ends.
Not covered: a machine that fails suddenly, long-lived connections, and Cilium.

## Q7: who may change a cluster?

Whoever can push to the branch.
Agreed: signatures are switched on for the first real cluster, and the owner is asked then whose count.
Flux's documentation describes the check; it was not tried.

## Q8: what must the lasting test show?

Agreed: the trial becomes a lasting, automatic test.
What it shows step by step is our choice, not his: Flux first; a program on a machine that lacked it; a new version by commit on another machine; a missing path that leaves the old version answering; an encrypted Secret; then Cilium with a network policy.
An open server-sent-events connection comes last.

## Q9: which parts of the September plan remain?

- The tests of the `k3s-server` module, which still has none.
- The checks of a cluster's files that need no machine, restated for a branch.
- Certificates and a Gateway address without internet; they are not among the steps of Q8 and follow them.
- The rule that `local-k3d` is left as it is.

Removed: the OCI artifact, its registry, signing and publishing; the containerd plugin and its test; the probe of hosted runners, since runtime tests run on pyrite; and the report that tied node, images and artifact to one hash.

The Chainsaw suite was removed too, with the reason that the runtime test makes its own assertions.
That was decided without asking the repository owner, and Q10 reverses it.

## Q10: what follows from the owner's questions about the tests?

On 24 December 2026, about 11:13, the repository owner asked about the tests.
He asked whether the k3d cluster's Chainsaw tests had been considered, whether clusters should not have their own directories inside `modules/`, and whether the tests that can run on a Mac can also run on pyrite.
Three things follow from the owner's questions.
- Chainsaw comes back: its files state what a healthy cluster is, and the same files run against the virtual cluster and every real one. The script keeps what changes the cluster. The files for ArgoCD and the sops operator do not come back, and those for the Gateway and the route are rewritten (Q13 says what became of each).
- Every cluster has its own directory in `modules/clusters/`, and its parts are deferred modules in `modules/kubernetes/`. The tree outside `modules/` was a stopgap for the k3d experiment.
- One source gives the tests for both processors. pyrite runs those with x86_64-linux machines. About 11:59 the same day he agreed to have his Mac prepared for virtual machines, so those with aarch64-linux machines can be run there by hand; none has run.

## Q11: are the files with our store paths committed on `main`?

No: a store path changes with every update of nixpkgs.
What Flux follows instead is open; the recommendation is a branch for each cluster that the build service writes from `main`.
Whose signature its newest commit then carries is open too.

## Q12: may a cluster's encrypted secrets lie beside it?

Open, asked of the owner before the first real cluster, because it changes who can read what.
Until then new clusters use `secrets/clusters/<name>/`.

## Q13: how much of the k3d cluster runs from Git?

All of it. On 24 December 2026, about 11:25, the repository owner required that the equivalent of the whole k3d cluster run from Git through Flux, and that its Chainsaw assertions pass there.
`modules/clusters/local/` is that cluster, and its test passed the same day.
Settled on the way:
- k3s brings its load balancer and local disks, as in the k3d cluster.
- Flux decrypts the Secrets; there is no secrets operator.
- The issuer checks step-ca against its root certificate.
- The Gateway API's definitions come before Cilium's operator starts.
- Of the nine old assertion files, four are unchanged, among them the Gateway's, two have new names and three are replaced.
- The Chainsaw tests lie with the parts and not in a cluster's directory, because clusters share them.

Open: the three Secrets of a real local cluster, the restart of a machine, and the renewal of a certificate.

# Trade-offs recorded

- nixkube takes most of the start: in the trial it was ready 339 seconds after the start, Flux had applied the first commit after 152.
- Flux checks the signature of the branch's newest commit only, so a signed commit also vouches for the unsigned ones below it.
- A program that allows only one copy at a time is down while it is replaced; the rule for Deployments does not help it.
