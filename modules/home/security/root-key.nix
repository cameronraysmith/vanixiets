# The root secrets key's tooling in the home of the account that holds one of
# its YubiKeys at a workstation (flake.fleet.hosts.<host>.users.<account>
# .rootKey, lib/host-users.nix). The root identity file stays apart from the
# default key file because sops loads every identity source it finds, so a
# root stub there would make every sops call try the YubiKey; and no session
# variable may point sops at it, for the same reason.
{ config, ... }:
{
  flake.attachmentFieldParts.rootKey = _: [ config.flake.modules.homeManager.root-key ];

  flake.modules.homeManager.root-key =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.vanixiets.rootKey;
      defaultKeyFile = "${config.xdg.configHome}/sops/age/keys.txt";
      sopsVariables = [
        "SOPS_AGE_KEY_FILE"
        "SOPS_AGE_KEY"
        "SOPS_AGE_KEY_CMD"
      ];
      setVariables = lib.filter (v: config.home.sessionVariables ? ${v}) sopsVariables;
    in
    {
      options.vanixiets.rootKey.identityFile = lib.mkOption {
        type = lib.types.str;
        default = "${config.xdg.configHome}/sops/age/root.txt";
        defaultText = lib.literalExpression ''"''${config.xdg.configHome}/sops/age/root.txt"'';
        description = "Where the root identity's plugin stub is kept. Never the default sops key file.";
      };

      config = {
        home.packages = [
          pkgs.age-plugin-yubikey
          (pkgs.with-sops-identity.override { inherit (cfg) identityFile; })
        ];

        # gpg-agent's scdaemon would otherwise claim the YubiKey's USB
        # interface itself, or open it through pcscd exclusively.
        programs.gpg.scdaemonSettings = lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
          disable-ccid = true;
          pcsc-shared = true;
        };

        assertions = [
          {
            assertion = cfg.identityFile != defaultKeyFile && cfg.identityFile != config.sops.age.keyFile;
            message = "root-key: vanixiets.rootKey.identityFile (${cfg.identityFile}) is the default sops key file (${defaultKeyFile}) or sops.age.keyFile (${config.sops.age.keyFile}); every sops call would then try the YubiKey.";
          }
          {
            assertion = setVariables == [ ];
            message = "root-key: home.sessionVariables sets ${lib.concatStringsSep ", " setVariables}; no session variable may point sops at an identity, so the root identity is used only on request.";
          }
        ];
      };
    };
}
