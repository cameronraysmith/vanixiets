# clan-cli

clan-core's clan command-line tool, as this flake's `clan-core` input builds it.
It is not nixpkgs' `clan-cli`, which this package shadows in the fleet's package set.
Every place in this repository that takes the clan CLI takes this package, and `checks.x86_64-linux.clan-cli-age` holds that.

clan bundles the age of clan-core's own nixpkgs, which does not follow this flake's, and puts it first on its `PATH`.
From age 1.4.0 on, clan generates post-quantum keys and writes `mlkem768p256tagv2` stanzas for tagged readers; the check fails when the bundled age is older.
If it does, give the package an `age` argument again and pass it to clan-core's package with `.override { inherit age; }`.

clan-core's `passthru.tests` are dropped from this package, because from this flake every test that evaluates a clan flake fails with a NAR hash mismatch.
The mismatch comes from two things together: the tests' offline fixture pins the `narHash` of each input from clan-core's own `flake.lock`, and this flake makes clan-core follow this flake's `flake-parts`, `disko`, `nix-darwin`, `sops-nix` and `treefmt-nix`.
clan-core's own CI runs that suite on the same source.
