# checks.x86_64-linux.hermes-agent-obligations: the judge of
# flake.lib.hermesAgentObligations (modules/clan/inventory/services/
# hermes-agent.nix) over literal fixtures. It accepts a host running the
# service whole and one with it parked, and finds one problem in each mutant.
# modules/checks/machines.nix judges the real host on nixos-cinnabar.
{ self, lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    let
      inherit (self.lib.fleet) domain;
      parked = {
        units = [ ];
        unitsWithPrivateDevices = [ ];
        activationSteps = [ ];
        sites = [ ];
        names = [ ];
        generators = [
          "hermes-openrouter-api-key"
          "matrix-password-hermes"
          "tuwunel-registration-token"
        ];
      };
      running = parked // {
        units = [
          "hermes-agent"
          "hermes-agent-dashboard"
        ];
        unitsWithPrivateDevices = [
          "hermes-agent"
          "hermes-agent-dashboard"
        ];
        activationSteps = [
          "hermes-agent-setup"
          "hermes-config-normalize"
          "hermes-config-quarantine"
        ];
        sites = [
          "hermes.${domain}"
          "hermes.zt"
        ];
        names = [
          "hermes.${domain}"
          "hermes.zt"
        ];
      };
      parkedMutant = change: {
        published = false;
        facts = parked // change;
        problems = 1;
      };
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks.hermes-agent-obligations = {
        class = "medium";
        measured = false;
      };
      checks.hermes-agent-obligations = self.lib.mkJudgeCheck pkgs {
        name = "hermes-agent-obligations";
        judge = case: self.lib.hermesAgentObligations.problems { inherit (case) published facts; };
        cases = {
          parkedAccepted = {
            published = false;
            facts = parked;
            problems = 0;
          };
          runningAccepted = {
            published = true;
            facts = running;
            problems = 0;
          };
          parkedKeepsGateway = parkedMutant { units = [ "hermes-agent" ]; };
          parkedKeepsDashboard = parkedMutant { units = [ "hermes-agent-dashboard" ]; };
          parkedKeepsActivationStep = parkedMutant { activationSteps = [ "hermes-agent-setup" ]; };
          parkedKeepsSite = parkedMutant { sites = [ "hermes.zt" ]; };
          parkedKeepsName = parkedMutant { names = [ "hermes.${domain}" ]; };
          parkedDropsGenerator = parkedMutant { generators = [ "matrix-password-hermes" ]; };
          runningLacksDashboard = {
            published = true;
            facts = running // {
              units = [ "hermes-agent" ];
            };
            problems = 1;
          };
          runningGatewaySeesDevices = {
            published = true;
            facts = running // {
              unitsWithPrivateDevices = [ "hermes-agent-dashboard" ];
            };
            problems = 1;
          };
          runningDashboardSeesDevices = {
            published = true;
            facts = running // {
              unitsWithPrivateDevices = [ "hermes-agent" ];
            };
            problems = 1;
          };
        };
      };
    };
}
