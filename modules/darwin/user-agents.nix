# nix-darwin loads the agents of launchd.user.agents in the primary user's
# desktop session, and without one `launchctl asuser` ends the activation half
# way: the system's jobs are switched, but the hosts file and the homes are not.
# So without that session the activation leaves out what needs it. The agents'
# files are installed all the same, in ~/Library/LaunchAgents, from which
# launchd loads them at the user's next login.
#
# It stands before nix-darwin's own text as a shell function in place of
# `launchctl`. The assertion fails the evaluation when that text no longer
# calls it by that name and in that form.
{ config, lib, ... }:
let
  inherit (config.flake.lib) activationOrder;
in
{
  flake.modules.darwin.base-user-agents =
    { config, ... }:
    let
      user = lib.escapeShellArg config.system.primaryUser;
      asUser = ''launchctl asuser "$(id -u -- ${user})" sudo --user=${user} -- '';
      agents = lib.filter (agent: agent.enable) (lib.attrValues config.environment.userLaunchAgents);
      text = config.system.activationScripts.userLaunchd.text;
      # The calls of nix-darwin's text, from the function's definition on.
      calls = lib.last (lib.splitString "# end of launchctl\n" text);
      loads = agent: "\n  ${asUser}launchctl load -w ~${user}/Library/LaunchAgents/${agent.target}\n";
    in
    lib.mkIf (config.system.primaryUser != null) {
      system.activationScripts.userLaunchd.text = lib.mkMerge [
        (lib.mkOrder activationOrder.userLaunchd.withoutSession ''
          launchctl() {
            if [[ $1 == asuser ]] && ! command launchctl print "gui/$2" &>/dev/null; then
              if [[ $* == *" launchctl load "* ]]; then
                echo "${config.system.primaryUser} has no desktop session: ''${!#} is loaded at the next login" >&2
              fi
              return 0
            fi
            command launchctl "$@"
          }
          # end of launchctl
        '')
        (lib.mkOrder activationOrder.userLaunchd.end "unset -f launchctl")
      ];
      assertions = [
        {
          assertion =
            lib.all (agent: lib.hasInfix (loads agent) calls) agents && !lib.hasInfix "/launchctl" calls;
          message = "nix-darwin's activation script loads user agents with commands that the launchctl wrapper in modules/darwin/user-agents.nix does not intercept, so activation would abort midway when ${config.system.primaryUser} has no desktop session";
        }
      ];
    };
}
