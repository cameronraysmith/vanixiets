# checks.x86_64-linux.mesh-dns-sites: a dnsmasq with the resolvers' answering
# settings (flake.lib.meshDnsAnswers, modules/nixos/mesh-dns.nix) answers the
# site domain and every name under it with the site host's mesh address, except
# a name that has a record of its own, and sends no question about them on.
# Of a name in `exactRecords` it answers the address alone: its mail record and
# a name below it come from elsewhere.
#
# The records are fixtures, one of them under the site domain. A second dnsmasq
# stands in for quad9 and answers every name, so a question that was sent on
# comes back with that server's address. A name that only ends like the site
# domain is asked too, to show that such a question is seen.
#
# Each mutant must fail: three lack a setting, the wildcard, the `local` line or
# the record under the site domain, and one answers the exact name as a mesh web
# service's.
{ self, lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    let
      inherit (self.lib) fleet hosts;
      siteAddress = hosts.${fleet.siteHost}.address;
      member = {
        name = "member.example.internal";
        address = "fd09::1";
      };
      machine = {
        name = "machine.${fleet.siteDomain}";
        address = "fd09::2";
      };
      exact = {
        name = "exact.example.org";
        address = "fd09::3";
      };
      answers =
        records:
        self.lib.meshDnsAnswers {
          inherit records;
          webRecords = [ ];
          exactRecords = [ exact ];
        };
      settings = answers [
        member
        machine
      ];
      mutants = {
        no-wildcard = settings // {
          address = lib.remove "/${fleet.siteDomain}/${siteAddress}" settings.address;
        };
        no-local = settings // {
          local = lib.remove "/${fleet.siteDomain}/" settings.local;
        };
        no-record = answers [ member ];
        exact-as-service = self.lib.meshDnsAnswers {
          records = [
            member
            machine
            exact
          ];
          webRecords = [ exact ];
          exactRecords = [ ];
        };
      };
      configFile =
        name: value:
        pkgs.writeText "dnsmasq-${name}.conf" (
          lib.generators.toKeyValue { listsAsDuplicateKeys = true; } value
        );
      elsewhere = {
        A = "192.0.2.1";
        AAAA = "2001:db8::1";
      };
      mail = "10 mail.example.org.";
      # name, question, expected answer
      questions = [
        "${fleet.siteDomain} AAAA ${siteAddress}"
        "${fleet.siteDomain} A none"
        "app.${fleet.siteDomain} AAAA ${siteAddress}"
        "app.${fleet.siteDomain} A none"
        "docs.app.${fleet.siteDomain} AAAA ${siteAddress}"
        "${machine.name} AAAA ${machine.address}"
        "${machine.name} A none"
        "${member.name} AAAA ${member.address}"
        "not${fleet.siteDomain} A ${elsewhere.A}"
        "${exact.name} AAAA ${exact.address}"
        # Passed on, so the name must have no public address.
        "${exact.name} A ${elsewhere.A}"
        "${exact.name} MX ${mail}"
        "below.${exact.name} A ${elsewhere.A}"
        "below.${exact.name} AAAA ${elsewhere.AAAA}"
      ];
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks = {
        mesh-dns-sites.class = "small";
      };
      checks.mesh-dns-sites =
        pkgs.runCommand "mesh-dns-sites"
          {
            nativeBuildInputs = [
              pkgs.dnsmasq
              pkgs.dig
            ];
            __darwinAllowLocalNetworking = true;
          }
          ''
            # A dnsmasq with the configuration $1 on port $2, asking port $3.
            serve() {
              dnsmasq --keep-in-foreground --conf-file="$1" --pid-file= --no-resolv --no-hosts \
                --listen-address=127.0.0.1 --bind-interfaces --port="$2" ''${3:+--server=127.0.0.1#$3} &
              server=$!
              for _ in $(seq 50); do
                dig +tries=1 +time=1 -p "$2" @127.0.0.1 version.bind CH TXT > /dev/null 2>&1 && return
                sleep 0.1
              done
              echo "FAIL: dnsmasq with $1 does not answer"
              exit 1
            }

            # Whether the server on port $1 gives every expected answer.
            judge() {
              local bad=0 name type want got
              while read -r name type want; do
                got=$(dig +short +tries=2 +time=5 -p "$1" @127.0.0.1 "$type" "$name")
                if [ "''${got:-none}" != "$want" ]; then
                  echo "  $name $type: ''${got:-none}, expected $want"
                  bad=1
                fi
              done < ${pkgs.writeText "questions" (lib.concatLines questions)}
              return "$bad"
            }

            serve ${
              configFile "elsewhere" {
                address = map (address: "/#/${address}") (lib.attrValues elsewhere);
                mx-host = "${exact.name},mail.example.org,10";
              }
            } 5400
            elsewhere=$server

            serve ${configFile "sites" settings} 5401 5400
            judge 5401 || { echo "FAIL: the resolvers' settings give another answer"; exit 1; }
            kill "$server"

            port=5402
            ${lib.concatStrings (
              lib.mapAttrsToList (name: value: ''
                serve ${configFile name value} "$port" 5400
                echo "mutant ${name}:"
                if judge "$port"; then echo "FAIL: the mutant ${name} is accepted"; exit 1; fi
                kill "$server"
                port=$((port + 1))
              '') mutants
            )}
            kill "$elsewhere"
            touch $out
          '';
    };
}
