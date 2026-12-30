# The organisation's sign-in server `main` on magnetite. It takes any number of
# accounts; registration is closed, so an administrator adds each person after
# the first. It has no mail. Its apps are registered beside each app's address,
# and each has an entry in the rotation registry below.
#
# The name is the final one, because passkeys and every app's trust hang on it.
# Who may reach it is decided by its entry in flake.fleet.webServices, which can
# change without changing the name.
{ config, lib, ... }:
let
  inherit (config.flake.lib) rauthy;
  inherit (config.flake.brand) marks;
  rauthyModule = config.flake.modules.nixos.rauthy;
  inherit (config.flake.users.crs58.meta) email;
in
{
  flake.modules.nixos.rauthy-main = {
    imports = [ rauthyModule ];

    vanixiets.rauthy.main = {
      domain = "auth.scientistexperience.net";
      displayName = "SciExp";
      administrator = email;
      administratorId = "5Tz5sASH7Rk4vs0FmvAYA0hF";
      look = {
        inherit (marks) onLight onDark;
        clients.ironstar = marks.ironstar;
        clients.ironstar-stage = marks.ironstar;
      };
    };
  };

  flake.secretRotation.secrets = rauthy.secretRotation lib "main" {
    confidentialClients = [
      "ironstar"
      "ironstar-stage"
      "totum"
      "totum-stage"
    ];
  };
}
