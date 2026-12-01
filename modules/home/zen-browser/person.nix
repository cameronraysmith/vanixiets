# A person's Zen choices, declared by the feature that reads them and merged
# into the flake.users submodule; values live in
# home/users/<account>/zen-browser.nix. attrsOf cannot type its keys, so the
# apply asserts the add-on id keys and refuses identity, sync and credential
# prefs, naming the account, the field and the key.
{ lib, ... }:
let
  inherit (lib) types;

  amoId = "[{][0-9a-fA-F-]{36}[}]|[A-Za-z0-9._+-]+@[A-Za-z0-9.-]+";

  refused =
    pref:
    lib.hasPrefix "services.sync." pref
    || lib.hasPrefix "identity." pref
    || (lib.hasPrefix "signon." pref && pref != "signon.rememberSignons")
    || lib.any (word: lib.hasInfix word (lib.toLower pref)) [
      "token"
      "password"
      "secret"
    ];

  engine = types.submodule {
    options = {
      name = lib.mkOption {
        type = types.str;
        description = "The engine's display name.";
      };
      url = lib.mkOption {
        type = types.str;
        description = "The search URL, with {searchTerms} where the query goes.";
      };
      alias = lib.mkOption {
        type = types.nullOr types.str;
        default = null;
        description = "The keyword that selects the engine in the address bar.";
      };
    };
  };

  container = types.submodule {
    options = {
      id = lib.mkOption {
        type = types.ints.positive;
        description = "The container's userContextId.";
      };
      color = lib.mkOption {
        type = types.enum [
          "blue"
          "turquoise"
          "green"
          "yellow"
          "orange"
          "red"
          "pink"
          "purple"
          "toolbar"
        ];
        description = "The container's colour.";
      };
      icon = lib.mkOption {
        type = types.enum [
          "briefcase"
          "cart"
          "circle"
          "dollar"
          "fence"
          "fingerprint"
          "gift"
          "vacation"
          "food"
          "fruit"
          "pet"
          "tree"
          "chill"
        ];
        description = "The container's icon.";
      };
    };
  };

  space = types.submodule {
    options = {
      id = lib.mkOption {
        type = types.strMatching "[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}";
        description = "The workspace's stored UUID, lowercase and without braces.";
      };
      icon = lib.mkOption {
        type = types.nullOr types.str;
        default = null;
        description = "The workspace's emoji or icon URI.";
      };
      position = lib.mkOption {
        type = types.ints.unsigned;
        default = 1000;
        description = "The workspace's position in the sidebar.";
      };
      container = lib.mkOption {
        type = types.nullOr types.ints.positive;
        default = null;
        description = "The container the workspace opens tabs in.";
      };
    };
  };

  shortcut = types.submodule {
    options = {
      id = lib.mkOption {
        type = types.str;
        description = "The id of the <key> element, as customKeys.json lists it.";
      };
      key = lib.mkOption {
        type = types.nullOr types.str;
        default = null;
        description = "The character key.";
      };
      modifiers = lib.mkOption {
        type = types.listOf (
          types.enum [
            "accel"
            "alt"
            "control"
            "meta"
            "shift"
          ]
        );
        default = [ ];
        description = "The modifier keys held with the key.";
      };
      disabled = lib.mkOption {
        type = types.bool;
        default = false;
        description = "Whether the shortcut is unbound.";
      };
    };
  };

  zenBrowser = types.submodule {
    options = {
      extensions = lib.mkOption {
        type = types.attrsOf (types.strMatching "[a-z0-9][a-z0-9-]*");
        default = { };
        description = "Add-ons beyond the baseline: the AMO slug, keyed by add-on id.";
      };
      settings = lib.mkOption {
        type = types.attrsOf (
          types.oneOf [
            types.bool
            types.int
            types.str
          ]
        );
        default = { };
        description = "Prefs written to user.js.";
      };
      search = {
        default = lib.mkOption {
          type = types.nullOr types.str;
          default = null;
          description = "The default engine's id.";
        };
        aliases = lib.mkOption {
          type = types.attrsOf types.str;
          default = { };
          description = "Keywords for built-in engines, keyed by engine id.";
        };
        hidden = lib.mkOption {
          type = types.listOf types.str;
          default = [ ];
          description = "Built-in engine ids hidden from the search bar.";
        };
        engines = lib.mkOption {
          type = types.attrsOf engine;
          default = { };
          description = "Engines the person adds, keyed by engine id.";
        };
      };
      containers = lib.mkOption {
        type = types.attrsOf container;
        default = { };
        description = "Containers, keyed by name.";
      };
      spaces = lib.mkOption {
        type = types.attrsOf space;
        default = { };
        description = "Workspaces, keyed by name, each under the id Zen stores it with; a workspace stored without braces cannot be declared, because the writer adds them.";
      };
      keyboardShortcuts = lib.mkOption {
        type = types.listOf shortcut;
        default = [ ];
        description = "Shortcut bindings upserted into customKeys.json.";
      };
      userChrome = lib.mkOption {
        type = types.lines;
        default = "";
        description = "The profile's chrome/userChrome.css.";
      };
      homepage = lib.mkOption {
        type = types.nullOr types.str;
        default = null;
        description = "The start page; non-null also makes the browser open it at start.";
      };
    };
  };
in
{
  options.flake.users = lib.mkOption {
    type = types.attrsOf (
      types.submodule (
        { name, ... }:
        {
          options.zenBrowser = lib.mkOption {
            type = zenBrowser;
            default = { };
            apply =
              v:
              let
                where = "flake.users.${name}.zenBrowser";
                badIds = lib.filter (k: builtins.match amoId k == null) (lib.attrNames v.extensions);
                badPrefs = lib.filter refused (lib.attrNames v.settings);
              in
              assert lib.assertMsg (
                badIds == [ ]
              ) "${where}.extensions.${lib.head badIds}: not an AMO add-on id ({uuid} or name@domain)";
              assert lib.assertMsg (
                badPrefs == [ ]
              ) "${where}.settings.${lib.head badPrefs}: identity, sync and credential prefs are refused";
              v;
            description = "This person's Zen choices, written at mkOverride 900 over the zen-browser baseline in each home whose attachment sets zenBrowser.";
          };
        }
      )
    );
  };

  config.flake.lib.zenBrowserRefusedPref = refused;
}
