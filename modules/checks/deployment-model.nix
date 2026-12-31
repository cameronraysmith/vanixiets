# checks.x86_64-linux.deployment-model*: the orders in which comin, its gate,
# the rollback watcher, a push and a deploy by hand can act on one server.
# deployment-model/ holds the steps once and the runs in three lists.
# Each list is a check of its own, because one build of all takes too long.
# The short list also takes each rule away and expects its promise to break.
# Gate.lean holds a second, small model: what a release may cut off at nixbot.
# Nothing compares the steps with the programs: who changes a program that
# Deployment.lean or Gate.lean names changes the steps too.
{ lib, ... }:
{
  perSystem =
    { self', system, ... }:
    let
      check =
        name: runs: violationsIn:
        self'.packages.veil.checkModel {
          inherit name runs violationsIn;
          model = ./deployment-model/Deployment.lean;
        };
      short = check "deployment" ./deployment-model/runs.lean null;
      size = reason: {
        class = "large";
        measured = false;
        inherit reason;
      };
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks = {
        deployment-model = size "25 searches of the deployment, one for each rule taken away and each trouble alone, take about 5 minutes on Magnetite";
        deployment-model-gate = size "18 searches of at most 19,000 states each, which take about a minute on Pyrite";
        deployment-model-large = size "two searches of about 700,000 states together; Nix builds it again only when the steps, this list or Veil change";
        deployment-model-all-troubles = size "one search of about 2.4 million states, which cannot be cut; Nix builds it again only when the steps, this list or Veil change";
      };
      checks = {
        deployment-model = short;
        deployment-model-gate = self'.packages.veil.checkModel {
          name = "deployment-gate";
          model = ./deployment-model/Gate.lean;
          runs = ./deployment-model/gate-runs.lean;
          violationsIn = null;
        };
        deployment-model-large = check "deployment-large" ./deployment-model/large-runs.lean short;
        deployment-model-all-troubles =
          check "deployment-all-troubles" ./deployment-model/all-troubles.lean
            short;
      };
    };
}
