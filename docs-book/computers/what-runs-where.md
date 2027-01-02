# What runs where

Two servers in the cloud carry our services, a laptop with Linux builds and tests, and each of us has a Mac.
Every one of them is in [the private network](../set-up/private-network-and-tailnet.md).

| Computer | Kind | What it is for |
|---|---|---|
| magnetite | cloud server, NixOS | nearly all services, and the builds for Linux |
| cinnabar | cloud server, NixOS | posts to phones, the tailnet, and a Matrix server for our own network |
| pyrite | laptop, NixOS | tests that start a virtual machine |
| stibnite | Mac | builds for macOS, and its owner's work |
| argentum, rosegold | Macs | their owners' work |
| pixel11 | Android phone | reads posts and opens our internal sites |

electrum, galena and scheelite are described in the repository too, and are switched off: they are created in the cloud when somebody needs them.

## The services

### Open from the internet

For nearly all of them you still have to sign in.

| Service | Computer | What it does |
|---|---|---|
| [Kanidm](https://accounts.scientistexperience.net) | magnetite | [accounts](../people/accounts-and-sign-in.md) for most sites |
| [Gitea](https://git.scientistexperience.net) | magnetite | git repositories of our own |
| [Matrix](https://matrix.scientistexperience.net) | magnetite | chat |
| LiveKit | magnetite | calls in Matrix |
| [Omnigent](https://omni.scientistexperience.net) | magnetite | agents that work on our computers |
| [nixbot](https://nixbot.scientistexperience.net) | magnetite | [builds and checks every change](../configuration/the-build-service.md) |
| niks3 | magnetite | the binary cache, from which computers download what nixbot has built |
| [Perses](https://obs.scientistexperience.net) | magnetite | [the dashboards](../when-something-is-down/alerts.md#the-dashboards) |
| Headscale | cinnabar | runs the tailnet |

### Only in the private network

| Service | Computer | What it does |
|---|---|---|
| [Rauthy](https://auth.scientistexperience.net) | magnetite | accounts for ironstar and totum |
| [gitea-mq](https://mq.scientistexperience.net) | magnetite | the merge queue |
| [ironstar](https://ironstar.scientistexperience.net) | magnetite | [a web app of ours](ironstar.md) |
| [totum](https://totum.scientistexperience.net) | magnetite | questions of agents to people |
| documentation | magnetite | the books of our projects |
| website | magnetite | our home page |
| [ntfy](https://ntfy.sciexp.internal) | cinnabar | [posts on phones](../when-something-is-down/alerts.md#subscribing-to-fleet-alerts) |
| [Matrix](https://matrix.sciexp.internal) | cinnabar | [a second server](../set-up/private-network-and-tailnet.md#two-matrix-servers), for our own network |

### Without a page of their own

| Service | Computer | What it does |
|---|---|---|
| Renovate | magnetite | looks for new versions every hour |
| GreptimeDB | magnetite | keeps measurements and logs |
| OmniGraph | magnetite | [a graph database](omnigraph.md) for agents |

ironstar and totum each have a second copy for trying out a new version, with made-up data.

## Where this comes from

| To see | Read |
|---|---|
| every computer with its data | `modules/lib/hosts.nix` |
| what a computer takes | `modules/machines/nixos/<hostname>/default.nix`, or `darwin` for a Mac |
| the services with their addresses | `modules/lib/topology-facts.nix` and `modules/lib/web-services.nix` |
| what several computers do together | `modules/clan/inventory/services/` |

These files say what should run.
What runs at this moment is on [the dashboards](../when-something-is-down/alerts.md#the-dashboards).

After a change to one of them, run `just docs topology-generate`, and commit the files that it writes; a check compares them.
