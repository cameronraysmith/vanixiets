# checks.x86_64-linux.service-files-backup-obligations: the judge of
# flake.lib.serviceFilesBackupObligations (modules/nixos/service-files-backup.nix)
# accepts a host whose job covers its services' files, a host that runs none of
# the services, and one that awaits its backup's secrets.
#
# Each mutant changes one fact of the accepted host, and the judge finds exactly
# one problem in it:
#   - no job (noJob);
#   - a job no failure notice names (notNotified);
#   - PostgreSQL's repository, where a day's last snapshot would replace the
#     databases' (sharedRepository);
#   - files on two datasets, of which one snapshot holds only one (twoDatasets),
#     or on a file system without snapshots (notZfs);
#   - a key inside a directory uploaded as it is (keyUploadedPlain).
{ self, lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    let
      accepted = {
        services = [
          {
            title = "Forge";
            plain = [
              "/var/lib/forge/repositories"
              "/var/lib/forge/data"
            ];
            excluded = [ "/var/lib/forge/data/keys" ];
            keys = [
              "/var/lib/forge/secret"
              "/var/lib/forge/data/keys/token"
            ];
          }
        ];
        awaiting = false;
        job.repository = "bucket/host-service-files";
        postgresqlJob.repository = "bucket/host";
        fileSystems = {
          "/" = {
            device = "pool/root";
            fsType = "zfs";
          };
          "/var/lib/for".fsType = "ext4";
        };
        notifiedUnits = [ "restic-backups-service-files" ];
      };
      mutant = change: accepted // change // { problems = 1; };
      cases = {
        accepted = accepted // {
          problems = 0;
        };
        noServices = accepted // {
          services = [ ];
          job = null;
          problems = 0;
        };
        awaitingSecrets = accepted // {
          awaiting = true;
          job = null;
          problems = 0;
        };
        noJob = mutant { job = null; };
        notNotified = mutant { notifiedUnits = [ "restic-backups-postgresql" ]; };
        sharedRepository = mutant { job.repository = "bucket/host"; };
        twoDatasets = mutant {
          fileSystems = accepted.fileSystems // {
            "/var/lib/forge/data" = {
              device = "pool/data";
              fsType = "zfs";
            };
          };
        };
        notZfs = mutant { fileSystems."/".fsType = "ext4"; };
        keyUploadedPlain = mutant {
          services = map (service: service // { excluded = [ ]; }) accepted.services;
        };
      };
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks = {
        service-files-backup-obligations.class = "small";
      };
      checks.service-files-backup-obligations = self.lib.mkJudgeCheck pkgs {
        name = "service-files-backup-obligations";
        judge = case: self.lib.serviceFilesBackupObligations.problems (removeAttrs case [ "problems" ]);
        inherit cases;
      };
    };
}
