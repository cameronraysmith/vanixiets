# Tern's viewer aspect: its runtime paths as read-only options and its
# settings.json as a managed file, since Tern saves by rename and would
# replace a store symlink. Every primary attachment's home imports it; it
# takes effect where flake.lib.tern.hosts says viewer, adding shell = fish on
# a session host. It installs no Tern package (Tern.app updates itself); on
# Linux it launches the profile tern-install fills, by its literal path.
{ config, ... }:
let
  managedConfigsModule = config.flake.modules.homeManager.managedConfigs;
  ternModule = config.flake.modules.homeManager.tern;
in
{
  flake.attachmentFieldParts.primary = primary: if primary then [ ternModule ] else [ ];

  flake.modules.homeManager.tern =
    {
      config,
      lib,
      pkgs,
      flake,
      osConfig ? null,
      ...
    }:
    let
      cfg = config.vanixiets.tern;
      record =
        if osConfig == null then null else flake.lib.tern.hosts.${osConfig.networking.hostName} or null;
      viewer = record != null && record.viewer;
      sessionHost = record != null && record.sessionHost != null;
      inherit (pkgs.stdenv.hostPlatform) isDarwin;
      home = config.home.homeDirectory;
      support = "${home}/Library/Application Support/Tern";
      readOnlyPath =
        type: default: description:
        lib.mkOption {
          inherit type default description;
          readOnly = true;
        };
    in
    {
      imports = [ managedConfigsModule ];

      options.vanixiets.tern = {
        configDir = readOnlyPath lib.types.str (
          if isDarwin then support else "${config.xdg.configHome}/tern"
        ) "Tern's configuration directory, holding settings.json and plugins/.";
        stateDir = readOnlyPath lib.types.str (
          if isDarwin then support else "${config.xdg.stateHome}/tern"
        ) "Tern's state directory, holding a session host's host key.";
        cacheDir = readOnlyPath (lib.types.nullOr lib.types.str) (
          if isDarwin then "${home}/Library/Caches/Tern" else "${config.xdg.cacheHome}/tern"
        ) "Tern's cache directory; null where it has not been observed.";
        carlyDir = readOnlyPath (lib.types.nullOr lib.types.str) (
          if isDarwin then "${support}/carly" else "${config.xdg.cacheHome}/tern/carly"
        ) "Carly's data directory; null where it has not been observed.";
        fontSize = lib.mkOption {
          type = lib.types.ints.positive;
          default = 15;
          description = "Tern's font_size on this host.";
        };
        plugins = lib.mkOption {
          type = lib.types.attrsOf lib.types.path;
          default = { };
          description = "Plugins linked into <configDir>/plugins/<name>.";
        };
      };

      config = lib.mkIf viewer {
        managedConfigs.tern = {
          format = "json";
          target = "${cfg.configDir}/settings.json";
          settings = {
            theme = "System";
            tabs = "Vertical";
            prompt_style = "starship";
            prompt_parts = {
              palette = "catppuccin";
              layout = {
                left = [
                  "dir"
                  "vcs"
                  "go_version"
                  "node_version"
                  "virtualenv"
                  "rust_version"
                  "command_execution_time"
                  "background_jobs"
                  "direnv"
                  "vi_mode"
                  "context"
                  "kubecontext"
                ];
                right = [ ];
              };
            };
            git = {
              diff_wrap = true;
              path_tree = true;
            };
            carly.model = "@default";
            agents.notify_turn_finished = true;
            font_size = cfg.fontSize;
          }
          // lib.optionalAttrs sessionHost { shell = "fish"; };
          appOwned = [
            "file_tree.width"
            "git.inspector_width"
          ];
        };

        home.file = lib.mapAttrs' (
          name: source:
          lib.nameValuePair "${lib.removePrefix "${home}/" cfg.configDir}/plugins/${name}" { inherit source; }
        ) cfg.plugins;

        # Literal profile paths: the package would put Tern in this closure.
        xdg.desktopEntries.Tern = lib.mkIf (!isDarwin) {
          name = "Tern";
          exec = "/nix/var/nix/profiles/tern/bin/tern";
          terminal = false;
          categories = [
            "System"
            "TerminalEmulator"
          ];
          # Hidden until tern-install has filled the profile.
          settings.TryExec = "/nix/var/nix/profiles/tern/bin/tern";
        };
        home.sessionPath = lib.mkIf (!isDarwin) [ "/nix/var/nix/profiles/tern/bin" ];
      };
    };
}
