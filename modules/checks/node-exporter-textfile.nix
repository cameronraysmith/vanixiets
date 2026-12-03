# checks.x86_64-linux.node-exporter-textfile: magnetite's node_exporter
# carries `--collector.textfile.directory` exactly once, on the host's one
# textfile directory, which systemd-tmpfiles creates for node_exporter's
# user, and the memory budget writes its own file there. The collation
# probe that also wrote one is gone: no postgresql-collation unit, timer or
# writer remains, and the collector's sqlquery/postgresql-collation
# receiver feeds metrics/host. The mutant twoDirectories, magnetite with a
# second directory flag, must fail the assertion of
# modules/nixos/node-exporter-textfile.nix, since node_exporter refuses to
# start with the flag repeated.
#
# The build runs the text of magnetite's node-exporter-textfile activation
# entry, its directory swapped for one of the build's own, holding every
# declared writer's file, a writer's `.tmp` file and a file no writer
# declares, with node_exporter's textfile collector reading it: the script
# removes the undeclared file and prints its removal, keeps the others byte
# for byte, and node_exporter's next scrape has the declared series and not
# the removed one's. The mutant cleanupDoesNothing, the same build with the
# entry's text replaced by `true`, must fail on the missing removal.
{ self, lib, ... }:
let
  inherit (self.lib.nodeExporterTextfile) flag;
  magnetite = self.nixosConfigurations.magnetite;
  cfg = magnetite.config;
  directory = cfg.vanixiets.nodeExporter.textfileDirectory;
  node = cfg.services.prometheus.exporters.node;
  execStartOf =
    system: toString system.config.systemd.services.prometheus-node-exporter.serviceConfig.ExecStart;
  flagCount = system: lib.length (lib.splitString flag (execStartOf system)) - 1;
  failingAssertions =
    system: map (a: a.message) (lib.filter (a: !a.assertion) system.config.assertions);
  isOurs = lib.hasPrefix "node-exporter-textfile:";

  twoDirectories = magnetite.extendModules {
    modules = [
      { services.prometheus.exporters.node.extraFlags = [ "${flag}=/run/another-textfile" ]; }
    ];
  };

  writesInto =
    unit: file:
    lib.hasInfix "${directory}/${file}" (toString cfg.systemd.services.${unit}.serviceConfig.ExecStart);

  # The script with its directory taken from the environment, so the build
  # runs it on a directory of its own.
  escapedDirectory = lib.escapeShellArg directory;
  activation = cfg.system.activationScripts.node-exporter-textfile.text;
  cleanup =
    assert lib.assertMsg (lib.hasInfix escapedDirectory activation)
      "node-exporter-textfile check: the activation script does not name ${escapedDirectory}";
    builtins.replaceStrings [ escapedDirectory ] [ ''"$TEXTFILE"'' ] activation;
  declared = cfg.vanixiets.nodeExporter.textfiles;

  clauses = [
    {
      label = "magnetite's node_exporter ExecStart carries ${flag} exactly once";
      holds = flagCount magnetite == 1 && lib.hasInfix "${flag}=${directory}" (execStartOf magnetite);
    }
    {
      label = "magnetite fails no textfile directory assertion";
      holds = !lib.any isOurs (failingAssertions magnetite);
    }
    {
      label = "systemd-tmpfiles creates ${directory} 0755 for node_exporter's user";
      holds =
        let
          rule = cfg.systemd.tmpfiles.settings."10-node-exporter-textfile".${directory}.d;
        in
        rule.user == node.user && rule.group == node.group && rule.mode == "0755";
    }
    {
      label = "the memory budget writes its own file into ${directory}";
      holds = writesInto "magnetite-memory-budget" "magnetite-memory-budget.prom";
    }
    # Collation drift is read by the collector's sqlquery receiver.
    {
      label = "the postgresql-collation probe is gone: no unit, timer or textfile writer, and sqlquery/postgresql-collation feeds metrics/host";
      holds =
        !(cfg.systemd.services ? postgresql-collation)
        && !(cfg.systemd.timers ? postgresql-collation)
        && !(lib.elem "postgresql-collation" cfg.vanixiets.nodeExporter.textfileWriters)
        &&
          lib.elem "sqlquery/postgresql-collation"
            cfg.services.opentelemetry-collector.settings.service.pipelines."metrics/host".receivers;
    }
    {
      label = "mutant twoDirectories (a second ${flag}) fails the assertion";
      holds = flagCount twoDirectories == 2 && lib.any isOurs (failingAssertions twoDirectories);
    }
  ];
  failing = map (c: c.label) (lib.filter (c: !c.holds) clauses);
in
{
  perSystem =
    { pkgs, system, ... }:
    {
      testSizes.checks = lib.optionalAttrs (system == "x86_64-linux") {
        # nixbot has too few runs to class it.
        node-exporter-textfile = {
          class = "medium";
          measured = false;
        };
      };
      checks = lib.optionalAttrs (system == "x86_64-linux") {
        node-exporter-textfile =
          let
            cleanupRun =
              name: script:
              pkgs.runCommand name { nativeBuildInputs = [ pkgs.curl ]; } ''
                fail() { echo "FAIL: $*" >&2; exit 1; }
                export TEXTFILE=$PWD/textfile
                mkdir "$TEXTFILE"
                for file in ${lib.escapeShellArgs declared}; do
                  printf 'vanixiets_test_declared{file="%s"} 1\n' "$file" > "$TEXTFILE/$file"
                done
                printf 'vanixiets_test_undeclared 1\n' > "$TEXTFILE/retired-writer.prom"
                printf 'in flight\n' > "$TEXTFILE/${lib.head declared}.tmp"
                (cd "$TEXTFILE" && sha256sum ${lib.escapeShellArgs declared} ${lib.escapeShellArg "${lib.head declared}.tmp"}) > kept.sha256

                # Its output goes to a file and an exit trap stops it, so a
                # failing run ends instead of holding the build's output open.
                ${lib.getExe' magnetite.pkgs.prometheus-node-exporter "node_exporter"} --web.listen-address=127.0.0.1:19100 \
                  --collector.disable-defaults --collector.textfile --collector.textfile.directory="$TEXTFILE" >exporter.log 2>&1 &
                exporter=$!
                trap 'kill "$exporter" 2>/dev/null || true' EXIT
                scrape() { curl -sf --retry 30 --retry-delay 1 --retry-connrefused http://127.0.0.1:19100/metrics; }
                scrape > before.txt
                grep -qx 'vanixiets_test_undeclared 1' before.txt || fail "node_exporter does not export the planted file"

                (
                  ${script}
                ) > activation.log
                cat activation.log
                grep -qxF "node-exporter-textfile: removed $TEXTFILE/retired-writer.prom, which no writer in vanixiets.nodeExporter.textfileWriters writes" activation.log \
                  || fail "the activation printed no removal of the undeclared file"
                test ! -e "$TEXTFILE/retired-writer.prom" || fail "the undeclared file is still there"
                (cd "$TEXTFILE" && sha256sum --check --status) < kept.sha256 || fail "a declared or .tmp file changed"

                scrape > after.txt
                kill "$exporter"
                wait "$exporter" || true
                if grep -q vanixiets_test_undeclared after.txt; then
                  fail "node_exporter still exports the removed file"
                fi
                for file in ${lib.escapeShellArgs declared}; do
                  grep -qxF "vanixiets_test_declared{file=\"$file\"} 1" after.txt || fail "node_exporter lost $file"
                done
                touch $out
              '';
          in
          assert lib.assertMsg (
            failing == [ ]
          ) "node-exporter-textfile check: ${lib.concatStringsSep "; " failing}";
          pkgs.runCommand "node-exporter-textfile"
            {
              cleanup = cleanupRun "node-exporter-textfile-cleanup" cleanup;
              cleanupDoesNothing = pkgs.testers.testBuildFailure (
                cleanupRun "node-exporter-textfile-cleanup-does-nothing" "true"
              );
              meta.description = "one node_exporter textfile directory per host, a second directory flag rejected, an undeclared textfile removed by activation";
            }
            ''
              grep -F "FAIL: the activation printed no removal of the undeclared file" "$cleanupDoesNothing/testBuildFailure.log"
              echo "mutant cleanupDoesNothing rejected"
              touch $out
            '';
      };
    };
}
