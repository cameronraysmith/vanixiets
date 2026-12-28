# tag-push-probe over planted journals, and TagPushed over its series.
# Each mutant of the program must change what it writes.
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
      inherit (self.lib) tagPushProbe;
      source = builtins.readFile ../../pkgs/by-name/tag-push-probe/tag_push_probe.py;
      without =
        from: to:
        assert lib.assertMsg (lib.hasInfix from source) "tag-push: no `${from}` to replace";
        lib.getExe (
          self'.packages.tag-push-probe.override {
            programText = builtins.replaceStrings [ from ] [ to ] source;
          }
        );
      mutants = {
        every-push = without "event.get(\"tag\")" "event[\"branch\"]";
        forgotten = without "in state[\"tags\"] if" "in [] if";
        unread-uncounted = without "{len(unread)}" "0";
        unquoted = without "tag.replace('\"', '\\\\\"')" "tag";
      };
      rulesYaml = (self.lib.fleetAlertRules { inherit lib; }).yaml;
      labels = {
        repository = "acme/tagged";
        tag = "v1";
        host_name = "magnetite";
        commit = "c";
      };
      rule =
        lib.findFirst (r: r.alert == "TagPushed") null
          (lib.head (builtins.fromJSON rulesYaml).groups).rules;
      test = pkgs.writeText "tag-push-test.yaml" (
        builtins.toJSON {
          rule_files = [ "${pkgs.writeText "tag-push-rules.yaml" rulesYaml}" ];
          evaluation_interval = "1m";
          tests = [
            {
              interval = "1m";
              input_series = [
                {
                  series = "${tagPushProbe.seriesName}{${
                    lib.concatStringsSep "," (lib.mapAttrsToList (k: v: "${k}=\"${v}\"") labels)
                  }}";
                  values = "0x1500";
                }
              ];
              alert_rule_test = [
                {
                  eval_time = "23h";
                  alertname = "TagPushed";
                  exp_alerts = [
                    {
                      exp_labels = labels // {
                        severity = "warning";
                      };
                      exp_annotations = rule.annotations;
                    }
                  ];
                }
                {
                  eval_time = "24h10m";
                  alertname = "TagPushed";
                  exp_alerts = [ ];
                }
              ];
            }
          ];
        }
      );
    in
    {
      testSizes.checks = lib.optionalAttrs (system == "x86_64-linux") {
        tag-push = {
          class = "medium";
          measured = false;
        };
      };
      checks = lib.optionalAttrs (system == "x86_64-linux") {
        tag-push =
          pkgs.runCommand "tag-push"
            {
              nativeBuildInputs = [
                pkgs.prometheus.cli
                pkgs.python3
              ];
              passthru.mutants = mutants;
            }
            ''
              promtool test rules ${test}
              python3 ${./tag-push/rehearse.py} ${lib.getExe self'.packages.tag-push-probe} ${lib.concatStringsSep " " (lib.attrValues mutants)}
              touch $out
            '';
      };
    };
}
