{ config, ... }:
{
  flake.users.crs58 = {
    meta = {
      fullname = "Cameron Smith";
      email = "cameron.ray.smith@gmail.com";
      githubUser = "cameronraysmith";
      sopsAgeKeyId = "crs58";
      sshKeys = [
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAINdO9rInDa9HvdtZZxmkgeEdAlTupCy3BgA/sqSGyUH+"
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFXI36PvOzvuJQKVXWbfQE7Mdb6avTKU1+rV1kgy8tvp pixel7-termux"
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIGfLrd+a18Vg+gi3zG5bwGJGxANS0k/9SwSJfxaa1udV pixel11-moshi"
      ];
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
    aggregates = with config.flake.modules.homeManager; [
      base-sops
      agents
      ai
      bioinformatics
      compute
      core
      database
      development
      herdr
      languages
      publishing
      security
      shell
      terminal
      tools
      agents-md
    ];
  };
}
