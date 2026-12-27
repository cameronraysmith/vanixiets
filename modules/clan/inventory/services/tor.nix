# Clan tor service exposing machines over the Tor network.
# Server role: v3 onion service mapping port 22 to sshd. This is not Tor relaying,
# which is services.tor.relay.enable (default false) and is never set by
# clan-core's tor role, although the onion service nests under
# services.tor.relay.onionServices.
{
  flake.clan.inventory.instances.tor = {
    module = {
      name = "tor";
      input = "clan-core";
    };
    roles.server.tags."nixos" = { };
  };

  flake.secretRotation.secrets."vars:tor_tor" = {
    origin = "generated";
    place = "clan";
    procedure = "unrecorded";
    class = "host-identity";
  };
}
