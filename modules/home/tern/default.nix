# Tern's viewer aspect: its runtime paths as read-only options and its
# settings.json as a managed file, since Tern saves by rename and would
# replace a store symlink. Every primary attachment's home imports it; it
# takes effect where flake.lib.tern.hosts says viewer, adding shell = fish on
# a session host. A Linux viewer gets the stencil-tern package; on a Mac the
# window is Tern.app, which updates itself and is not installed here.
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
      # Zed's command as the host installs it, for its full path: macOS starts
      # Tern.app without the host's PATH, and Tern then finds no bare name. On a
      # Mac programs.zed-editor has no package, because Homebrew brings the app.
      zed = config.programs.zed-editor;
      editor =
        if !zed.enable then
          null
        else if isDarwin then
          pkgs.zeditor
        else
          zed.package;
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
            }
            // lib.optionalAttrs (editor != null) { external_editor = lib.getExe editor; };
            carly.model = "@default";
            # Typed agent commands such as claude and agy open in Tern's chat.
            agents.auto_acp = true;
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

        home.packages = lib.mkIf (!isDarwin) [ pkgs.stencil-tern ];
        xdg.desktopEntries.Tern = lib.mkIf (!isDarwin) {
          name = "Tern";
          exec = lib.getExe pkgs.stencil-tern;
          icon = pkgs.stencil-tern.appId;
          # The bar and the window switcher find a window's entry by this name.
          settings.StartupWMClass = pkgs.stencil-tern.appId;
          terminal = false;
          categories = [
            "System"
            "TerminalEmulator"
          ];
        };
      };
    };
}
