# flake.modules.nixos.caddy-logs: what every log of a host's Caddy leaves out,
# and how long a site's file is kept.
#
# An address can hold private words after its `?`: what a reader typed, or the
# code of a sign-in. Caddy writes the whole request into a site's file and, when
# the server behind the site does not answer, into the journal. So both logs cut
# the address at the first `?` or `#` and have no headers: `Referer` and
# `Location` hold addresses too, ntfy takes the text of a message from a header,
# and programs send keys in headers that Caddy does not know as secret.
#
# The settings are the default of every site. An assertion refuses a site whose
# `logFormat` is another, or whose `extraConfig` has a `log`, unless that log is
# discarded.
_: {
  flake.modules.nixos.caddy-logs =
    { config, lib, ... }:
    let
      inherit (config.services.caddy) logDir virtualHosts;
      # Caddy begins a new file each midnight (UTC) for a site that was asked
      # since Caddy started. By default it would keep only ten old ones.
      rolling = ''
        roll_at 00:00
        roll_keep 31
      '';
      format = ''
        format filter {
          request>uri regexp "[?#].*" ""
          request>headers delete
          resp_headers delete
        }
      '';
      # The only `log` that a site's extraConfig may have.
      discarded = "log( [a-z]+)? [{][[:space:]]*output discard[[:space:]]*[}]";
      logsItself =
        text:
        lib.any (line: builtins.match "[[:space:]]*log([[:space:]].*)?" line != null) (
          lib.splitString "\n" (lib.concatStrings (lib.filter lib.isString (builtins.split discarded text)))
        );
      logOf = host: ''
        output file ${logDir}/access-${lib.replaceStrings [ "/" " " ] [ "_" "_" ] host}.log {
          ${rolling}
        }
        ${format}
      '';
    in
    {
      options.services.caddy.virtualHosts = lib.mkOption {
        type = lib.types.attrsOf (
          lib.types.submodule (
            { config, ... }:
            {
              config.logFormat = lib.mkDefault (logOf config.hostName);
            }
          )
        );
      };

      config = {
        assertions = lib.mapAttrsToList (name: site: {
          assertion =
            lib.elem site.logFormat [
              null
              "output discard"
              (logOf site.hostName)
            ]
            && !logsItself site.extraConfig;
          message = "services.caddy.virtualHosts.\"${name}\" sets a log of its own in logFormat or extraConfig, which could hold what follows the ? of an address. Leave logFormat at the default of modules/nixos/caddy-logs.nix, or discard the log.";
        }) virtualHosts;

        # The default log, which goes to the journal.
        services.caddy.logFormat = ''
          level ERROR
          ${format}
        '';

        # A reload leaves an open file with the rolling that it was opened with.
        systemd.services.caddy.restartTriggers = [ rolling ];

        # Caddy removes only files that it rolled, and only for a site that it
        # still has. An open file is never this old, because it is new each day.
        systemd.tmpfiles.settings.caddy-logs.${logDir}.e.age = "m:30d";
      };
    };
}
