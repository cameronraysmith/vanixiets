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
        any-branch = without "event[\"branch\"] == \"main\" and " "";
        unsettled = without "at <= until" "at <= now";
        stacks-unknown = without "if STACK in line:" "if False:";
        unread-uncounted = without "{len(unread)}" "0";
      };
      rulesYaml = (self.lib.fleetAlertRules { inherit lib; }).yaml;
      alert = "MainMovedOutsideQueue";
      labels = {
        host_name = "magnetite";
        repository = "acme/served";
        commit = "c";
      };
      at = eval_time: exp_alerts: {
        inherit eval_time exp_alerts;
        alertname = alert;
      };
      test = pkgs.writeText "queue-bypass-test.yaml" (
        builtins.toJSON {
          rule_files = [ "${pkgs.writeText "queue-bypass-rules.yaml" rulesYaml}" ];
          evaluation_interval = "1m";
          tests = [
            {
              interval = "1m";
              input_series = [
                {
                  series = "${queueBypassProbe.seriesName}{${
                    lib.concatStringsSep "," (lib.mapAttrsToList (k: v: "${k}=\"${v}\"") labels)
                  }}";
                  values = "0x1500";
                }
              ];
              alert_rule_test = [
                (at "23h" [
                  {
                    exp_labels = labels // {
                      severity = "warning";
                    };
                    exp_annotations =
                      (lib.findFirst (r: r.alert == alert) null (lib.head (builtins.fromJSON rulesYaml).groups).rules)
                      .annotations;
                  }
                ])
                (at "24h10m" [ ])
              ];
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
