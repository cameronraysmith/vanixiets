# Fails unless the collector drops what a web app's span may not say: a field
# that is not in `appSpans.keep`, an event and the message of a status. A real
# collector gets one span with a planted text in each of these places and one
# that says only what it may, and writes what it would send to the store into a
# file. The mutant has no guards, and there each planted text must arrive.
{ self, ... }:
{
  perSystem =
    {
      pkgs,
      lib,
      system,
      ...
    }:
    let
      inherit (self.lib.otelCollectorSchema) appSpans;
      json = pkgs.formats.json { };
      settings = processors: {
        receivers.otlp.protocols.http.endpoint = "127.0.0.1:4318";
        inherit processors;
        exporters.file = {
          path = "./out.jsonl";
          flush_interval = "100ms";
        };
        service = {
          telemetry.metrics.level = "none";
          pipelines.traces = {
            receivers = [ "otlp" ];
            processors = lib.attrNames processors;
            exporters = [ "file" ];
          };
        };
      };
      text = key: value: {
        inherit key;
        value.stringValue = value;
      };
      span =
        id: more:
        {
          traceId = "0123456789abcdef0123456789abcdef";
          spanId = id;
          name = "GET /todos/api/{id}";
          kind = 2;
          startTimeUnixNano = "1000000000";
          endTimeUnixNano = "2000000000";
        }
        // more;
      # One field of each that is let through, with a value to be found again.
      whole = span "0123456789abcde0" {
        attributes = map (key: text key "kept-${key}") appSpans.keep;
      };
      planted = span "0123456789abcde1" {
        attributes = [
          (text "http.route" "kept-beside-the-planted")
          (text "note" "planted-field")
        ];
        events = [
          {
            timeUnixNano = "1500000000";
            name = "planted-event";
            attributes = [ (text "error" "planted-in-an-event") ];
          }
        ];
        status = {
          code = 2;
          message = "planted-status";
        };
      };
    in
    {
      testSizes.checks = lib.optionalAttrs (system == "x86_64-linux") {
        otel-app-spans = {
          class = "small";
          measured = false;
        };
      };
      checks = lib.optionalAttrs (system == "x86_64-linux") {
        otel-app-spans =
          pkgs.runCommand "otel-app-spans"
            {
              nativeBuildInputs = [
                pkgs.curl
                pkgs.opentelemetry-collector-contrib
              ];
              guarded = json.generate "guarded.json" (settings appSpans.processors);
              mutant = json.generate "mutant.json" (settings { });
              sent = json.generate "sent.json" {
                resourceSpans = [
                  {
                    resource.attributes = [ (text "service.name" "kept-service") ];
                    scopeSpans = [
                      {
                        spans = [
                          whole
                          planted
                        ];
                      }
                    ];
                  }
                ];
              };
              kept = map (key: "kept-${key}") appSpans.keep ++ [
                "kept-service"
                "kept-beside-the-planted"
              ];
              __structuredAttrs = true;
            }
            ''
              through() { # <configuration>: what arrives in ./out.jsonl
                rm -f out.jsonl
                otelcol-contrib --config "$1" >log 2>&1 &
                local collector=$!
                for tried in $(seq 100); do
                  curl -sf -H 'content-type: application/json' --data-binary "@$sent" http://127.0.0.1:4318/v1/traces >/dev/null && break
                  [ "$tried" -lt 100 ] || { cat log; exit 1; }
                  sleep 0.2
                done
                for tried in $(seq 100); do
                  [ -s out.jsonl ] && break
                  [ "$tried" -lt 100 ] || { echo "nothing arrived"; cat log; exit 1; }
                  sleep 0.1
                done
                kill -INT "$collector" && wait "$collector"
              }
              through "$guarded"
              for word in "''${kept[@]}"; do
                grep -qF "\"$word\"" out.jsonl || { echo "$word did not arrive"; exit 1; }
              done
              if grep -oE 'planted-[a-z-]+' out.jsonl; then echo "arrived, and must not"; exit 1; fi
              through "$mutant"
              for word in planted-field planted-event planted-in-an-event planted-status; do
                grep -qF "$word" out.jsonl || { echo "without the guards $word did not arrive"; exit 1; }
              done
              touch "$out"
            '';
      };
    };
}
