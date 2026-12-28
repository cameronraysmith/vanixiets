{ ... }:
{
  flake.modules.homeManager.languages =
    { pkgs, ... }:
    let
      python = pkgs.python3.withPackages (
        ps: with ps; [
          duckdb
          huggingface-hub
          pip
          trafilatura
        ]
      );
    in
    {
      programs = {
        uv.enable = true;
        ruff.enable = true;
        pylint = {
          enable = true;
          package = pkgs.pylint;
        };
      };

      home.packages = with pkgs; [
        dotnet-sdk # for fable transpiler
        pixi
        poethepoet
        pydeps
        python
      ];
    };
}
