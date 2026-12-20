{ config, ... }:
{
  flake.modules.homeManager.vcs-signing =
    {
      config,
      lib,
      pkgs,
      flake,
      osConfig ? null,
      ...
    }:
    let
      inherit (flake.lib)
        accountOf
        commitSigningGenerator
        agentFreeSshKeygen
        allowedSigners
        ;
      username = config.home.username;
      meta = flake.users.${username}.meta;
      generated =
        if osConfig == null then
          null
        else
          config.vanixiets.secrets.${commitSigningGenerator (accountOf username)} or null;
      key = config.vcs.signing.keyFile;
      program = lib.getExe (agentFreeSshKeygen pkgs);
      signers = "${config.xdg.configHome}/git/allowed_signers";
    in
    {
      key = "vanixiets/vcs-signing-home-module";

      options.vcs.signing.keyFile = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = if generated == null then null else generated.files.key.path;
        defaultText = lib.literalExpression "config.vanixiets.secrets.<person>-commit-signing-key.files.key.path";
        description = ''
          Private key file git and jj sign with: the machine's generated
          `<person>-commit-signing-key`, or null in a standalone home and on a
          machine in `flake.lib.commitSigningLegacyMachines`, which has no such
          key; a home whose key file is null configures no signing. The default
          is also null when the home's user does not own the key.
        '';
      };

      config = lib.mkIf (key != null) {
        xdg.configFile."git/allowed_signers" = {
          text = allowedSigners {
            principal = config.vcs.author.email;
            inherit (meta) signingKey retiredSigningKeys;
          };
          # Homes activated before this module hold a symlink here into the
          # retired sops-nix template; home-manager otherwise refuses to clobber it.
          force = true;
        };
        programs.git = {
          signing = {
            inherit key;
            format = "ssh";
            signByDefault = true;
          };
          settings.gpg.ssh = {
            inherit program;
            allowedSignersFile = signers;
          };
        };
        programs.jujutsu.settings.signing = {
          inherit key;
          behavior = "own";
          backend = "ssh";
          backends.ssh = {
            inherit program;
            allowed-signers = signers;
          };
        };
      };
    };

  flake.modules.homeManager.development-vcs-personal.imports = [
    config.flake.modules.homeManager.vcs-signing
  ];
}
