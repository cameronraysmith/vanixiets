# The prose gate as a commit hook, for a project that sets
# perSystem.proseGate.enable; it needs the git-hooks flake module.
{ flake-parts-lib, lib, ... }:
{
  options.perSystem = flake-parts-lib.mkPerSystemOption (
    { config, self', ... }:
    let
      cfg = config.proseGate;
    in
    {
      options.proseGate = {
        enable = lib.mkEnableOption "the commit hook that refuses stock phrases and long sentences on added or edited lines";
        package = lib.mkOption {
          type = lib.types.package;
          default = self'.packages.prose-gate;
          defaultText = lib.literalExpression "self'.packages.prose-gate";
          description = "The prose-gate package the hook runs.";
        };
      };

      # The gate judges only the files prek names, so a filter here would leave
      # files unjudged without a sign.
      config = lib.mkIf cfg.enable {
        pre-commit.settings.hooks.prose-gate = {
          enable = true;
          name = "prose-gate";
          entry = "${lib.getExe cfg.package} --hook";
          pass_filenames = true;
          verbose = true;
          after = [ "comment-gate" ];
        };
      };
    }
  );
}
