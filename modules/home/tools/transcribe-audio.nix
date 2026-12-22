{ ... }:
{
  # Attached per home: it needs more than 8 GiB of memory, and the build servers
  # keep theirs for builds.
  flake.modules.homeManager.transcribe-audio =
    { pkgs, ... }:
    {
      home.packages = [ pkgs.transcribe-audio ];
    };
}
