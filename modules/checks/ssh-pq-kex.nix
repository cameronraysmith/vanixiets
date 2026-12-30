# checks.x86_64-linux.ssh-pq-kex: the judge of flake.lib.sshPqKexProblems
# (modules/home/core/ssh.nix), which every home asserts, accepts the
# post-quantum KexAlgorithms only with a client version of 9.9 or later. It
# finds exactly one problem in each mutant: the setting with no recorded
# version, with 9.8p1, and moved out of `Host *`. The fixtures are literals,
# so the check runs on x86_64-linux only.
{ self, lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    let
      hybrids = "^mlkem768x25519-sha256,sntrup761x25519-sha512";
      block = kex: { data.KexAlgorithms = kex; };
      plain = {
        "*.example" = {
          data.Compression = true;
        };
      };
      cases = {
        renderedOnRecorded = {
          settings = plain // {
            "*" = block hybrids;
          };
          version = "10.5p1";
          problems = 0;
        };
        # 9.10 is later than 9.9, which a string comparison gets wrong.
        renderedOnLaterMinor = {
          settings = {
            "*" = block hybrids;
          };
          version = "9.10";
          problems = 0;
        };
        absentWithoutVersion = {
          settings = plain;
          version = null;
          problems = 0;
        };
        absentOnOld = {
          settings = plain;
          version = "9.8p1";
          problems = 0;
        };
        # Names older ssh knows, and a removal, which ssh does not validate.
        olderNamesOnOld = {
          settings = {
            "*" = block "^sntrup761x25519-sha512@openssh.com";
            "*.example" = block "-mlkem768x25519-sha256";
          };
          version = "9.8p1";
          problems = 0;
        };
        renderedWithoutVersion = {
          settings = {
            "*" = block hybrids;
          };
          version = null;
          problems = 1;
        };
        renderedOnOld = {
          settings = {
            "*" = block hybrids;
          };
          version = "9.8p1";
          problems = 1;
        };
        renderedInOtherBlockOnOld = {
          settings = plain // {
            "*.vanixiets.internal" = block [
              "mlkem768x25519-sha256"
              "curve25519-sha256"
            ];
          };
          version = "8.9p1";
          problems = 1;
        };
      };
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks = {
        ssh-pq-kex = {
          class = "medium";
          measured = false;
        };
      };
      checks.ssh-pq-kex = self.lib.mkJudgeCheck pkgs {
        name = "ssh-pq-kex";
        judge = case: self.lib.sshPqKexProblems { inherit (case) settings version; };
        inherit cases;
      };
    };
}
