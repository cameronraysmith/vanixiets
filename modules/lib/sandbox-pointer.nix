# The allowed-signers text a sandbox-pointer commit is verified against, read
# from scripts/sandbox-pointer-signers so that nothing holds a second copy of
# the keys. The file may hold no key line, and whatever verifies against it
# must treat a file with no key line as a failed verification.
# `systems` are those checks.<system>.sandbox-manifest exists for, which the
# pointer names one manifest each.
{ ... }:
{
  flake.lib.sandboxPointer = {
    signers = builtins.readFile ../../scripts/sandbox-pointer-signers;
    systems = [ "x86_64-linux" ];
  };
}
