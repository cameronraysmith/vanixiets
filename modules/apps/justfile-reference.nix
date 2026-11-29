# nix run .#justfile-reference -- [page]: the recipe reference page generated
# from `just --dump` of the justfile in the current directory; `just docs
# reference` writes it to packages/docs/src/content/docs/reference/justfile-recipes.md.
{ ... }:
{
  perSystem =
    { config, lib, ... }:
    {
      apps.justfile-reference = {
        type = "app";
        program = lib.getExe config.packages.justfile-reference;
        meta.description = "Generate the justfile recipe reference page from just --dump";
      };
    };
}
