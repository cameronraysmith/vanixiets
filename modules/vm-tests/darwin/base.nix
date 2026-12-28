# flake.lib.darwinVmTestBase: what the darwin clone tests' base is made from.
# The source image is Cirrus's macos-tahoe-vanilla, macOS 26.6.2, pinned by
# its manifest digest and pulled from Cirrus's registry; if Cirrus removes
# that digest, a newer one is pinned. The guest agent is built
# from source at agentRevision (pkgs/by-name/tart-guest-agent). The bake
# writes these values into the base's manifest, and a run refuses a base whose
# manifest differs from the revision's; changing one means baking again.
let
  # Held back: the image and the guest agent move only with a new bake on
  # stibnite, a live step on a person's Mac.
  # Open: whether agent 0.16.0 changes what the runner uses.
  # Next: read its changes, then move both before the next bake.
  # renovate: datasource=docker depName=ghcr.io/cirruslabs/macos-tahoe-vanilla currentValue=latest
  digest = "sha256:eeec54bfe1f076e27786c5d92b89187a05b1d109b5071eb2dcdf02d596e34640";
in
{
  flake.lib.darwinVmTestBase = {
    inherit digest;
    source = "ghcr.io/cirruslabs/macos-tahoe-vanilla@${digest}";
    # renovate: datasource=git-refs depName=openai/tart-guest-agent packageName=https://github.com/openai/tart-guest-agent currentValue=main
    agentRevision = "6d4bd9c74ebbbc83d10ac2f3b12a29f7b1a2588f";
  };
}
