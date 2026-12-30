# checks.x86_64-linux.darwin-mesh-resolver-flags: every darwin machine's
# /etc/resolver files for the mesh zones, the fleet domain and the site domain,
# ask configd for AAAA records only (finding F34, design D7).
#
# A resolver file without a `flags` line inherits configd's global query
# flags. On a Mac with no IPv6 default route those flags request A records
# only, and getaddrinfo with AI_ADDRCONFIG then never asks for the AAAA records
# that are the mesh zones' only records. configd reads the first `flags` line of
# the file, case-insensitively, and its words replace those inherited flags
# (configd-1405.100.8 dnsinfo/dnsinfo_flatfile.c:74,380-394,520-522). The judge
# below therefore reads only that line and needs exactly `aaaa` in it: the
# A question for a mesh zone would otherwise stall getaddrinfo for 30 s when
# both resolvers are unreachable, even for names /etc/hosts answers
# (modules/system/mesh-dns.nix).
#
# The host list is the darwin machines of clan.inventory (static data); the
# rendered texts are evaluated only when this check is. The judge runs over
# two mutants first and must reject each: a file without a `flags` line, and
# one whose first `flags` line is `a aaaa`. The texts are platform-independent,
# so the check runs on x86_64-linux only, where nixbot builds.
{ self, lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    let
      darwinHosts = builtins.attrNames (
        lib.filterAttrs (_: machine: machine.machineClass == "darwin") self.clan.inventory.machines
      );
      zones = [
        self.lib.fleet.domain
        self.lib.fleet.siteDomain
      ];
      etcFile =
        host: zone: self.darwinConfigurations.${host}.config.environment.etc."resolver/${zone}" or null;
      files = lib.concatMap (
        host:
        map (
          zone:
          let
            file = etcFile host zone;
          in
          assert lib.assertMsg (
            file != null && file.enable
          ) "darwin-mesh-resolver-flags: ${host} renders no enabled /etc/resolver/${zone}";
          {
            name = "${host}-${zone}";
            path = pkgs.writeText "resolver-${host}-${zone}" file.text;
          }
        ) zones
      ) darwinHosts;
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks = {
        darwin-mesh-resolver-flags.class = "small";
      };
      checks.darwin-mesh-resolver-flags =
        assert lib.assertMsg (
          darwinHosts != [ ]
        ) "darwin-mesh-resolver-flags: no darwin machines in the inventory";
        pkgs.runCommand "darwin-mesh-resolver-flags" { } ''
          set -uo pipefail
          # Whether the words after the first line whose first word is `flags`
          # are `aaaa` alone.
          asks_aaaa_only() {
            awk '
              tolower($1) == "flags" { for (i = 2; i <= NF; i++) got[tolower($i)] = 1; found = 1; exit }
              END {
                if (!found || !("aaaa" in got)) exit 1
                for (k in got) if (k != "aaaa") exit 1
              }' "$1"
          }

          printf 'nameserver fd09::53\n' > no-flags
          printf 'nameserver fd09::53\nflags a aaaa\nflags aaaa\n' > a-aaaa
          for mutant in no-flags a-aaaa; do
            if asks_aaaa_only "$mutant"; then echo "FAIL: the judge accepts mutant $mutant"; exit 1; fi
            echo "mutant $mutant rejected"
          done

          failed=0
          ${lib.concatMapStrings (f: ''
            if asks_aaaa_only ${f.path}; then
              echo "ok: ${f.name}"
            else
              echo "FAIL: ${f.name}'s first \`flags\` line is not exactly \`flags aaaa\`:"
              cat ${f.path}
              failed=1
            fi
          '') files}
          [ "$failed" = 0 ] || exit 1
          touch $out
        '';
    };
}
