# The gate checks of web-service reach: the judge of flake.lib.webReach over
# fixtures, and the two alert rules over the probe's series, rendered with a
# fixture service because they are absent while no `mesh` service exists.
{ self, lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    let
      certified = proxyPass: {
        enableACME = true;
        forceSSL = true;
        serverName = null;
        serverAliases = [ ];
        locations."/" = {
          inherit proxyPass;
          extraConfig = "";
        };
      };
      valid = {
        "app.test" = certified "http://127.0.0.1:9000" // {
          extraConfig = self.lib.webReach.guardFor [ ];
        };
        "hook.test" = certified "http://127.0.0.1:9003" // {
          extraConfig = self.lib.webReach.guardFor hook.publicRequests;
        };
        "open.test" = certified "http://127.0.0.1:9001";
        "scrape-loopback".locations."/metrics".proxyPass = "http://unix:/run/open/web.sock";
      };
      hook = {
        reach = "mesh";
        publicRequests = [ "POST /hook" ];
      };
      services = {
        "app.test" = {
          reach = "mesh";
          publicRequests = [ ];
        };
        "hook.test" = hook;
        "open.test" = {
          reach = "everyone";
          publicRequests = [ ];
        };
      };

      rulesYaml =
        (self.lib.fleetAlertRules {
          inherit lib;
          meshWebServices."app.test" = {
            host = "magnetite";
            reach = "mesh";
          };
        }).yaml;
      annotationsOf =
        alert:
        (lib.findFirst (r: r.alert == alert) null (lib.head (builtins.fromJSON rulesYaml).groups).rules)
        .annotations;
      reach =
        way: answer:
        ''vanixiets_web_reach{host_name="cinnabar",site="app.test",way="${way}",answer="${answer}"}'';
      record =
        value: ''vanixiets_web_reach_record{host_name="cinnabar",site="app.test",record="${value}"}'';
      healthy = {
        ${reach "ipv4" "refused"} = "1x30";
        ${reach "ipv4" "served"} = "0x30";
        ${reach "ipv4" "none"} = "0x30";
        ${reach "mesh" "served"} = "1x30";
        ${reach "mesh" "refused"} = "0x30";
        ${record "own"} = "1x30";
        ${record "other"} = "0x30";
      };
      case = name: changed: firing: {
        inherit name;
        interval = "1m";
        input_series = lib.mapAttrsToList (series: values: { inherit series values; }) (healthy // changed);
        alert_rule_test =
          lib.mapAttrsToList
            (alert: severity: {
              eval_time = "20m";
              alertname = alert;
              exp_alerts = lib.optional (alert == firing) {
                exp_labels = {
                  host_name = "cinnabar";
                  site = "app.test";
                  inherit severity;
                };
                exp_annotations = annotationsOf alert;
              };
            })
            {
              MeshServiceOpen = "critical";
              MeshServiceUnproven = "warning";
            };
      };
      testOf =
        name: yaml:
        pkgs.writeText "web-reach-${name}-test.yaml" (
          builtins.toJSON {
            rule_files = [ "${pkgs.writeText "web-reach-${name}-rules.yaml" yaml}" ];
            evaluation_interval = "1m";
            tests = [
              (case "a refused stranger and a served member" { } null)
              (case "a served stranger" { ${reach "ipv4" "served"} = "1x30"; } "MeshServiceOpen")
              (case "a record naming another address" { ${record "other"} = "1x30"; } "MeshServiceOpen")
              (case "no answer" { ${reach "ipv4" "none"} = "1x30"; } "MeshServiceUnproven")
              (case "a refused member" { ${reach "mesh" "refused"} = "1x30"; } "MeshServiceUnproven")
            ];
          }
        );
      # The rules with one label matcher selecting nothing, as it stands in
      # their JSON text.
      without =
        from: to:
        let
          mutant = builtins.replaceStrings [ from ] [ to ] rulesYaml;
        in
        assert lib.assertMsg (mutant != rulesYaml) "web-reach-rules: the mutant of ${from} changes nothing";
        mutant;
    in
    {
      testSizes.checks = lib.optionalAttrs (system == "x86_64-linux") {
        web-reach-obligations.class = "small";
        web-reach-rules = {
          class = "medium";
          measured = false;
        };
      };
      checks = lib.optionalAttrs (system == "x86_64-linux") {
        web-reach-obligations = self.lib.mkJudgeCheck pkgs {
          name = "web-reach-obligations";
          judge =
            {
              virtualHosts,
              httpConfig ? self.lib.webReach.framePolicy + self.lib.webReach.outsideMesh,
              ...
            }:
            self.lib.webReach.problems { inherit services virtualHosts httpConfig; };
          cases = {
            accepted = {
              virtualHosts = valid;
              problems = 0;
            };
            refusalMissing = {
              virtualHosts = lib.recursiveUpdate valid { "app.test".extraConfig = "access_log off;"; };
              problems = 1;
            };
            refusalNotFirst = {
              virtualHosts = lib.recursiveUpdate valid {
                "app.test".extraConfig = "return 200;\n" + self.lib.webReach.guardFor [ ];
              };
              problems = 1;
            };
            undeclaredRequest = {
              virtualHosts = lib.recursiveUpdate valid {
                "app.test".extraConfig = self.lib.webReach.guardFor hook.publicRequests;
              };
              problems = 1;
            };
            declaredRequestRefused = {
              virtualHosts = lib.recursiveUpdate valid {
                "hook.test".extraConfig = self.lib.webReach.guardFor [ ];
              };
              problems = 1;
            };
            outsideUndefined = {
              virtualHosts = valid;
              httpConfig =
                self.lib.webReach.framePolicy + "geo $realip_remote_addr $vanixiets_outside_mesh { default 0; }";
              problems = 1;
            };
            framePolicyMissing = {
              virtualHosts = valid;
              httpConfig = self.lib.webReach.outsideMesh;
              problems = 1;
            };
            certificateWithoutEntry = {
              virtualHosts = valid // {
                "forgotten.test" = certified "http://127.0.0.1:9002";
              };
              problems = 1;
            };
            sharedBackend = {
              virtualHosts = lib.recursiveUpdate valid {
                "open.test".locations."/app/".extraConfig = "proxy_pass http://localhost:9000/;";
              };
              problems = 1;
            };
          };
        };

        web-reach-rules =
          pkgs.runCommand "web-reach-rules" { nativeBuildInputs = [ pkgs.prometheus.cli ]; }
            ''
              promtool test rules ${testOf "deployed" rulesYaml}
              for mutant in \
                ${testOf "served-ignored" (without ''answer=\"served\"'' ''answer=\"absent\"'')} \
                ${testOf "record-ignored" (without ''record=\"other\"'' ''record=\"absent\"'')}; do
                if promtool test rules "$mutant" > mutant.log 2>&1; then
                  echo "web-reach-rules: promtool accepted the mutant $mutant" >&2
                  exit 1
                fi
                grep -q 'alertname: MeshServiceOpen' mutant.log || { cat mutant.log; exit 1; }
              done
              touch $out
            '';
      };
    };
}
