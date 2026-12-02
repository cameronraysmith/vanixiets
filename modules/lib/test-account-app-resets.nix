# flake.testAccountAppResets: per application, the state test-account-reset
# (pkgs/by-name/test-account-reset) removes from a test account to bring the
# application back to a fresh start. Each entry is declared beside its
# feature, as Raycast's is in home/mac-defaults/raycast-reset.nix. A path is
# relative to the account's home and names something below it: a path with
# an empty, `.` or `..` component (so also "" and an absolute path), a
# newline or another control character throws when the table is read, naming
# the entry and the path.
{ lib, ... }:
let
  inherit (lib) types;
  strings = lib.mkOption {
    type = types.listOf types.str;
    default = [ ];
  };
in
{
  options.flake.testAccountAppResets = lib.mkOption {
    type = types.attrsOf (
      types.submodule (
        { name, ... }:
        {
          options = {
            bundleIds = strings // {
              description = "Bundle identifiers: a running process of one refuses the reset. The reset leaves their privacy grants alone.";
            };
            appPaths = lib.mkOption {
              type = types.listOf (types.strMatching "/.+\\.app");
              default = [ ];
              description = "The application bundles of the entry; a process running from one under the account refuses the reset. Spotlight's bundles for bundleIds are searched as well.";
            };
            domains = strings // {
              description = "Preference domains deleted with `defaults delete`.";
            };
            paths = lib.mkOption {
              type = types.listOf types.str;
              default = [ ];
              apply =
                paths:
                let
                  escapes =
                    p:
                    builtins.match "[^[:cntrl:]]*" p == null
                    || lib.any (
                      c:
                      lib.elem c [
                        ""
                        "."
                        ".."
                      ]
                    ) (lib.splitString "/" p);
                  bad = lib.filter escapes paths;
                in
                if bad == [ ] then
                  paths
                else
                  throw "flake.testAccountAppResets.${name}.paths: ${
                    lib.concatMapStringsSep ", " builtins.toJSON bad
                  } is not a path below the home (empty, absolute, with an empty, . or .. component, or with a control character)";
              description = "Paths relative to the home, each removed.";
            };
            keychainServices = strings // {
              description = "Generic-password services deleted from the account's login keychain.";
            };
            symbolicHotKeys = lib.mkOption {
              type = types.listOf types.ints.unsigned;
              default = [ ];
              description = "Keys of com.apple.symbolichotkeys AppleSymbolicHotKeys the application changes, each removed.";
            };
          };
        }
      )
    );
    default = { };
    description = "Per application, the state test-account-reset removes from a test account.";
  };
}
