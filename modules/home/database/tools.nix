{ ... }:
{
  flake.modules.homeManager.database =
    { pkgs, ... }:
    {
      home.packages = with pkgs; [
        datafusion-cli
        duckdb
        turso
        pgcli
        postgresql
        sqlite
        supabase-cli
        turso-cli
      ];
    };
}
