# Brainstorm: withdraw-stibnite-session-key

Magnetite generates the keypair `stibnite-agent-session`, and stibnite
authorizes its public half on `crs58` with no restriction. It was meant to
give automated sessions on magnetite a shell on stibnite under an identity
separate from the build key. Nothing uses it: no service, timer or script
calls the root-only ssh alias on magnetite that is its only consumer, and
the ssh build key it was kept apart from has since been retired for the
grpc transport. The owner decided to withdraw it rather than replace it.

Options considered:
- Replace the Ed25519 key with an RSA one. It keeps an unrestricted login
  on the owner's account for a use no one has, and its private half would
  still be committed encrypted to classical readers.
- Withdraw it: delete both modules, the generator's committed files, the
  registry entry and the check's assertion about it.

Chosen: withdraw. Three main-spec statements name the withdrawn modules:
the requirement fixing their file name, which loses its subject and is
removed; the requirement that no host configuration reads another's,
whose rule stays while its clause about reading stibnite's session keys
through `flake.lib.vars` is dropped and its mutant is restated as an
added read; and the list of modules that take effect wherever imported,
which drops the two names.
