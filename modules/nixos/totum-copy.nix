# The nightly copy of a totum's data, `vanixiets.totumCopies.<unit>`, made by
# <unit>-copy.service in time for the host's backup (./postgresql-backup.nix).
# The running server makes it, so it is one moment of the database. The files
# beside questions come after it, as `scores`: they are only ever added, so the
# folder has each one that the copy names.
{ config, ... }:
let
  inherit (config.flake.lib) stages;
in
{
  flake.modules.nixos.totum-copy =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      inherit (lib) mkOption types;
    in
    {
      options.vanixiets.totumCopies = mkOption {
        type = types.attrsOf (
          types.submodule (
            { name, ... }:
            {
              options = {
                program = mkOption {
                  type = types.str;
                  description = "Path to the totum program that the unit runs; its subcommand `copy` creates the backup.";
                };
                upload = mkOption {
                  type = types.bool;
                  default = true;
                  description = "Whether the host's backup takes the newest copy off the host, encrypted. `<unit>-backup-check` then has to be among the host's reported units.";
                };
                directory = mkOption {
                  type = types.str;
                  readOnly = true;
                  default = "/var/lib/${name}/copies";
                  description = "Where the copies are, as `totum_<unix time>.db`, for three days. A copy has its name only once it is whole. They hold everything people wrote, unencrypted.";
                };
              };
            }
          )
        );
        default = { };
        description = "The units and users that run a totum with its database at /var/lib/<unit>/totum.db, and get a nightly copy of it.";
      };

      config.systemd.services = lib.mapAttrs' (
        unit: totum:
        lib.nameValuePair "${unit}-copy" {
          description = "Copy the database of ${unit} for the host's backup";
          startAt = "*-*-* 02:00:00 UTC";
          restartIfChanged = false;
          # Without the server the program would open the database itself, and keep
          # a server that starts from doing so.
          requisite = [ "${unit}.service" ];
          after = [ "${unit}.service" ];
          path = [ pkgs.findutils ];
          script = ''
            mkdir -p ${totum.directory}
            new=${totum.directory}/totum_$(date +%s).db
            ${totum.program} copy /var/lib/${unit}/totum.db "$new.new"
            mv "$new.new" "$new"
            files=${totum.directory}/scores
            rm -rf "$files.new"
            mkdir -p /var/lib/${unit}/scores "$files.new"
            # Links, so they take no room. One that is being written ends in .new.
            find /var/lib/${unit}/scores -maxdepth 1 -type f ! -name '*.new' -exec ln -t "$files.new" {} +
            rm -rf "$files" && mv "$files.new" "$files"
            find ${totum.directory} -maxdepth 1 -type f -name 'totum_*' -mmin +4320 -delete
          '';
          serviceConfig = stages.hardening // {
            Type = "oneshot";
            User = unit;
            Group = unit;
            StateDirectory = unit;
            StateDirectoryMode = "0700";
            # The socket beside the database, on which the server is asked.
            RestrictAddressFamilies = "AF_UNIX";
            PrivateNetwork = true;
          };
        }
      ) config.vanixiets.totumCopies;
    };
}
