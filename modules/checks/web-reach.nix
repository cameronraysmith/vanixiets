# The gate checks of web-service reach: the judge of flake.lib.webReach over
# fixtures, and the alert rules over the probe's series, rendered with a
# fixture service because two of them are absent while no `mesh` service
# exists.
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
      site = series: ''vanixiets_web_${series}{host_name="cinnabar",site="app.test"}'';
      visit = site "visit_success";
      expiry = site "certificate_expiry_timestamp_seconds";
      days = n: "${toString (n * 86400)}x30";
      reach =
        way: answer:
        ''vanixiets_web_reach{host_name="cinnabar",site="app.test",way="${way}",answer="${answer}"}'';
      record =
        value: ''vanixiets_web_reach_record{host_name="cinnabar",site="app.test",record="${value}"}'';
      signIn =
        outcome:
        ''vanixiets_sign_in_last_hour{host_name="magnetite",server="auth.test",outcome="${outcome}"}'';
      healthy = {
        ${visit} = "1x30";
        ${expiry} = days 30;
        ${reach "ipv4" "refused"} = "1x30";
        ${reach "ipv4" "served"} = "0x30";
        ${reach "ipv4" "none"} = "0x30";
        ${record "own"} = "1x30";
        ${record "other"} = "0x30";
        ${signIn "refused"} = "2x30";
        ${signIn "worked"} = "0x30";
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
                  inherit severity;
                }
                // (
                  if alert == "SignInRefusesEverybody" then
                    {
                      host_name = "magnetite";
                      server = "auth.test";
                    }
                  else
                    {
                      host_name = "cinnabar";
                      site = "app.test";
                    }
                );
                exp_annotations = annotationsOf alert;
              };
            })
            {
              MeshServiceOpen = "critical";
              MeshServiceUnproven = "warning";
              SignInRefusesEverybody = "warning";
              WebCertificateEnding = "warning";
              WebSiteUnreachable = "critical";
            };
      };
      testOf =
        name: yaml:
        pkgs.writeText "web-reach-${name}-test.yaml" (
          builtins.toJSON {
            rule_files = [ "${pkgs.writeText "web-reach-${name}-rules.yaml" yaml}" ];
            evaluation_interval = "1m";
            tests = [
              (case "a site its visitors get and a refused stranger" { } null)
              (case "a served stranger" { ${reach "ipv4" "served"} = "1x30"; } "MeshServiceOpen")
              (case "a record naming another address" { ${record "other"} = "1x30"; } "MeshServiceOpen")
              (case "no answer" { ${reach "ipv4" "none"} = "1x30"; } "MeshServiceUnproven")
              (case "a site its visitors do not get" { ${visit} = "0x30"; } "WebSiteUnreachable")
              (case "a site away for the four minutes of a restart" { ${visit} = "1x16 0x13"; } null)
              (case "a site away for six minutes" { ${visit} = "1x13 0x16"; } "WebSiteUnreachable")
              (case "a site that answers nobody" {
                ${visit} = "0x30";
                ${reach "ipv4" "none"} = "1x30";
              } "WebSiteUnreachable")
              (case "a certificate with two weeks left" { ${expiry} = days 14; } "WebCertificateEnding")
              (case "a sign-in page that refused three and let nobody in" {
                ${signIn "refused"} = "3x30";
              } "SignInRefusesEverybody")
              (case "a sign-in page that refused three and let one in" {
                ${signIn "refused"} = "3x30";
                ${signIn "worked"} = "1x30";
              } null)
              (case "a sign-in page that somebody got into again" {
                ${signIn "refused"} = "4x30";
                ${signIn "worked"} = "0x12 1x17";
              } null)
              (case "a certificate with fifteen days left" { ${expiry} = days 15; } null)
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
              refuse() { # <mutant's test file> <the alert it loses>
                if promtool test rules "$1" > mutant.log 2>&1; then
                  echo "web-reach-rules: promtool accepted the mutant $1" >&2
                  exit 1
                fi
                grep -q "alertname: $2" mutant.log || { cat mutant.log; exit 1; }
              }
              refuse ${testOf "served-ignored" (without ''answer=\"served\"'' ''answer=\"absent\"'')} MeshServiceOpen
              refuse ${testOf "record-ignored" (without ''record=\"other\"'' ''record=\"absent\"'')} MeshServiceOpen
              refuse ${testOf "visit-ignored" (without "(vanixiets_web_visit_success) == 0" "(vanixiets_web_visit_success) == 2")} WebSiteUnreachable
              refuse ${testOf "certificate-ignored" (without "/ 86400) <= 14\",\"for\":\"10m\"" "/ 86400) <= 0\",\"for\":\"10m\"")} WebCertificateEnding
              refuse ${testOf "refusals-ignored" (without "{outcome=\\\"refused\\\"}) >= 3" "{outcome=\\\"refused\\\"}) >= 4")} SignInRefusesEverybody
              touch $out
            '';
      };
    };
}
