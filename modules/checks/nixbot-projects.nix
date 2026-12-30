# checks.x86_64-linux.nixbot-projects: the statement nixbot's unit runs before
# each start (flake.lib.nixbotProjectsSql), on nixbot's own schema. Whatever the
# web page's switch left, a held project ends as flake.lib.nixbotProjects says
# and every other one as it was. Each mutant of the statement must end
# otherwise.
{
  self,
  inputs,
  ...
}:
{
  perSystem =
    {
      lib,
      pkgs,
      system,
      ...
    }:
    let
      postgresql = self.nixosConfigurations.magnetite.config.services.postgresql.package;
      # GitHub's repository ids: ironstar, vanixiets, kinestar and totum.
      ironstar = "1118588280";
      vanixiets = "807284872";
      kinestar = "1517474063";
      totum = "1517553883";
      sql = self.lib.nixbotProjectsSql lib self.lib.nixbotProjects;
      without =
        from: to:
        assert lib.assertMsg (lib.hasInfix from sql) "nixbot-projects: no `${from}` to replace";
        builtins.replaceStrings [ from ] [ to ] sql;
      mutants = {
        ironstar-off = without "('${ironstar}', true)" "('${ironstar}', false)";
        ironstar-forgotten = without "'${ironstar}'" "'0'";
        kinestar-off = without "('${kinestar}', true)" "('${kinestar}', false)";
        totum-off = without "('${totum}', true)" "('${totum}', false)";
        vanixiets-built = without "('${vanixiets}', false)" "('${vanixiets}', true)";
        every-project = without "AND forge_repo_id = held.id" "";
        any-forge = without "forge = 'github' AND " "";
        new-database = without "\\if :migrated" "\\if true";
      };
      files = lib.mapAttrs (name: pkgs.writeText "nixbot-projects-${name}.sql");
    in
    {
      testSizes.checks = lib.optionalAttrs (system == "x86_64-linux") {
        nixbot-projects.class = "small";
      };
      checks = lib.optionalAttrs (system == "x86_64-linux") {
        nixbot-projects =
          pkgs.runCommand "nixbot-projects"
            {
              nativeBuildInputs = [
                postgresql
                pkgs.postgresqlTestHook
              ];
              meta.description = "behavioural check: which repositories nixbot builds after each start, on nixbot's own schema";
              rows = ''
                INSERT INTO projects (forge, forge_repo_id, owner, name, url, default_branch, enabled) VALUES
                ('github', '${ironstar}', 'o', 'ironstar', 'u', 'main', false),
                ('github', '${vanixiets}', 'o', 'vanixiets', 'u', 'main', true),
                ('github', '${kinestar}', 'o', 'kinestar', 'u', 'main', false),
                ('github', '${totum}', 'o', 'totum', 'u', 'main', false),
                ('github', '3', 'o', 'on', 'u', 'main', true),
                ('github', '4', 'o', 'off', 'u', 'main', false),
                ('gitea', '${ironstar}', 'o', 'elsewhere', 'u', 'main', false);
              '';
              expected = "elsewhere=false ironstar=true kinestar=true off=false on=true totum=true vanixiets=false";
              passAsFile = [ "rows" ];
              postgresqlTestUserOptions = "LOGIN SUPERUSER";
            }
            ''
              runHook preCheck
              query() { psql -X -q -A -t -v ON_ERROR_STOP=1 "$@"; }
              # What one start leaves, first on a database without tables.
              start() {
                query -c 'DROP SCHEMA public CASCADE' -c 'CREATE SCHEMA public' 2>/dev/null
                query -f "$1" 2>/dev/null || { echo "refused on a new database"; return; }
                for m in ${inputs.nixbot}/nixbot/nixbot/migrations/*.sql; do query -1 -f "$m"; done
                query -f "$rowsPath"
                query -f "$1"
                query -c "SELECT string_agg(name || '=' || enabled, ' ' ORDER BY name) FROM projects"
              }
              got=$(start ${pkgs.writeText "nixbot-projects.sql" sql})
              echo "$got"
              [ "$got" = "$expected" ]
              ${lib.concatStrings (
                lib.mapAttrsToList (name: file: ''
                  got=$(start ${file})
                  echo "${name}: $got"
                  if [ "$got" = "$expected" ]; then
                    echo "FAIL: the mutant ${name} passes" >&2
                    exit 1
                  fi
                '') (files mutants)
              )}
              runHook postCheck
              touch "$out"
            '';
      };
    };
}
