{ config, ... }:
{
  flake.users.crs58 = {
    meta = {
      fullname = "Cameron Smith";
      email = "cameron.ray.smith@gmail.com";
      githubUser = "cameronraysmith";
      sopsAgeKeyId = "crs58";
      loginKeys = {
        # Also the Radicle identity (default.nix) and, through ssh-to-age, the
        # admin-user sops recipient; withdrawing it as a login key retires
        # neither.
        previous = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAINdO9rInDa9HvdtZZxmkgeEdAlTupCy3BgA/sqSGyUH+";
        phones = [
          "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFXI36PvOzvuJQKVXWbfQE7Mdb6avTKU1+rV1kgy8tvp pixel7-termux"
          "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIGfLrd+a18Vg+gi3zG5bwGJGxANS0k/9SwSJfxaa1udV pixel11-moshi"
        ];
        current = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAACAQCf2OF61ba0JNJF2yVU/PMKH9+ly8o47lvCdlo+04Etg08aFMLCNNVvE+A00uBw140AxOHju88JObCtgTWlV8zMq4F3OgyBpQzQKwTkuBWKq3Bxy0oUS+6nIgyqpwpEAUnSyStg5i0wT2CI4PiVLkpdomwOc7xHNpI/cOcaRt3+vUuagG1gAY72ym8RTYaMhcl4BB2hVws/uAWW8lwpK399NcM49Ka+quE9+imG09xOAwrpjw7ADIX4OINXX4kD/mN8IWJt5/3u1jCjQ2TooqK6E08n9AGWl1QD6q4zvBzVGdICmOJCkkCUX3pZokIwFY6efJWxK1NTP0VSi20L5yu7l0s4jZQPiqoQuooHfpodVqxfloTQ8Z+KuFcG+rbZiEPfa2wsf0AW7f+guKd2C/DVkObQNzJbU/vMrXKhhdAVkvcFbDBIQ0ozSD/zR5NAceKCxFTmBghV+oSLkndFYtQHp8ICw6C4FuDApCP1XUDpbrtgldAbt6XzFS8CKIXLM/FVNADVYmCnqFKJO8nfvZTCfrvE52ko4Wi3I2L0mSeHyJ8iEWxUInb4EnGxx/j0ZOlBttuPz4C6FolifwV2kLKxokJ5Ct2WnFuOrbwdEnYHcng6RpWM3nWpkav/94Ve33X4GFQOECwO15bMa9GHA7zYaabbSEIXtIluj549PtYYnw== crs58 login 20261218";
      };
      steeringKeys = [
        "sk-ssh-ed25519@openssh.com AAAAGnNrLXNzaC1lZDI1NTE5QG9wZW5zc2guY29tAAAAIKDWRXvDBal6R8z0LLgCjQBRot0Z0kRXf87QTaDFPDSdAAAAFnNzaDp2YW5peGlldHMtc3RlZXJpbmc= crs58 steering"
        "sk-ssh-ed25519@openssh.com AAAAGnNrLXNzaC1lZDI1NTE5QG9wZW5zc2guY29tAAAAINLC4FzrGkjX7hfAv/GGlny3ihWt/cERFIOHilld0wAYAAAAFnNzaDp2YW5peGlldHMtc3RlZXJpbmc= crs58 steering pyrite"
      ];
      retiredSigningKeys = [
        {
          key = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAINdO9rInDa9HvdtZZxmkgeEdAlTupCy3BgA/sqSGyUH+";
          validBefore = "20261114195233Z";
        }
      ];
    };
    aggregates =
      config.flake.lib.defaultAggregates
      ++ (with config.flake.modules.homeManager; [
        ai
        herdr
      ]);
  };
}
