{ config, ... }:
{
  flake.users.crs58 = {
    meta = {
      fullname = "Cameron Smith";
      email = "cameron.ray.smith@gmail.com";
      githubUser = "cameronraysmith";
      sopsAgeKeyId = "crs58";
      loginKeys = {
        phones = [
          "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAACAQCrSCYhcHRBEkzNYKF/Q4DKss7IdEAL0sVT9I1Tonmv8qL+REhBgrU9zJzGjUm2VPyuCJrT1PeTzbb9tsdzzjOCMfmRFLanBK5rHvpemdbT+/XiVkZmooAf6R0xnKhLndWm2rpt7yvyz6m3xsH1h7mrLXUJij+PjHv7R3U0iiW4E0Tru3SBIUaOsMnvejZ/L2dC/V9B08Yzkjgr5zNOH50tvMuCicj2BjaS4stu6ZPXHIGiKCzTHryBLI1ZW3d68FUmfuCKv07ZUnv8q6xr5er5DTzsDwD+Q8YlKOGGmdEwTcPO4XTxzC0Wso5xXmHEJEOrMWxYgytS6c+fvhWw2tS3ttpDwFKgMYH8KJqO6FJrZ1xWVXn2EQnRxgui5HzxejbzNob9t6WFvYlDymCoKet6cpdfR/gDm4SNJ3XvlED7Ch2oO0vy/Drs0Xut4zGwJ2fETUdmBFdGYZIgA1Jo3cSDGaGIv6xE9JIRfi8u9mqQhCz+F2MU0zbk5y6kuXIrAM1m+HOJOdclDJhdkjt5aDfEe5LraPV2XNgpoGHrsa9dUD3TLHR3GEVFBa1i/SzIXoAmT5AEBE2P3LqmXAyYkb/SVBA/LhokJHXezzNZGKFsnIRZHQ6iV5REz2t4ke1S8rq+9MlxNbBn5JKxtMrAmgQVR+Fr9NVttsoEKynpjc6yZQ== pixel11-moshi-rsa"
        ];
        current = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAACAQCf2OF61ba0JNJF2yVU/PMKH9+ly8o47lvCdlo+04Etg08aFMLCNNVvE+A00uBw140AxOHju88JObCtgTWlV8zMq4F3OgyBpQzQKwTkuBWKq3Bxy0oUS+6nIgyqpwpEAUnSyStg5i0wT2CI4PiVLkpdomwOc7xHNpI/cOcaRt3+vUuagG1gAY72ym8RTYaMhcl4BB2hVws/uAWW8lwpK399NcM49Ka+quE9+imG09xOAwrpjw7ADIX4OINXX4kD/mN8IWJt5/3u1jCjQ2TooqK6E08n9AGWl1QD6q4zvBzVGdICmOJCkkCUX3pZokIwFY6efJWxK1NTP0VSi20L5yu7l0s4jZQPiqoQuooHfpodVqxfloTQ8Z+KuFcG+rbZiEPfa2wsf0AW7f+guKd2C/DVkObQNzJbU/vMrXKhhdAVkvcFbDBIQ0ozSD/zR5NAceKCxFTmBghV+oSLkndFYtQHp8ICw6C4FuDApCP1XUDpbrtgldAbt6XzFS8CKIXLM/FVNADVYmCnqFKJO8nfvZTCfrvE52ko4Wi3I2L0mSeHyJ8iEWxUInb4EnGxx/j0ZOlBttuPz4C6FolifwV2kLKxokJ5Ct2WnFuOrbwdEnYHcng6RpWM3nWpkav/94Ve33X4GFQOECwO15bMa9GHA7zYaabbSEIXtIluj549PtYYnw== crs58 login 20261218";
      };
      attachKeys.phones = [
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDBIh/YEvqrPL80Kjry5dPA/De2w58mu39S+cmIJ8XGn pixel11-tern"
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
        {
          key = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIKd5hNEaVt211IdzB5EVWBlciuRoB2yWwPcj7E1p3RXl";
          validBefore = "20261224160906Z";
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
