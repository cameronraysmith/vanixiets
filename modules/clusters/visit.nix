# What `just cluster up` changes in a cluster's test: ssh and the Kubernetes API
# of the machine `server`, forwarded to the loopback address of the computer that
# runs it, no time limit, and the QEMU the test itself runs in place of the
# interactive driver's default. The changes go through the test's `interactive`
# options, which leave the test itself as it is.
_: {
  flake.lib.clusterVisit =
    { hostPkgs, lib, ... }:
    {
      interactive = {
        globalTimeout = lib.mkForce (7 * 24 * 60 * 60);
        # The one the test runs, not the default of 2 GB with every feature.
        qemu.package = lib.mkForce hostPkgs.qemu_test;
        nodes.server = {
          services.openssh = {
            enable = true;
            settings.PasswordAuthentication = false;
          };
          virtualisation.forwardPorts = [
            {
              host = {
                address = "127.0.0.1";
                port = 12222;
              };
              guest.port = 22;
            }
            {
              host = {
                address = "127.0.0.1";
                port = 16443;
              };
              guest.port = 6443;
            }
          ];
        };
      };
    };
}
