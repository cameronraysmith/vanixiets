# omp's /live answered on this Mac by LFM3-Omni-2B through live-voice-bridge.
#
# launchd holds 127.0.0.1:9932 while this agent is loaded and starts the
# bridge on the first connection; the bridge runs llama-server as its child
# and both exit after five idle minutes, so nothing is resident between calls.
# omp cannot authenticate the endpoint it calls, so while the agent is not
# loaded (before the account's GUI login) another account could take the port.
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
      port = 9932;
      logFile = "${config.home.homeDirectory}/Library/Logs/live-voice-bridge.log";
    in
    {
      assertions = [
        {
          assertion = pkgs.stdenv.hostPlatform.isDarwin;
          message = "live-voice runs its bridge as a launchd agent and is for darwin homes only";
        }
      ];

      launchd.agents.live-voice-bridge = {
        enable = true;
        config = {
          ProgramArguments = [
            (lib.getExe pkgs.live-voice-bridge)
            "--launchd-socket"
            "Listeners"
          ];
          Sockets.Listeners = {
            SockNodeName = "127.0.0.1";
            SockServiceName = toString port;
            SockType = "stream";
            SockFamily = "IPv4";
          };
          StandardOutPath = logFile;
          StandardErrorPath = logFile;
        };
      };

      programs.omp.settings.live = {
        endpoint = "http://127.0.0.1:${toString port}/v1";
        voice = "female";
      };
    };
}
