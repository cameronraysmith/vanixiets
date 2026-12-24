# A person's Mac preferences, declared by the feature that reads them and
# merged into the flake.users submodule; values live in
# home/users/<account>/mac-defaults.nix.
{ config, lib, ... }:
let
  # A TN2450 keyboard-page usage (0x700000000 + usage, usage at most 0xFF)
  # or Fn (0xFF00000003), the values macOS stores for a modifier mapping.
  hidUsage =
    lib.types.addCheck lib.types.int (v: (v >= 30064771072 && v <= 30064771327) || v == 1095216660483)
    // {
      description = "TN2450 keyboard-page usage (0x700000000 + usage ≤ 0xFF) or Fn (0xFF00000003)";
    };
  pair = lib.types.submodule {
    options = {
      Src = lib.mkOption {
        type = hidUsage;
        description = "The key pressed, stored as HIDKeyboardModifierMappingSrc.";
      };
      Dst = lib.mkOption {
        type = hidUsage;
        description = "The key it acts as, stored as HIDKeyboardModifierMappingDst.";
      };
    };
  };
in
{
  options.flake.users = lib.mkOption {
    type = lib.types.attrsOf (
      lib.types.submodule {
        options.macDefaults = {
          dockApps = lib.mkOption {
            type = lib.types.nullOr (
              lib.types.listOf (lib.types.enum (lib.attrNames config.flake.lib.macApplications))
            );
            default = null;
            description = "This person's Dock applications, in order, by flake.lib.macApplications name; null means flake.lib.macDockDefaultApps, read only through flake.lib.dockAppsOf. Every Mac the person is attached to installs their cask providers.";
          };
          preferences = lib.mkOption {
            type = lib.types.deferredModule;
            default = { };
            example = lib.literalExpression "{ NSGlobalDomain.KeyRepeat = 6; }";
            description = "This person's values in the option space of home-manager's targets.darwin.defaults, written at mkOverride 900 over the mac-defaults baseline; a key defined as null is left unwritten.";
          };
          raycastIgnore = lib.mkOption {
            type = lib.types.bool;
            default = false;
            description = "Whether this person's homes on every Mac they are attached to keep build and log folders out of Raycast's file search; turns on the home option vanixiets.raycastIgnore.enable at mkOverride 900.";
          };
          keyboardModifierMappings = lib.mkOption {
            type = lib.types.attrsOf (lib.types.listOf pair);
            default = { };
            apply =
              v:
              let
                misnamed = lib.filter (n: builtins.match "[0-9]+-[0-9]+-0" n == null) (lib.attrNames v);
              in
              if misnamed == [ ] then
                v
              else
                throw "macDefaults.keyboardModifierMappings: ${lib.concatStringsSep ", " misnamed} is not named \"<VendorID>-<ProductID>-0\" in decimal";
            example = lib.literalExpression ''{ "12951-6505-0" = [ { Src = 30064771296; Dst = 30064771299; } ]; }'';
            description = "This person's modifier remaps per keyboard, keyed as macOS names the device and with the pairs in the order macOS stores them; written to NSGlobalDomain's com.apple.keyboard.modifiermapping.<key> in the current-host store of every Mac the person is attached to. No baseline.";
          };
        };
      }
    );
  };
}
