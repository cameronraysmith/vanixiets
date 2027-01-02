# What clan does here

[clan](https://clan.lol/) joins our computers.
NixOS and nix-darwin each describe one computer; clan knows which computers there are, which of them do something together, and which secrets each one needs.

| Question | Who answers it | Where |
|---|---|---|
| Which computers are there? | clan, from our own list | `modules/lib/hosts.nix` |
| Which computer has which part in a service for several? | clan's inventory | `modules/clan/inventory/services/` |
| Which secrets does a computer need, and how are they made? | clan's vars | `vars/`, and [Secrets and keys](../people/secrets-and-keys.md#secrets-of-a-service) |
| How is a new server installed? | `clan machines install` | [Add a computer](add-a-computer.md) |
| What is on a computer? | NixOS or nix-darwin | `modules/machines/` |
| What is in a person's home? | home-manager | `modules/home/` |
| Which servers do we rent? | OpenTofu, described with terranix | `modules/terranix/` |
| When does a computer take a change? | our own release, without clan | [Release to the servers](../configuration/release-to-the-servers.md) |

## A service for several computers

Some things are true only of several computers together, such as who sends builds to whom.
Such a service has roles, and the inventory says which computer has which:

```nix
flake.clan.inventory.instances.nix-builders = {
  roles.builder.machines = {
    magnetite.settings.systems = [ "x86_64-linux" ];
    stibnite.settings.systems = [ "aarch64-darwin" ];
  };
  roles.dispatcher.machines = {
    magnetite.settings = { };
    stibnite.settings = { };
  };
};
```

This is shortened from `modules/clan/inventory/services/nix-builders.nix`.
A builder takes builds, a dispatcher sends them, and a computer can be both.
From these few lines, clan gives each computer its settings, its certificates, and the keys of the others.

The private network is such a service too.
There nobody writes a list: every computer whose machine key is in the repository is a member.

## Commands

| Command | What it does |
|---|---|
| `clan machines list` | lists the computers |
| `clan vars check <hostname>` | says which secrets are missing or outdated |
| `clan vars generate <hostname>` | makes the missing ones |
| `clan vars get <hostname> <name>` | prints one |
| `clan machines install <hostname>` | installs a server, and **erases its disks** |

They are in the development shell.
[In a fresh clone](../people/secrets-and-keys.md#in-a-fresh-clone) says how to run them without publishing by accident.
To change a server that runs already, release, or use `just host update-ask <hostname>`, and not `clan machines update`.
