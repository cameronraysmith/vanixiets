# checks.x86_64-linux.fleet-convergence-obligations: the judges of
# flake.lib.fleetConvergence (modules/lib/fleet-convergence.nix) over literal
# fixtures. The accepted fixtures yield no problem; each mutant yields
# exactly one, naming its host.
#
# - planProblems: magnetite not alone in the last wave or in an earlier one,
#   argentum moved after cinnabar, rosegold in the first wave, a host in two
#   waves or in none, a host enrolled but not converging.
# - hostProblems: an enrolled host without comin, comin on a host not
#   enrolled, and on an enrolled host each setting of design D4, D10 and D13
#   wrong in turn; a push-only path list lacking a path its generators upload
#   only by push, and one naming a path none declares.
#
# Per-host facts are read from each configuration by the machine checks
# (modules/checks/machines.nix); no host is evaluated here.
{ self, lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    let
      d = self.lib.fleetConvergence;
      key = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFixtureDeploySignerFixtureDeploySignerFi";
      other = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOtherOtherOtherOtherOtherOtherOtherOthe";
      gate = "/nix/store/00000000000000000000000000000000-fleet-converge-gate/bin/fleet-converge-gate";
      health = "/nix/store/11111111111111111111111111111111-fleet-converge-health/bin/fleet-converge-health";

      hosts = [
        "argentum"
        "cinnabar"
        "magnetite"
        "pyrite"
        "rosegold"
      ];
      planArgs = {
        inherit hosts;
        inherit (d) plan lastHost;
        waves = d.plan;
        enrolled = [ ];
        observeOnly = hosts;
        pushOnlyHosts = hosts;
      };
      planCase = names: overrides: {
        inherit names;
        problems = if names == null then 0 else 1;
        judge = _: d.planProblems (planArgs // overrides);
      };

      cominOf =
        class: wave:
        {
          remotes = [
            {
              url = d.remote;
              credential = false;
              branch = d.branchOf wave;
            }
          ];
          confirmer = "manual";
          inherit (d) exporter;
          gpgKeys = [ ];
          allowedSignersPath = "/etc/${d.allowedSignersEtc}";
          allowedSigners = [ (d.allowedSignersLine key) ];
          postBuild = gate;
          postDeployment = health;
          gateScheduled = true;
        }
        // (
          if class == "nixos" then
            {
              nixConfig = d.parseNixConfig ''
                max-jobs = 0
                builders =
                always-allow-substitutes = true
              '';
              nix = "locked";
              memoryMax = "3G";
              evalLock = true;
            }
          else
            {
              nixConfig = d.parseNixConfig ''
                max-jobs = 0
                builders =
              '';
              nix = "stock";
              memoryMax = null;
              evalLock = false;
            }
        );
      # Paths spelt without clan's layout: the judge compares lists only.
      pushOnly = name: {
        listed = [
          "fixture/${name}/zfs/key"
          "sops/machines/${name}"
        ];
        declared = [
          "fixture/${name}/zfs/key"
          "sops/machines/${name}"
        ];
      };
      hostsFacts = {
        magnetite = {
          class = "nixos";
          wave = 4;
        };
        pyrite = {
          class = "nixos";
          wave = 1;
        };
        cinnabar = {
          class = "nixos";
          wave = 2;
        };
        rosegold = {
          class = "darwin";
          wave = 3;
        };
      };
      factsOf = name: {
        inherit (hostsFacts.${name}) class;
        configurationRevision = null;
        comin = cominOf hostsFacts.${name}.class hostsFacts.${name}.wave;
        pushOnly = pushOnly name;
      };
      # A host case: `edit` maps the accepted facts to the mutant's.
      hostCase =
        name: names:
        {
          isEnrolled ? true,
          signer ? key,
          edit ? facts: facts,
          comin ? null,
        }:
        {
          inherit names;
          problems = if names == null then 0 else 1;
          judge =
            _:
            d.hostProblems {
              inherit
                name
                isEnrolled
                signer
                gate
                health
                ;
              inherit (hostsFacts.${name}) wave;
              facts =
                let
                  facts = edit (factsOf name);
                in
                if comin == null then facts else facts // { comin = comin facts.comin; };
            };
        };
      setComin = attrs: c: c // attrs;

      cases = {
        plan-accepted = planCase null { };
        plan-magnetite-not-alone-last = planCase "magnetite" {
          waves = [
            [
              "argentum"
              "pyrite"
            ]
            [ "cinnabar" ]
            [
              "magnetite"
              "rosegold"
            ]
          ];
        };
        plan-magnetite-earlier = planCase "magnetite" {
          waves = [
            [
              "argentum"
              "pyrite"
            ]
            [ "magnetite" ]
            [ "cinnabar" ]
            [ "rosegold" ]
          ];
        };
        plan-argentum-after-cinnabar = planCase "argentum" {
          waves = [
            [ "pyrite" ]
            [ "cinnabar" ]
            [
              "argentum"
              "rosegold"
            ]
            [ "magnetite" ]
          ];
        };
        plan-rosegold-first = planCase "rosegold" {
          waves = [
            [
              "argentum"
              "pyrite"
              "rosegold"
            ]
            [ "cinnabar" ]
            [ "magnetite" ]
          ];
        };
        plan-host-in-two-waves = planCase "pyrite" {
          waves = [
            [
              "argentum"
              "pyrite"
            ]
            [
              "cinnabar"
              "pyrite"
            ]
            [ "rosegold" ]
            [ "magnetite" ]
          ];
        };
        plan-host-in-none = planCase "cinnabar" {
          waves = [
            [
              "argentum"
              "pyrite"
            ]
            [ "rosegold" ]
            [ "magnetite" ]
          ];
        };
        plan-enrolled-not-converging = planCase "stibnite" { enrolled = [ "stibnite" ]; };

        magnetite-accepted = hostCase "magnetite" null { };
        pyrite-accepted = hostCase "pyrite" null { };
        rosegold-accepted = hostCase "rosegold" null { };
        not-enrolled-accepted = hostCase "pyrite" null {
          isEnrolled = false;
          edit = f: f // { comin = null; };
        };
        enrolled-without-comin = hostCase "pyrite" "pyrite" { edit = f: f // { comin = null; }; };
        comin-not-enrolled = hostCase "pyrite" "pyrite" { isEnrolled = false; };
        magnetite-unwrapped-nix = hostCase "magnetite" "magnetite" {
          comin = setComin { nix = "nix-2.35.0"; };
        };
        magnetite-without-memory-max = hostCase "magnetite" "magnetite" {
          comin = setComin { memoryMax = null; };
        };
        magnetite-without-eval-lock = hostCase "magnetite" "magnetite" {
          comin = setComin { evalLock = false; };
        };
        configuration-revision = hostCase "pyrite" "pyrite" {
          edit = f: f // { configurationRevision = "0123456789abcdef0123456789abcdef01234567"; };
        };
        max-jobs-not-zero = hostCase "pyrite" "pyrite" {
          comin = setComin {
            nixConfig = d.parseNixConfig ''
              max-jobs = 4
              builders =
              always-allow-substitutes = true
            '';
          };
        };
        builders-not-empty = hostCase "rosegold" "rosegold" {
          comin = setComin {
            nixConfig = d.parseNixConfig ''
              max-jobs = 0
              builders = ssh://magnetite
            '';
          };
        };
        always-allow-substitutes-missing = hostCase "pyrite" "pyrite" {
          comin = setComin {
            nixConfig = d.parseNixConfig ''
              max-jobs = 0
              builders =
            '';
          };
        };
        comin-nix-classic = hostCase "rosegold" "rosegold" {
          comin = setComin { nix = "/nix/store/22222222222222222222222222222222-nix-classic/bin"; };
        };
        exporter-every-interface = hostCase "pyrite" "pyrite" {
          comin = setComin {
            exporter = d.exporter // {
              address = "0.0.0.0";
            };
          };
        };
        second-allowed-signer = hostCase "pyrite" "pyrite" {
          comin = c: c // { allowedSigners = c.allowedSigners ++ [ (d.allowedSignersLine other) ]; };
        };
        gpg-key = hostCase "rosegold" "rosegold" {
          comin = setComin { gpgKeys = [ "/etc/comin/deploy.asc" ]; };
        };
        second-remote = hostCase "pyrite" "pyrite" {
          comin = c: c // { remotes = c.remotes ++ c.remotes; };
        };
        remote-credential = hostCase "pyrite" "pyrite" {
          comin = c: c // { remotes = map (r: r // { credential = true; }) c.remotes; };
        };
        wrong-branch = hostCase "rosegold" "rosegold" {
          comin = c: c // { remotes = map (r: r // { branch = "deploy"; }) c.remotes; };
        };
        confirmer-not-manual = hostCase "pyrite" "pyrite" {
          comin = setComin { confirmer = "without"; };
        };
        post-build-not-gate = hostCase "pyrite" "pyrite" { comin = setComin { postBuild = null; }; };
        post-deployment-not-health = hostCase "rosegold" "rosegold" {
          comin = setComin { postDeployment = gate; };
        };
        gate-not-scheduled = hostCase "rosegold" "rosegold" {
          comin = setComin { gateScheduled = false; };
        };
        no-signer = hostCase "pyrite" "pyrite" { signer = null; };
        push-path-missing = hostCase "pyrite" "pyrite" {
          edit =
            f:
            f
            // {
              pushOnly = f.pushOnly // {
                listed = [ "sops/machines/pyrite" ];
              };
            };
        };
        push-path-undeclared = hostCase "cinnabar" "cinnabar" {
          isEnrolled = false;
          edit =
            f:
            f
            // {
              comin = null;
              pushOnly = f.pushOnly // {
                listed = f.pushOnly.listed ++ [ "fixture/cinnabar/retired/key" ];
              };
            };
        };
      };
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      # Size classes (declare-test-size-classes design D1, D2).
      testSizes.checks = {
        # nixbot: 0 runs, too few to class (design D4)
        fleet-convergence-obligations = {
          class = "medium";
          measured = false;
        };
      };
      checks.fleet-convergence-obligations = self.lib.mkJudgeCheck pkgs {
        name = "fleet-convergence-obligations";
        judge = _: [ ];
        cases = lib.mapAttrs (_: case: removeAttrs case [ "names" ]) cases;
        assertions = lib.mapAttrsToList (case: c: {
          assertion = c.names == null || lib.all (lib.hasInfix c.names) (c.judge null);
          message = "${case}: a problem does not name ${toString c.names}: ${builtins.toJSON (c.judge null)}";
        }) cases;
      };
    };
}
