# Add a package

If [Nixpkgs](https://search.nixos.org/packages) has the program, you need no package of our own: [add it to a set](where-a-setting-goes.md#add-a-tool-to-a-set).
This page is for a program that Nixpkgs lacks.

## Write the package

Make a folder `pkgs/by-name/<name>/` with a file `package.nix`.
The folder's name becomes the package's name, `pkgs.<name>`, and no list has to name it.
The file is an ordinary package as in Nixpkgs: a function of the things that it needs.

A small one of ours is `pkgs/by-name/atuin-format/`, a script with its package beside it:

```nix
{ nuenv, atuin, ... }:

nuenv.writeShellApplication {
  name = "atuin-format";
  runtimeInputs = [ atuin ];
  meta.description = "Format atuin history";
  text = ''
    #!/usr/bin/env nu

    ${builtins.readFile ./atuin-format.nu}
  '';
}
```

For a program in another language, begin with a copy of one that is there:

| The program is | Function | Example in `pkgs/by-name/` |
|---|---|---|
| written in Rust | `rustPlatform.buildRustPackage` | `turso` |
| from npm | `buildNpmPackage` | `markdown-tree-parser` |
| a shell script | `writeShellApplication` | |

The [Nixpkgs manual](https://nixos.org/manual/nixpkgs/stable/) describes these functions.

## Find the hashes

Nix downloads nothing without knowing its hash.
Write an empty one, `hash = "";`, and build:

```bash
git add pkgs/by-name/<name>
nix build .#<name>
```

It fails and prints the right hash after `got:`.
Copy that into the file.
`cargoHash` and `npmDepsHash`, for the libraries of the program, are found in the same way.

A hash only says that later downloads are the same as your first one.
So see first that the address is the one of the program's own project.

## Try it, and give it to people

```bash
nix build .#<name>
./result/bin/<program>
```

Then [add it to a set](where-a-setting-goes.md#add-a-tool-to-a-set) as `pkgs.<name>`, and [propose the change](work-on-a-change.md).

## Let it be updated

With a file `pin.json` beside `package.nix`, the robot Renovate looks for new versions and proposes them.
The file holds the version, where it comes from, and the hash of each download.
Copy the `pin.json` of a package that comes from the same kind of place, and adapt it.

To bring such a package to a version by hand:

```bash
just nix update-package <name> <version>
```

A package without a `pin.json` stays at its version until somebody changes it.
