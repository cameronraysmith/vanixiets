# Dendritic module composition: import-tree and flake-parts module validity

For deciding where a `.nix` file belongs, and for finding out why one fails to load.

- [Discovery and merge](#discovery-and-merge)
- [import-tree selection and API](#import-tree-selection-and-api)
- [What is a valid flake-parts module](#what-is-a-valid-flake-parts-module)
- [Common errors](#common-errors)

## Discovery and merge

import-tree returns one flake-parts module whose `imports` are all files it found, and flake-parts evaluates them together as class `flake`.

- **Merge does not depend on location.** A module merges the same wherever its file lies.
- **Discovery does.** A module outside the roots given to import-tree is never loaded, and no error says so.

## import-tree selection and API

It takes every `*.nix` file below the root whose path, relative to the root, does not contain `/_`, and never looks at the content.

- Several roots: `import-tree [ ./modules ./other ]`, or `(import-tree.addPath ./other)`.
- Modules beside their components: `import-tree.filter (lib.hasSuffix "/flake-module.nix") [ ./modules ./models ]`.
- Also `.filterNot`, `.match` and `.matchNot` (a regular expression over the path), `.map`, `.addAPI`, and `.leaves` for the list of files.

A module elsewhere can also be imported explicitly from a discovered one.

## What is a valid flake-parts module

After `import`, the file's value is an attribute set or a function to one, and every value it defines lands on a declared option or a freeform type.

**Function form.**

- The pattern ends in `...`, because the module system passes the full set of arguments.
- Every named argument exists at flake level: `lib`, `options`, `config`, `self`, `inputs`, `flake-parts-lib`, `moduleLocation`, and what `config._module.args` holds (`getSystem`, `withSystem`, `moduleWithSystem`).
- `pkgs`, `system`, `self'` and `inputs'` exist only inside `perSystem = { pkgs, ... }: { … };`, and `stdenv` only as `pkgs.stdenv`.

**Attribute-set form.**

- With `config` or `options` at the top, every other top-level key must be structural: `_class`, `_file`, `key`, `disabledModules`, `imports`, `options`, `config`, `meta`, `freeformType`.
- Without them, every key that is not structural is read as a `config` definition.

**Options.**

- flake-parts declares `flake`, `perSystem`, `systems`, `transposition` and `debug` at the top.
- `flake.<anything>` is freeform; `perSystem` takes `packages`, `checks`, `apps`, `devShells`, `formatter` and `legacyPackages`.
- Declare anything else with `options.<path> = lib.mkOption { … };`.

**Class.** A file with `_class` set to anything but `"flake"` is refused at the flake root; leave it out.

A NixOS or home-manager module is of another class and defines `services.*` or `home.*`, which are no flake-level options.
Define it inside a flake-parts module, for example as `flake.modules.nixos.<name>` with flake-parts' `modules` extra, not as a file of its own under the root.

## Common errors

| File under the root | Error | Fix |
|---|---|---|
| `{ stdenv, ... }: stdenv.mkDerivation { … }` | missing module argument `stdenv` | move it to `pkgs/by-name/<name>/package.nix`, which becomes `packages.<name>` |
| `{ lib }: someFunction` | "called with unexpected argument" | move it to `lib/` and import it, or define `flake.lib.<name>` in a module |
| `{ foo = 1; }` | the option `foo` does not exist | write `{ flake.foo = 1; }`, declare the option, or move the data to `lib/` |
| `{ config = { … }; foo = 1; }` | "unsupported attribute `foo`" | put `foo` inside `config` |
| `{ config, lib, pkgs, ... }: { services… }` | missing argument `pkgs`, or the option `services` does not exist | define it inside a flake-parts module |
