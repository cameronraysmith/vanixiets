# omp's /live answered on this Mac by LFM3-Omni-2B through live-voice-bridge.
#
# launchd holds 127.0.0.1:9932 while this agent is loaded and starts the
# bridge on the first connection; the bridge runs llama-server as its child
# and both exit after five idle minutes, so nothing is resident between calls.
# The agent is in the `user` domain, loaded from boot: omp cannot authenticate
# the endpoint it calls, so while the agent is unloaded another account could
# take the port.
{ ... }:
{
  flake.modules.homeManager.live-voice =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.services.live-voice-bridge;
      port = 9932;
      logFile = "${config.home.homeDirectory}/Library/Logs/live-voice-bridge.log";
    in
    {
      options.services.live-voice-bridge = {
        dispatchPauseMs = lib.mkOption {
          type = lib.types.ints.positive;
          default = 4000;
          description = "Quiet after speech, in milliseconds, before a spoken thought is handed to the session's model; speech resumed sooner joins the same thought.";
        };
        ackAfterMs = lib.mkOption {
          type = lib.types.ints.positive;
          default = 7000;
          description = "How long a hand-off may go without an answer, in milliseconds, before the voice says \"On it.\".";
        };
        sendPhrase = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = null;
          example = "send it";
          description = "When set, a thought is handed on only when it ends with these words, which are left out of it; a pause then hands on only a greeting, thanks or goodbye.";
        };
      };

      config = {
        assertions = [
          {
            assertion = pkgs.stdenv.hostPlatform.isDarwin;
            message = "live-voice runs its bridge as a launchd agent and is for darwin homes only";
          }
        ];

        launchd.agents.live-voice-bridge = {
          enable = true;
          domain = "user";
          config = {
            ProgramArguments = [
              (lib.getExe pkgs.live-voice-bridge)
              "--launchd-socket"
              "Listeners"
              "--dispatch-pause-ms"
              (toString cfg.dispatchPauseMs)
              "--ack-after-ms"
              (toString cfg.ackAfterMs)
            ]
            ++ lib.optionals (cfg.sendPhrase != null) [
              "--send-phrase"
              cfg.sendPhrase
            ];
            Sockets.Listeners = {
              SockNodeName = "127.0.0.1";
              SockServiceName = toString port;
              SockType = "stream";
              SockFamily = "IPv4";
            };
            EnvironmentVariables.HOME = config.home.homeDirectory;
            StandardOutPath = logFile;
            StandardErrorPath = logFile;
          };
        };

        programs.omp.settings.live = {
          endpoint = "http://127.0.0.1:${toString port}/v1";
          voice = "female";
        };
      };
    };
}
