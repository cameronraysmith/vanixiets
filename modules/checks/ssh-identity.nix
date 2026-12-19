# Host facts for the laptops' SSH identity (modules/home/core/ssh-identity.nix),
# asserted on the real configurations evaluated by nixos-pyrite and
# darwin-stibnite. The expected keys are written out here rather than read from
# flake.modules.homeManager.bitwarden-key-pins, so a changed or dropped pin fails.
{ config, lib, ... }:
let
  loginKey = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAACAQCf2OF61ba0JNJF2yVU/PMKH9+ly8o47lvCdlo+04Etg08aFMLCNNVvE+A00uBw140AxOHju88JObCtgTWlV8zMq4F3OgyBpQzQKwTkuBWKq3Bxy0oUS+6nIgyqpwpEAUnSyStg5i0wT2CI4PiVLkpdomwOc7xHNpI/cOcaRt3+vUuagG1gAY72ym8RTYaMhcl4BB2hVws/uAWW8lwpK399NcM49Ka+quE9+imG09xOAwrpjw7ADIX4OINXX4kD/mN8IWJt5/3u1jCjQ2TooqK6E08n9AGWl1QD6q4zvBzVGdICmOJCkkCUX3pZokIwFY6efJWxK1NTP0VSi20L5yu7l0s4jZQPiqoQuooHfpodVqxfloTQ8Z+KuFcG+rbZiEPfa2wsf0AW7f+guKd2C/DVkObQNzJbU/vMrXKhhdAVkvcFbDBIQ0ozSD/zR5NAceKCxFTmBghV+oSLkndFYtQHp8ICw6C4FuDApCP1XUDpbrtgldAbt6XzFS8CKIXLM/FVNADVYmCnqFKJO8nfvZTCfrvE52ko4Wi3I2L0mSeHyJ8iEWxUInb4EnGxx/j0ZOlBttuPz4C6FolifwV2kLKxokJ5Ct2WnFuOrbwdEnYHcng6RpWM3nWpkav/94Ve33X4GFQOECwO15bMa9GHA7zYaabbSEIXtIluj549PtYYnw== crs58 login 20261218";
  # Offered after loginKey while crs58's previous login key is being
  # withdrawn, and gone with it.
  previousLoginKey = lib.optional (
    config.flake.users.crs58.meta.loginKeys.previous != null
  ) config.flake.users.crs58.meta.loginKeys.previous;
  # The key https://github.com/cameronraysmith.keys lists for authentication.
  githubAuthKey = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAACAQDFGXo7HSSakYB5eEvp22xKmNrMwpI7OTlB3RqP+mGagbggljJP/YBmUCptstAMsZuKeMRXjm6UXUgNeUhECLZQHEDy2+Mrm42OM0svsMqlgZj1ZZdY1yYcquKQO4oyx7CjPOj7NXqSueZmpcwYRJFU7xQO421wb9rNewxCRs8jwRr5beTCUF0MuGLNEJGPMPk++d6Mkd3TYojE524AAoDWgx5z2WavZnewuYYd8PAGrFO4yWQn6LX50qYq2bPo53J/7CT9KwEo4ZaYl6TiSb9x3Oj+iUiTMNBmKBLSMYyj7eV8CU4iIXYqySvEf/mA7EytZnKT37cYo25CMAsobCHZ07htv6bbW+FPb1jehjT96Oo6i0zVGIs/gptw1k9xXSTS0GxfQ1P0XK7+9RZE7bWw/kxepF+OzLcvKKz3SdPEb/SOmqPoq4AFalljM0iwi8DXmH2dhp1Ughh4ImQQxVGrq+U2EwuSZEQHuSXlvfB/MKj2yvcF0BYhPaYfCLovq5LbXXu1QpnL/C9FiY21ehmVFZwHvo+L8y2NxwCaoXYuPGwGc5kH5fNjBh/S7RpypV+oHHGY90lGV6CoQpxXb65rI/ob7cTR2npWUC577fmidYTSmOqU3HhewcZDgxf2iZkVCm7F/Sb2tga3BClr3lV92EBFm9JsayzM9DLuAIz7rQ==";

  # The keys a host pattern is offered, in order, or null when it is not
  # pinned.
  pinnedKeys =
    home: host:
    let
      block = home.programs.ssh.settings.${host}.data or { };
      text = path: lib.trim (home.home.file.${lib.removePrefix "~/" path}.text or "");
    in
    if (block.IdentitiesOnly or false) == true then
      map text (lib.toList (block.IdentityFile or [ ]))
    else
      null;

  # Fleet hosts are reached under `.zt` until ZeroTier's retirement and under
  # the fleet domain; both patterns pin the login key.
  pinsHold =
    home:
    lib.all (pattern: pinnedKeys home pattern == [ loginKey ] ++ previousLoginKey) [
      "*.zt"
      "*.${config.flake.lib.fleet.domain}"
    ]
    && pinnedKeys home "github.com" == [ githubAuthKey ];

  # Both laptops' ssh clients are 9.9 or later, so the gate in
  # modules/home/core/ssh.nix must render the hybrids for every host.
  pqKexHolds =
    home:
    (home.programs.ssh.settings."*".data.KexAlgorithms or null)
    == "^mlkem768x25519-sha256,sntrup761x25519-sha512";
in
{
  flake.modules.nixos."machines/nixos/pyrite" =
    { config, ... }:
    {
      assertions = [
        {
          message = "pyrite: fleet hosts pin the login key and GitHub its authentication key";
          assertion = pinsHold config.home-manager.users.cameron;
        }
        {
          message = "pyrite: ssh prefers the post-quantum hybrid key exchanges";
          assertion = pqKexHolds config.home-manager.users.cameron;
        }
      ];
    };

  flake.modules.darwin."machines/darwin/stibnite" =
    { config, ... }:
    let
      home = config.home-manager.users.crs58;
      openssh = lib.filter (package: (package.pname or "") == "openssh");
    in
    {
      assertions = [
        {
          message = "stibnite: ssh prefers the post-quantum hybrid key exchanges";
          assertion = pqKexHolds home;
        }
        {
          message = "stibnite: fleet hosts pin the login key and GitHub its authentication key";
          assertion = pinsHold home;
        }
        {
          # Nix's OpenSSH uses BSD sockets, which cannot route to ZeroTier's
          # feth interfaces; Apple's uses Network.framework.
          message = "stibnite: ssh resolves to Apple's /usr/bin/ssh, not a Nix OpenSSH";
          # programs.ssh.package, when set, lands in home.packages.
          assertion = openssh home.home.packages == [ ] && openssh config.environment.systemPackages == [ ];
        }
      ];
    };
}
