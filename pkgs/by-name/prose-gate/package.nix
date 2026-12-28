# kit/ is a copy that nobody edits here; README.md says of what and how to compare it.
{
  lib,
  callPackage,
  uncomment-bin,
}:
callPackage ./kit/_package.nix {
  # The gate judges the whole repository.
  projectHas = null;
  # The only package kit/ builds itself is uncomment. The comment gate and the
  # dev shell have the same release as uncomment-bin, so a host takes one copy.
  callPackage =
    file: _:
    assert lib.assertMsg (
      baseNameOf file == "_uncomment.nix"
    ) "prose-gate: kit/ builds ${baseNameOf file}, which package.nix does not know";
    uncomment-bin;
}
