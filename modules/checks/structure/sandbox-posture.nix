# Fails unless flake.lib.sandboxSecretProblems and sandboxUnitProblems, which
# `sandbox`'s assertions call, give exactly the problems each synthetic case
# names. Synthetic data only, so no home is evaluated.
{
  inputs,
  lib,
  self,
  ...
}:
let
  inherit (self.lib) sandboxSecretProblems sandboxUnitProblems;
  source = toString self;
  cases = {
    secret-clean = {
      actual = sandboxSecretProblems "claude-sandbox" [
        {
          name = "linear-api-key-work";
          file = "${source}/modules/home/users/claude-sandbox/default.nix, via option flake.users.claude-sandbox.contentPrivate";
        }
        {
          name = "sops-nix-default";
          file = "${inputs.sops-nix}/modules/home-manager/sops.nix";
        }
      ];
      expected = [ ];
    };
    secret-radicle = {
      actual = sandboxSecretProblems "antigravity" [
        {
          name = "ssh-signing-key";
          file = "${source}/modules/home/development/radicle.nix, via option flake.modules.homeManager.development-radicle";
        }
      ];
      expected = [
        "the sandbox home defines the secret ssh-signing-key in modules/home/development/radicle.nix, outside modules/home/users/antigravity/; a sandbox home declares only its own profile's secrets"
      ];
    };
    secret-other-user = {
      actual = sandboxSecretProblems "antigravity" [
        {
          name = "github-token";
          file = "${source}/modules/home/users/crs58/default.nix, via option flake.users.crs58.contentPrivate";
        }
      ];
      expected = [
        "the sandbox home defines the secret github-token in modules/home/users/crs58/default.nix, outside modules/home/users/antigravity/; a sandbox home declares only its own profile's secrets"
      ];
    };
    unit-clean = {
      actual = sandboxUnitProblems {
        service = [ "sops-nix" ];
        timer = [ ];
        socket = [ ];
      };
      expected = [ ];
    };
    unit-radicle-node = {
      actual = sandboxUnitProblems {
        service = [
          "sops-nix"
          "radicle-node"
        ];
        timer = [ ];
        socket = [ ];
      };
      expected = [
        "the sandbox home enables the user service radicle-node, but it has no per-user service manager (vanixiets.sandbox.userServiceManager is false); the part defining it must read that fact as `config.vanixiets.sandbox.userServiceManager or true`"
      ];
    };
    unit-gpg-agent-socket = {
      actual = sandboxUnitProblems {
        service = [ ];
        timer = [ ];
        socket = [ "gpg-agent" ];
      };
      expected = [
        "the sandbox home enables the user socket gpg-agent, but it has no per-user service manager (vanixiets.sandbox.userServiceManager is false); the part defining it must read that fact as `config.vanixiets.sandbox.userServiceManager or true`"
      ];
    };
  };
  mismatches = lib.mapAttrsToList (
    name: c: "${name}: expected ${builtins.toJSON c.expected}, got ${builtins.toJSON c.actual}"
  ) (lib.filterAttrs (_: c: c.actual != c.expected) cases);
in
{
  perSystem =
    { pkgs, system, ... }:
    {
      testSizes.checks = lib.optionalAttrs (system == "x86_64-linux") {
        structure-sandbox-posture = {
          class = "medium";
          measured = false;
        };
      };
      checks = lib.optionalAttrs (system == "x86_64-linux") {
        structure-sandbox-posture =
          pkgs.runCommand "structure-sandbox-posture"
            {
              meta.description = "structural check: the sandbox secret and unit rules give exactly each synthetic case's problems";
            }
            ''
              ${lib.concatMapStrings (m: "echo ${lib.escapeShellArg m}\n") mismatches}
              ${lib.optionalString (mismatches != [ ]) "exit 1"}
              touch $out
            '';
      };
    };
}
