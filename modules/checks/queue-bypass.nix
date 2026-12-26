# queue-bypass-probe over planted journals, and MainMovedOutsideQueue over its
# series. Each mutant of the program must change what it writes.
{ self, lib, ... }:
{
  perSystem =
    {
      pkgs,
      self',
      system,
      ...
    }:
    let
      inherit (self.lib) queueBypassProbe;
      source = builtins.readFile ../../pkgs/by-name/queue-bypass-probe/queue_bypass_probe.py;
      without =
        from: to:
        assert lib.assertMsg (lib.hasInfix from source) "queue-bypass: no `${from}` to replace";
        lib.getExe (
          self'.packages.queue-bypass-probe.override {
            programText = builtins.replaceStrings [ from ] [ to ] source;
          }
        );
      mutants = {
        before-first-landing = without "elif repository in state[\"served\"]:" "else:";
        pull-requests-too = without "event[\"pr\"] is None and " "";
        any-branch = without "tag is None and event[\"branch\"] == \"main\"" "tag is None";
        tag-as-branch = without "tag is None and event[\"branch\"]" "event[\"branch\"]";
        tags-everywhere = without " and repository in tagged" "";
        tags-forgotten = without "state.get(\"tags\", [])" "[]";
        unsettled = without "at <= until" "at <= now";
        stacks-unknown = without "if STACK in line:" "if False:";
        unread-uncounted = without "{len(unread)}" "0";
      };
      rulesYaml = (self.lib.fleetAlertRules { inherit lib; }).yaml;
      # Both alerts judge the age of a series; the test gives each its labels.
      ages = {
        MainMovedOutsideQueue = {
          series = queueBypassProbe.seriesName;
          labels.repository = "acme/served";
        };
        TagPushed = {
          series = queueBypassProbe.tagSeriesName;
          labels = {
            repository = "acme/served";
            tag = "v1";
          };
        };
      };
      labelsOf =
        case:
        case.labels
        // {
          host_name = "magnetite";
          commit = "c";
        };
      test = pkgs.writeText "queue-bypass-test.yaml" (
        builtins.toJSON {
          rule_files = [ "${pkgs.writeText "queue-bypass-rules.yaml" rulesYaml}" ];
          evaluation_interval = "1m";
          tests = [
            {
              interval = "1m";
              input_series = lib.mapAttrsToList (_: case: {
                series = "${case.series}{${
                  lib.concatStringsSep "," (lib.mapAttrsToList (k: v: "${k}=\"${v}\"") (labelsOf case))
                }}";
                values = "0x1500";
              }) ages;
              alert_rule_test = lib.concatLists (
                lib.mapAttrsToList (alertname: case: [
                  {
                    eval_time = "23h";
                    inherit alertname;
                    exp_alerts = [
                      {
                        exp_labels = labelsOf case // {
                          severity = "warning";
                        };
                        exp_annotations =
                          (lib.findFirst (r: r.alert == alertname) null (lib.head (builtins.fromJSON rulesYaml).groups).rules)
                          .annotations;
                      }
                    ];
                  }
                  {
                    eval_time = "24h10m";
                    inherit alertname;
                    exp_alerts = [ ];
                  }
                ]) ages
              );
            }
          ];
        }
      );
    in
    {
      testSizes.checks = lib.optionalAttrs (system == "x86_64-linux") {
        queue-bypass = {
          class = "medium";
          measured = false;
        };
      };
      checks = lib.optionalAttrs (system == "x86_64-linux") {
        queue-bypass =
          pkgs.runCommand "queue-bypass"
            {
              nativeBuildInputs = [
                pkgs.prometheus.cli
                pkgs.python3
              ];
              passthru.mutants = mutants;
            }
            ''
              promtool test rules ${test}
              python3 ${./queue-bypass/rehearse.py} ${lib.getExe self'.packages.queue-bypass-probe} ${lib.concatStringsSep " " (lib.attrValues mutants)}
              touch $out
            '';
      };
    };
}
