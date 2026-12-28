# checks.x86_64-linux.devloop-reconcile runs flake.lib.devloopReconcile's
# script over one day whose only events are alert transitions, with psql,
# journalctl and the store stubbed. The stored rows are literals, an empty
# instance as null; that the real pipeline stores it so is shown by
# vmTests.x86_64-linux.devloop-ingest-reconcile.
{ self, lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    let
      dc = self.lib.devloopCollection;

      day = "2026-12-21";
      firedAt = 1797861600000000;
      resolvedAt = 1797862140000000;
      transition = {
        state = "fired";
        ts = "${day}T14:00:00Z";
      };
      resolution = {
        state = "resolved";
        fired_at = "${day}T14:00:00Z";
        ts = "${day}T14:09:00Z";
      };
      told = {
        state = "told";
        fired_at = "${day}T14:00:00Z";
        told_person_at = "${day}T14:00:00Z";
        audience = "agents";
        ts = "${day}T14:00:01Z";
      };
      withHost = {
        rule = "HostMemoryPressure";
        instance = "host_name=store";
        host = "store";
        severity = "warning";
      };
      withoutLabels = {
        rule = "WeeklyPipelineTest";
        instance = "";
        severity = "info";
      };
      transitionFile = pkgs.writeText "transitions.jsonl" (
        lib.concatMapStrings (line: builtins.toJSON line + "\n") [
          (withHost // transition)
          (withHost // told)
          (withHost // resolution)
          (withoutLabels // transition)
          (withoutLabels // resolution)
        ]
      );
      # In the column order C10 selects.
      storedWithHost = [
        [
          "HostMemoryPressure"
          "host_name=store"
          "store"
          "warning"
          "fired"
          null
          null
          null
          firedAt
        ]
        [
          "HostMemoryPressure"
          "host_name=store"
          "store"
          "warning"
          "told"
          firedAt
          firedAt
          "agents"
          (firedAt + 1000000)
        ]
        [
          "HostMemoryPressure"
          "host_name=store"
          "store"
          "warning"
          "resolved"
          firedAt
          null
          null
          resolvedAt
        ]
      ];
      storedFired = [
        "WeeklyPipelineTest"
        null
        null
        "info"
        "fired"
        null
        null
        null
        firedAt
      ];
      storedResolved = [
        "WeeklyPipelineTest"
        null
        null
        "info"
        "resolved"
        firedAt
        null
        null
        resolvedAt
      ];

      # The system C7 finds current, and so the closure of the stored deploy.
      currentSystem = pkgs.emptyDirectory;

      reconcile =
        alertLines:
        self.lib.devloopReconcile pkgs {
          # The one query whose answer is used without a row count of its
          # own is C4's count of batch builds.
          psql = lib.getExe (
            pkgs.writeShellScriptBin "psql" ''
              if [[ $(cat) == *batch_builds* ]]; then echo 0; fi
            ''
          );
          journalctl = lib.getExe (
            pkgs.writeShellScriptBin "journalctl" ''
              if [[ " $* " == *" _PID=1 "* ]]; then echo started; fi
            ''
          );
          hostName = "store";
          deployRecord = pkgs.emptyFile;
          alertTransitions = transitionFile;
          inherit currentSystem alertLines;
        };
      real = reconcile dc.alertTransitionLines;
      emptyInstanceKept =
        let
          mutated = lib.replaceStrings [ " or . == \"\"" ] [ "" ] dc.alertTransitionLines;
        in
        assert lib.assertMsg (
          mutated != dc.alertTransitionLines
        ) "devloop-reconcile: mutant emptyInstanceKept matched nothing";
        reconcile mutated;

      missing = "missing from devloop.alert_event";
      extra = "not in ${transitionFile}";
      legs = [
        {
          name = "every transition stored";
          script = lib.getExe real;
          rows = storedWithHost ++ [
            storedFired
            storedResolved
          ];
          exit = 0;
          verdict = "ok";
        }
        {
          name = "a transition without labels not stored";
          script = lib.getExe real;
          rows = storedWithHost ++ [ storedFired ];
          exit = 1;
          verdict = "FAIL ${missing}: 1 (first: WeeklyPipelineTest/NULL/NULL/info/resolved/${toString firedAt}/NULL/NULL/${toString resolvedAt})";
        }
        {
          name = "mutant emptyInstanceKept";
          script = lib.getExe emptyInstanceKept;
          rows = storedWithHost ++ [
            storedFired
            storedResolved
          ];
          exit = 1;
          verdict =
            let
              both =
                instance:
                "WeeklyPipelineTest/${instance}/NULL/info/fired/NULL/NULL/NULL/${toString firedAt},WeeklyPipelineTest/${instance}/NULL/info/resolved/${toString firedAt}/NULL/NULL/${toString resolvedAt}";
            in
            "FAIL ${missing}: 2 (first: ${both ""}); ${extra}: 2 (first: ${both "NULL"})";
        }
      ];

      driver = pkgs.writeText "devloop-reconcile-legs.py" ''
        import json, os, subprocess, sys, threading
        from http.server import BaseHTTPRequestHandler, HTTPServer
        from urllib.parse import parse_qs

        legs, current_system = json.load(open(sys.argv[1])), sys.argv[2]
        rows = []


        def answer(sql):
            if '"alert_event"' in sql:
                return [[len(rows)]] if "count(*)" in sql else rows
            if '"closure" IS NOT NULL' in sql:
                return [[1]] if "count(*)" in sql else [[current_system]]
            return [[0]]


        class Store(BaseHTTPRequestHandler):
            def do_POST(self):
                form = parse_qs(self.rfile.read(int(self.headers["Content-Length"])).decode())
                body = json.dumps({"output": [{"records": {"rows": answer(form["sql"][0])}}]}).encode()
                self.send_response(200)
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

            def log_message(self, *args):
                pass


        server = HTTPServer(("127.0.0.1", 4000), Store)
        threading.Thread(target=server.serve_forever, daemon=True).start()
        failed = False
        for leg in legs:
            rows = leg["rows"]
            run = subprocess.run(
                [leg["script"]],
                env=dict(os.environ, DEVLOOP_RECONCILE_DAY="${day}"),
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
                text=True,
            )
            verdicts = [l for l in run.stdout.splitlines() if l.startswith("devloop-reconcile: C10 ")]
            want = ["devloop-reconcile: C10 alert-transitions: " + leg["verdict"]]
            if (run.returncode, verdicts) == (leg["exit"], want):
                print(f"ok: {leg['name']}: exit {run.returncode}, {verdicts[0]}")
            else:
                failed = True
                print(f"FAIL: {leg['name']}: expected exit {leg['exit']} and {want}, got exit {run.returncode} and:\n{run.stdout}")
        sys.exit(failed)
      '';
    in
    {
      testSizes.checks = lib.optionalAttrs (system == "x86_64-linux") {
        devloop-reconcile = {
          class = "medium";
          measured = false;
        };
      };
      checks = lib.optionalAttrs (system == "x86_64-linux") {
        devloop-reconcile =
          pkgs.runCommand "devloop-reconcile"
            {
              nativeBuildInputs = [ pkgs.python3 ];
            }
            ''
              export CREDENTIALS_DIRECTORY=$TMPDIR/credentials
              mkdir "$CREDENTIALS_DIRECTORY"
              echo rehearsal > "$CREDENTIALS_DIRECTORY/regulator-password"
              python3 ${driver} ${pkgs.writeText "devloop-reconcile-legs.json" (builtins.toJSON legs)} ${currentSystem}
              touch "$out"
            '';
      };
    };
}
