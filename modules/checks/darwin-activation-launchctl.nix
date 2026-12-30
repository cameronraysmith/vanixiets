# checks.x86_64-linux.darwin-activation-launchctl: what a Mac's activation asks
# launchd for. The launchd steps of a small nix-darwin configuration run here
# as the activation has them, against stand-ins for launchctl, sudo and the
# programs that touch files.
# - User agents (modules/darwin/user-agents.nix): with a desktop session of the
#   primary user the agent is loaded in it; without one it is installed, said
#   to be left for the next login, and the step ends well, while the step
#   without the module fails there. A text that calls launchctl by another
#   name fails the evaluation.
# - comin's job (modules/system/fleet-convergence.nix): a changed one is
#   installed and stays loaded, one that is not loaded is loaded, and every
#   other changed job is loaded anew.
{
  self,
  lib,
  inputs,
  withSystem,
  ...
}:
let
  plain = builtins.unsafeDiscardStringContext;
  macWith =
    modules:
    inputs.nix-darwin.lib.darwinSystem {
      modules = [
        {
          nixpkgs.pkgs = withSystem "aarch64-darwin" ({ fleetPkgs, ... }: fleetPkgs);
          system.stateVersion = 6;
          system.primaryUser = "ada";
          networking.hostName = "argentum";
          launchd.user.agents.fixture = {
            command = "/usr/bin/true";
            serviceConfig.RunAtLoad = true;
          };
        }
      ]
      ++ modules;
    };
  failed = mac: map (a: a.message) (lib.filter (a: !a.assertion) mac.config.assertions);
  mac = macWith [ self.modules.darwin.base-user-agents ];
  # nix-darwin's text, calling launchctl by its path.
  renamed = macWith [
    self.modules.darwin.base-user-agents
    {
      system.activationScripts.userLaunchd.text = lib.mkOrder 1001 "/bin/launchctl bootstrap gui/501 agent.plist";
    }
  ];
  converging = macWith [
    self.modules.darwin.fleet-convergence
    {
      vanixiets.fleetConvergence = {
        enrolled = true;
        notifyTokenFile = "/fixture/token";
      };
    }
  ];
  # Without the running system's directory, which is the host's own where the
  # build has no sandbox.
  step =
    mac: name:
    lib.replaceStrings [ "/run/current-system/" ] [ "/nonexistent/" ] (
      plain mac.config.system.activationScripts.${name}.text
    );
in
{
  perSystem =
    { pkgs, system, ... }:
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks.darwin-activation-launchctl.class = "small";
      checks.darwin-activation-launchctl =
        assert lib.assertMsg (
          failed mac == [ ]
        ) "the fixture does not evaluate: ${builtins.toJSON (failed mac)}";
        assert lib.assertMsg (
          lib.length (failed renamed) == 1
        ) "a changed text of nix-darwin's passes: ${builtins.toJSON (failed renamed)}";
        pkgs.runCommand "darwin-activation-launchctl"
          {
            userAgents = step mac "userLaunchd";
            unguarded = step (macWith [ ]) "userLaunchd";
            daemons = step converging "launchd";
            passAsFile = [
              "userAgents"
              "unguarded"
              "daemons"
            ];
          }
          ''
            mkdir bin
            stub() { printf '#!${pkgs.runtimeShell}\n%s\n' "$2" >"bin/$1" && chmod +x "bin/$1"; }
            # launchd: a call in the session of a user without one aborts.
            stub launchctl '
              echo "launchctl $*" >>"$LOG"
              case $1 in
                print) [ -e "$SESSION/$2" ] ;;
                asuser) [ -e "$SESSION/gui/$2" ] || exit 134 ;;
              esac'
            stub sudo 'while [ "$1" != -- ]; do shift; done; shift; exec "$@"'
            stub id 'echo 501'
            stub diff 'exit 1'
            stub cp 'echo "cp $*" >>"$LOG"'
            stub mkdir :
            stub rm :
            export PATH=$PWD/bin:$PATH LOG=$PWD/log SESSION=$PWD/session
            fail() { echo "FAIL: $*"; cat log said; exit 1; }
            # step <file>: the text as the activation runs it.
            step() {
              : >log
              status=0
              bash -e -o pipefail "$1" >said 2>&1 || status=$?
            }
            agent='~ada/Library/LaunchAgents/org.nixos.fixture.plist'

            ${pkgs.coreutils}/bin/mkdir -p session/gui
            step "$userAgentsPath"
            [ "$status" = 0 ] || fail "without a session: exit $status"
            grep -q '^cp ' log || fail "without a session: the agent is not installed"
            ! grep -q '^launchctl asuser' log || fail "without a session: launchd is asked for it"
            grep -qF "ada has no desktop session: $agent is loaded at the next login" said || fail "without a session: nothing is said"
            step "$unguardedPath"
            [ "$status" = 134 ] || fail "nix-darwin's own step ends with $status without a session"

            touch session/gui/501
            step "$userAgentsPath"
            [ "$status" = 0 ] || fail "with a session: exit $status"
            grep -qF "launchctl asuser 501 sudo --user=ada -- launchctl load -w $agent" log || fail "with a session: the agent is not loaded"
            ! grep -q 'no desktop session' said || fail "with a session: said to have none"

            comin=/Library/LaunchDaemons/com.github.nlewo.comin.plist
            step "$daemonsPath"
            [ "$status" = 0 ] || fail "comin not loaded: exit $status"
            grep -qx "launchctl load -w $comin" log || fail "comin not loaded: it is not loaded"
            ${pkgs.coreutils}/bin/mkdir -p session/system
            touch session/system/com.github.nlewo.comin
            step "$daemonsPath"
            [ "$status" = 0 ] || fail "comin loaded: exit $status"
            grep -q "^cp .* $comin$" log || fail "comin loaded: its new job is not installed"
            ! grep -q "^launchctl [^p].* $comin$" log || fail "comin loaded: launchd is asked for its job"
            grep -qx "launchctl load -w /Library/LaunchDaemons/org.nixos.fleet-converge-signers.plist" log \
              || fail "comin loaded: another changed job is not loaded anew"
            touch $out
          '';
    };
}
