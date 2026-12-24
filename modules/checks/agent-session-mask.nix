# Fails unless transform/agent-session-mask hides throwaway private keys,
# whole, cut or decorated, and leaves ordinary text as sent, in what the
# agent-session collector would send to the store and to Langfuse. The
# collector runs in the sandbox with its real settings but file exporters.
# The mutant lacks `private-key-body` and the deletion of wrongly typed
# values, and must leak every case that needs either. carly-sessions-copy,
# which runs the same rules, must mask every case as the collector does.
{ self, ... }:
{
  perSystem =
    {
      pkgs,
      lib,
      self',
      system,
      ...
    }:
    let
      inherit
        (self.lib.agentSessionCollector {
          hostName = "mask-check";
          caFile = "/unused/ca";
          certFile = "/unused/cert";
          keyFile = "/unused/key";
          queueDirectory = "/unused/queue";
          langfuse = {
            publicKeyFile = "/unused/public";
            secretKeyFile = "/unused/secret";
          };
        })
        settings
        ;
      session = self.lib.otelCollectorSchema.agentSession;
      fileOf = lib.replaceStrings [ "/" ] [ "-" ];
      # The settings with each pipeline's exporters replaced by one file in
      # the working directory; the connector to Langfuse's branch stays.
      sandboxed = settings // {
        extensions = { };
        exporters = lib.mapAttrs' (
          name: _:
          lib.nameValuePair "file/${fileOf name}" {
            path = "./${fileOf name}.jsonl";
            flush_interval = "100ms";
          }
        ) settings.service.pipelines;
        service = {
          telemetry.metrics.level = "none";
          pipelines = lib.mapAttrs (
            name: pipeline:
            pipeline
            // {
              exporters = [
                "file/${fileOf name}"
              ]
              ++ builtins.filter (lib.hasPrefix "forward/") pipeline.exporters;
            }
          ) settings.service.pipelines;
        };
      };
      bodyShape = "(?:${lib.escape [ "\\" "\"" ] session.credentialPatterns.private-key-body})|";
      weaken =
        statement:
        if lib.hasInfix "not (IsString" statement then
          [ ]
        else
          [ (lib.replaceStrings [ bodyShape ] [ "" ] statement) ];
      weakened = sandboxed // {
        processors = lib.mapAttrs (
          _:
          lib.mapAttrs (
            name: value: if lib.hasSuffix "_statements" name then lib.concatMap weaken value else value
          )
        ) sandboxed.processors;
      };
      json = pkgs.formats.json { };
    in
    {
      testSizes.checks = lib.optionalAttrs (system == "x86_64-linux") {
        agent-session-mask = {
          class = "medium";
          measured = false;
        };
      };
      checks = lib.optionalAttrs (system == "x86_64-linux") {
        agent-session-mask =
          pkgs.runCommand "agent-session-mask"
            {
              nativeBuildInputs = [
                pkgs.age
                pkgs.openssh
                pkgs.openssl
                pkgs.opentelemetry-collector-contrib
                (pkgs.python3.withPackages (p: [ p.google-re2 ]))
              ];
              rules =
                assert lib.assertMsg (
                  lib.length settings.processors."transform/agent-session-mask".log_statements == 2
                ) "agent-session-mask: the collector applies a mask carly-sessions-copy does not know";
                json.generate "agent-session-mask-rules.json" {
                  inherit (session) credentialPatterns encodedBlobPattern;
                };
              copyModule = self'.packages.carly-sessions-copy.module;
              masked = json.generate "agent-session-mask.json" sandboxed;
              mutant = json.generate "agent-session-mask-mutant.json" weakened;
              # Ordinary source text with long identifiers.
              sourceText = ../lib/agent-session-collector.nix;
            }
            ''
              python3 ${./agent-session-mask/run.py} "$masked" "$mutant" "$sourceText" "$rules" "$copyModule"
              touch $out
            '';
      };
    };
}
