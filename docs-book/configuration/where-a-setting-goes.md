# Where a setting goes

Every file below `modules/` is about one subject, such as ripgrep or the keyboard, and not about one computer.
Computers and people take the subjects that they want from lists.
So first decide who shall have the setting, and then find the file.

| Who shall have it | File |
|---|---|
| everybody who takes a set of tools | a file in `modules/home/<area>/`, such as `modules/home/terminal/ripgrep.nix` |
| one person, on all their computers | `modules/home/users/<account>/default.nix` |
| one person, on one computer | the person's entry for that computer in `modules/lib/host-users.nix`, under `overrides` |
| one computer | `modules/machines/darwin/<hostname>/default.nix` or `modules/machines/nixos/<hostname>/default.nix` |
| some computers | a named module in `modules/darwin/` or `modules/nixos/`, [taken by each of them](#a-setting-for-two-computers) |
| every Mac, or every NixOS server | a part of its own, named in `modules/darwin/base.nix` or `modules/nixos/base.nix` |
| an app from Homebrew on every Mac | `modules/darwin/homebrew.nix` |
| an app from Homebrew on one Mac | that Mac's file, under `additionalCasks`, `additionalBrews` or `additionalMasApps` |

What a computer is, such as its system, its addresses and its memory, stands in `modules/lib/hosts.nix`.
Which service runs on several computers together stands in `modules/clan/inventory/services/`.
For everything else, `modules/README.md` has a table "Where to add something new", with an example for each row.

## One line, followed to a Mac

The program ripgrep is switched on by this file, `modules/home/terminal/ripgrep.nix`:

```nix
{ config, ... }:
{
  flake.modules.homeManager = config.flake.lib.exportAs {
    key = "ripgrep";
    names = [
      "terminal"
      "ripgrep"
    ];
    module =
      { ... }:
      {
        programs.ripgrep.enable = true;
      };
  };
}
```

1. **The file is found by itself.** Every `.nix` file below `modules/` is read, unless its path has a name that begins with `_`. No list has to name it. Nix sees only files that git knows, so run `git add` on a new one.
2. **The file joins a set.** `names` says that the setting belongs to the set `terminal`, and that it can also be taken alone, as `ripgrep`. All files that name `terminal` are merged into one set.
3. **A person takes the set.** `modules/home/users/<account>/meta.nix` has a list `aggregates`. Most people take the usual list, which includes `terminal`.
4. **The person has an account on the computer.** `modules/lib/host-users.nix` says so, and for each such entry a home directory is built.
5. **The computer is activated.** On a Mac, `just activate` does it; a server takes a [release](release-to-the-servers.md).

To go the other way, from a computer to its settings, read its file in `modules/machines/` and then the list `aggregates` of each person on it.

## Add a tool to a set

Write a file in the area that fits, for example `modules/home/tools/newtool.nix`:

```nix
{ ... }:
{
  flake.modules.homeManager.tools =
    { pkgs, ... }:
    {
      home.packages = [ pkgs.newtool ];
    };
}
```

Everybody who takes the set `tools` has it after the next activation.
If home-manager has options for the program, as it has for ripgrep, use `programs.newtool.enable = true;` instead.

The area `ai` is the exception: each of its files is a part named `ai-…`, and `modules/home/ai/default.nix` lists the parts.

## A setting for two computers

Give the setting a name of its own in a file in `modules/darwin/` or `modules/nixos/`:

```nix
{ ... }:
{
  flake.modules.darwin.big-screen = {
    system.defaults.dock.tilesize = 64;
  };
}
```

Then add `config.flake.modules.darwin.big-screen` to the `imports` in the file of each of the two computers.

## Why it is written in two layers

The outer part of each file is read at once, for the whole repository.
The inner part, here `{ programs.ripgrep.enable = true; }`, is only stored under its name, and it is evaluated when a computer or a home takes it.
Then it sees that computer's other settings and packages.
So one file can hold the settings of a subject for NixOS, for Macs and for homes, and nothing of it reaches a computer that does not take it.

<a id="why-aspect"></a>In the code such a subject is called an aspect, because it cuts across all computers.
The way to arrange files like this is known as the [dendritic pattern](https://github.com/mightyiam/dendritic) of [flake-parts](https://flake.parts).

## What an activation does

1. Nix evaluates the configuration, and builds or downloads what is missing.
2. The computer switches to the new system. The one before stays, and you can go back to it.
3. Accounts, services and home directories are brought to the new state.
4. On a Mac, Homebrew installs the listed apps that are missing, and **removes those that no file lists**. It upgrades nothing.

To see whether a configuration can be evaluated, without building or changing anything:

```bash
nix build .#darwinConfigurations.<hostname>.system --dry-run
nix build .#nixosConfigurations.<hostname>.config.system.build.toplevel --dry-run
```
