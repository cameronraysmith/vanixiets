# Holds the `claude-sandbox-setup` and `sandbox-setup` apps
# (modules/apps/sandbox-setup.nix and its .sh sidecar), the sandbox setup step,
# the bootstrap a Claude Code cloud environment's setup box holds, and the
# install shim scripts/sandbox-bootstrap.sh. Evaluation-time obligations: the
# asserts fire when this attribute is evaluated, over each package's script
# text; its build depends on both packages, whose writeShellApplication builds
# shellcheck them.
#
# - the bootstrap is at most 200 columns per line, a tab counting 8, since the
#   platform refuses a wider setup-script line (A187);
# - the bootstrap that the app module's comment and the claude-sandbox
#   README document, and the shim's `nix run` command, equal the lines
#   generated here from lib/caches.nix;
# - each script realises with `--max-jobs 0 --option builders ''`, so a
#   profile's closure is never built;
# - its C, S and K are the two caches' entries in lib/caches.nix, S and K as
#   bash arrays expanded only quoted, since the Q97 probe saw an unquoted
#   string split into arguments;
# - it ends in `exit 0`, since a non-zero setup step stops the session from
#   starting, and so does the shim, which the build also shellchecks;
# - `sandbox-setup` and the shim share the prefix of the line printed when no
#   profile is selected, by which the shim logs that outcome, and no profile
#   is named root, so a root-running platform selects one only by name;
# - each profile in `flake.lib.sandboxSetupProfiles` names its home
#   configuration's user, home and bootstrap report directory.
{
  config,
  lib,
  self,
  ...
}:
let
  caches = import ../../lib/caches.nix;
  hosts = [
    "cache.scientistexperience.net"
    "cache.nixos.org"
  ];
  pick =
    prefix: entries:
    let
      picked = lib.filter (e: lib.any (h: lib.hasPrefix (prefix h) e) hosts) entries;
    in
    assert lib.assertMsg (
      lib.length picked == lib.length hosts
    ) "lib/caches.nix must name exactly one entry per host in ${toString hosts}";
    picked;
  substituters = pick (h: "https://${h}") caches.substituters;
  publicKeys = pick (h: "${h}-") caches.publicKeys;
  fleetCache = lib.head (lib.filter (lib.hasPrefix "https://${lib.head hosts}") substituters);

  # One `nix run` command split with `\` continuations: the platform refuses a
  # setup-script line wider than 200 columns, a tab counting 8 (A187).
  nixRun = head: app: [
    "${head} \\"
    "  --option substituters ${lib.escapeShellArg (lib.concatStringsSep " " substituters)} \\"
    "  --option trusted-public-keys ${lib.escapeShellArg (lib.concatStringsSep " " publicKeys)} \\"
    "  --option accept-flake-config false \\"
    "  ${lib.escapeShellArg "git+https://github.com/cameronraysmith/vanixiets?ref=main&shallow=1#${app}"}"
  ];
  bootstrap = [ "#!/bin/bash" ] ++ nixRun "nix run" "claude-sandbox-setup" ++ [ "exit 0" ];
  columns = line: lib.stringLength line + 7 * (lib.length (lib.splitString "\t" line) - 1);
  wide = lib.filter (line: columns line > 200) bootstrap;
  documents = {
    "modules/apps/sandbox-setup.nix" = lib.concatMapStrings (l: "  #   ${l}\n") bootstrap;
    "modules/home/users/claude-sandbox/README.md" = lib.concatLines bootstrap;
    "scripts/sandbox-bootstrap.sh" = lib.concatStringsSep "\n" (
      nixRun "SANDBOX_PROFILE=$profile nix --extra-experimental-features 'nix-command flakes' run" "sandbox-setup"
    );
  };
  undocumented = lib.filter (
    file: !lib.hasInfix documents.${file} (builtins.readFile (../.. + "/${file}"))
  ) (lib.attrNames documents);

  sidecar = "modules/apps/sandbox-setup.sh";
  shim = ../../scripts/sandbox-bootstrap.sh;
  shimLast = lib.last (lib.filter (line: line != "") (lib.splitString "\n" (builtins.readFile shim)));
  noProfile = "sandbox-setup: no sandbox profile";
  assignments = [
    "C=${lib.escapeShellArg fleetCache}"
    "S=(${lib.escapeShellArgs substituters})"
    "K=(${lib.escapeShellArgs publicKeys})"
  ];
  quoted = [
    "\"\${S[*]}\""
    "\"\${K[*]}\""
    "\"\${O[@]}\""
  ];

  profiles = config.flake.lib.sandboxSetupProfiles;
  mismatched = lib.filter (profile: profile != null) (
    lib.mapAttrsToList (
      profile: p:
      let
        hm = self.homeConfigurations."${profile}@x86_64-linux".config;
        actual = {
          user = hm.home.username;
          home = hm.home.homeDirectory;
          logDirectory = hm.vanixiets.sandbox.bootstrapReport.directory;
        };
      in
      if actual == p then null else "${profile}: ${builtins.toJSON p} != ${builtins.toJSON actual}"
    ) profiles
  );

  # The obligations one setup package's script text must meet.
  holds =
    name: script:
    let
      lines = lib.filter (line: line != "") (
        map (line: lib.head (builtins.match "[[:space:]]*(.*)" line)) (lib.splitString "\n" script)
      );
      text = builtins.replaceStrings [ "\n" ] [ " " ] script;
      unquoted = builtins.replaceStrings quoted (map (_: "") quoted) text;
      missing = lib.filter (a: !lib.elem a lines) assignments;
    in
    assert lib.assertMsg (lib.hasInfix "--max-jobs 0 --option builders ''" text)
      "${name} must realise with `--max-jobs 0 --option builders ''`, never building a profile's closure";
    assert lib.assertMsg (
      missing == [ ]
    ) "${name} must set, from lib/caches.nix: ${lib.concatStringsSep " | " missing}";
    assert lib.assertMsg
      (
        lib.all (v: lib.length (lib.filter (lib.hasPrefix "${v}=") lines) == 1) [
          "C"
          "S"
          "K"
          "O"
        ]
        && lib.hasPrefix "O=(" (lib.findFirst (lib.hasPrefix "O=") "" lines)
        && lib.all (q: lib.hasInfix q text) quoted
      )
      "${name} must set C, S, K and O once each, O as a bash array, and expand them as ${lib.concatStringsSep ", " quoted}";
    assert lib.assertMsg (
      builtins.match ".*\\$\\{?[SKO]([^A-Za-z0-9_].*)?" unquoted == null
    ) "${name} expands S, K or O other than as ${lib.concatStringsSep ", " quoted}";
    assert lib.assertMsg (
      lib.last lines == "exit 0"
    ) "${sidecar} must end in `exit 0`, not `${lib.last lines}`";
    true;
in
{
  perSystem =
    {
      pkgs,
      system,
      config,
      ...
    }:
    let
      packages = {
        inherit (config.packages) claude-sandbox-setup sandbox-setup;
      };
    in
    {
      testSizes.checks = lib.optionalAttrs (system == "x86_64-linux") {
        claude-sandbox-setup-script.class = "small";
      };
      checks = lib.optionalAttrs (system == "x86_64-linux") {
        claude-sandbox-setup-script =
          assert lib.assertMsg (wide == [ ])
            "the setup box's bootstrap has lines over 200 columns (a tab counts 8), which the platform refuses (A187): ${lib.concatStringsSep " | " wide}";
          assert lib.assertMsg (undocumented == [ ])
            "the `nix run` command generated from lib/caches.nix is not written verbatim in: ${lib.concatStringsSep ", " undocumented}; expected:\n${
              lib.concatStringsSep "\n" (lib.mapAttrsToList (file: d: "${file}:\n${d}") documents)
            }";
          assert lib.assertMsg (mismatched == [ ])
            "flake.lib.sandboxSetupProfiles disagrees with the home configurations' user, home or bootstrap report directory: ${lib.concatStringsSep "; " mismatched}";
          assert lib.all lib.id (lib.mapAttrsToList (name: package: holds name package.text) packages);
          assert lib.assertMsg (
            shimLast == "exit 0"
          ) "scripts/sandbox-bootstrap.sh must end in `exit 0`, not `${shimLast}`";
          assert lib.assertMsg
            (
              lib.hasInfix noProfile packages.sandbox-setup.text
              && lib.hasInfix "grep -q '${noProfile}'" (builtins.readFile shim)
            )
            "sandbox-setup's no-profile line and the grep in scripts/sandbox-bootstrap.sh that logs it must share the prefix `${noProfile}`";
          assert lib.assertMsg (
            !(profiles ? root)
          ) "no profile may be named root, since sandbox-setup falls back to the invoking user's name";
          pkgs.runCommand "claude-sandbox-setup-script" { nativeBuildInputs = [ pkgs.shellcheck ]; } ''
            ${lib.concatMapStrings (package: "test -x ${lib.getExe package}\n") (lib.attrValues packages)}
            shellcheck ${shim}
            touch "$out"
          '';
      };
    };
}
