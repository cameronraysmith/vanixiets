# A Mac's Tern session service: Tern's own launch agent file, declared, on the
# mesh address with the relay off and the declared attach keys. It takes effect
# on a Mac whose record in flake.lib.tern.hosts has a sessionHost.
# The keys file is a store path that only the home generation keeps alive, so
# the agent file is of no use copied elsewhere.
{ config, lib, ... }:
let
  inherit (config.flake.lib) mesh tern;

  # Shell that makes launchd run `source`, whose ProgramArguments are `words`,
  # as `label` in the account's background domain. It judges the job launchd
  # has loaded, not the file: a job left on old arguments would go on admitting
  # a withdrawn key, so every way to end there fails. The arguments are read
  # from `launchctl print`, whose layout Apple does not promise: if every
  # activation reports other arguments after a macOS update, look at
  # ternArguments first.
  loadAgent =
    {
      label,
      source,
      words,
      launchctl ? "/bin/launchctl",
    }:
    ''
      ternJob="user/$(id -u)/${label}"
      ternPlist="$HOME/Library/LaunchAgents/${label}.plist"
      ternWant=${lib.escapeShellArg (lib.concatStringsSep "\n" words)}
      ternLoaded() { ${launchctl} print "$ternJob" > /dev/null 2>&1; }
      ternArguments() {
        ${launchctl} print "$ternJob" 2> /dev/null | sed -n '/^\targuments = {$/,/^\t}$/s/^\t\t//p'
      }
      ternFail() {
        echo "tern: $1; everything else in this activation is done, and running it again is safe" >&2
        echo "tern: to load it by hand: launchctl bootout $ternJob; launchctl bootstrap ''${ternJob%/*} '$ternPlist'" >&2
        exit 1
      }
      if [ -v DRY_RUN ]; then
        echo "would load ${label} from ${source}"
      elif ! cmp -s ${source} "$ternPlist" || [ "$(ternArguments)" != "$ternWant" ]; then
        if ternLoaded; then
          # Its status says nothing while the job is on its way out; the wait does.
          ${launchctl} bootout "$ternJob" || true
          for _ in $(seq 40); do
            ternLoaded || break
            sleep 0.5
          done
          if ternLoaded; then
            ternFail "${label} still runs with its old arguments, and its file is unchanged"
          fi
        fi
        mkdir -p "$HOME/Library/LaunchAgents"
        install -m 0644 ${source} "$ternPlist"
        ${launchctl} bootstrap "''${ternJob%/*}" "$ternPlist" || ternFail "launchd did not load ${label}, so no service runs"
        if [ "$(ternArguments)" != "$ternWant" ]; then
          ternFail "launchd loaded ${label} with other arguments than its file has"
        fi
      fi
    '';
in
{
  flake.lib.ternLoadAgent = loadAgent;

  flake.modules.homeManager.tern =
    {
      config,
      lib,
      pkgs,
      osConfig ? null,
      flake,
      ...
    }:
    let
      home = config.home.homeDirectory;
      label = "so.stencil.tern.remote";
      hostName = if osConfig == null then null else osConfig.networking.hostName;
      record = if hostName == null then null else flake.lib.tern.hosts.${hostName} or null;
      enabled =
        pkgs.stdenv.hostPlatform.isDarwin && record != null && record.viewer && record.sessionHost != null;
      plist =
        name: value: pkgs.writeText "${name}.plist" (lib.generators.toPlist { escape = true; } value);
      cfg = config.vanixiets.tern.sessionAgent;
    in
    {
      options.vanixiets.tern.sessionAgent = lib.mkOption {
        type = lib.types.nullOr lib.types.raw;
        default =
          if !enabled then
            null
          else
            {
              Label = label;
              # Tern finds its service after updating itself by the words
              # `remote` and `serve` in this file, so launchd.agents, which
              # wraps every command, cannot declare it.
              ProgramArguments = [
                "/Applications/Tern.app/Contents/MacOS/tern"
                "remote"
                "serve"
                "--user"
                "--state-dir"
                config.vanixiets.tern.stateDir
                "--listen"
                "[${mesh.addressOf mesh.instance hostName}]:8376"
                "--relay"
                "none"
                "--authorized-keys"
                "${tern.attachKeysFile pkgs record.sessionHost}"
              ];
              RunAtLoad = true;
              KeepAlive = true;
              LimitLoadToSessionType = "Background";
              MaterializeDatalessFiles = true;
              StandardErrorPath = "${home}/Library/Logs/tern-remote.log";
            };
        description = "The launch agent of this Mac's Tern session service, or null where it serves none.";
      };

      config = lib.mkIf (cfg != null) {
        # The step may fail the activation, so every other one runs first.
        home.activation.ternSessionAgent = lib.hm.dag.entryAfter (lib.remove "ternSessionAgent" (lib.attrNames config.home.activation)) ''
          ${loadAgent {
            inherit label;
            source = plist label cfg;
            words = cfg.ProgramArguments;
          }}
          # launchd reads this directory only at a desktop sign-in, so an agent
          # of the background session needs one there that loads it.
          run install -m 0644 ${
            plist "${label}-login" {
              Label = "${label}-login";
              ProgramArguments = [
                "/bin/sh"
                "-c"
                ''d="user/$(/usr/bin/id -u)"; /bin/launchctl print "$d/${label}" >/dev/null 2>&1 || exec /bin/launchctl bootstrap "$d" "$HOME/Library/LaunchAgents/${label}.plist"''
              ];
              RunAtLoad = true;
            }
          } "$HOME/Library/LaunchAgents/${label}-login.plist"
        '';
      };
    };
}
