# A generated password for the initrd emergency shell of every NixOS machine,
# for when it fails to boot.
{
  flake.clan.inventory.instances.emergency-access = {
    module = {
      name = "emergency-access";
      input = "clan-core";
    };
    roles.default.tags."all" = { };
  };

  flake.secretRotation.secrets."vars:emergency-access" = {
    origin = "generated";
    place = "clan";
    procedure = "regenerate";
    class = "service-shared";
  };
}
