# checks.x86_64-linux.tincr-invitation-hooks: cinnabar's tincr invitation
# hooks, as its configuration installs them, give an invitee the address
# flake.lib.mesh.addressOf derives from its name. invitation-created appends
# the Subnet line to the invitation; invitation-accepted appends it to a host
# file holding only a key, and leaves one that has a Subnet unchanged. The
# mutant whose hooks slice the name's hash in the wrong place must be
# rejected. That tincd runs the hooks is judged by
# vmTests.x86_64-linux.tincr-mesh.
#
# The check runs the /etc sources cinnabar installs rather than the service's
# own hook functions, so it judges the deployed scripts; evaluating it
# evaluates cinnabar's configuration.
{ self, config, ... }:
let
  inherit (config.flake.lib) mesh;
  net = mesh.instance;
  names = [
    "pixel11"
    "device_in_no_registry"
  ];
in
{
  perSystem =
    {
      pkgs,
      lib,
      system,
      ...
    }:
    let
      etc = self.nixosConfigurations.cinnabar.config.environment.etc;
    in
    {
      testSizes.checks = lib.optionalAttrs (system == "x86_64-linux") {
        tincr-invitation-hooks = {
          class = "medium";
          measured = false;
        };
      };
      checks = lib.optionalAttrs (system == "x86_64-linux") {
        tincr-invitation-hooks =
          pkgs.runCommand "tincr-invitation-hooks"
            {
              created = etc."tinc/${net}/invitation-created".source;
              accepted = etc."tinc/${net}/invitation-accepted".source;
              cases = lib.concatMapStrings (name: "${name} ${mesh.addressOf net name}\n") names;
              passAsFile = [ "cases" ];
            }
            ''
              # judge <invitation-created> <invitation-accepted>
              judge() {
                local failed=0 name address expected
                while read -r name address; do
                  expected="Subnet = $address/128"
                  printf 'Name = %s\n' "$name" > invitation
                  NODE=$name INVITATION_FILE=invitation "$1"
                  if [ "$(tail -n 1 invitation)" != "$expected" ]; then
                    echo "FAIL: $name's invitation ends: $(tail -n 1 invitation); expected: $expected"
                    failed=1
                  fi
                  printf 'Ed25519PublicKey = key\n' > host
                  NODE=$name HOST_FILE=host "$2"
                  if [ "$(cat host)" != "$(printf 'Ed25519PublicKey = key\n%s' "$expected")" ]; then
                    echo "FAIL: $name's host file: $(cat host)"
                    failed=1
                  fi
                  cp host declared
                  NODE=$name HOST_FILE=host "$2"
                  if ! cmp -s host declared; then
                    echo "FAIL: a host file with a Subnet changed: $(cat host)"
                    failed=1
                  fi
                done < "$casesPath"
                return $failed
              }

              judge "$created" "$accepted"

              sed 's/hash:4:4/hash:0:4/' "$created" > created-mutant
              sed 's/hash:4:4/hash:0:4/' "$accepted" > accepted-mutant
              chmod +x created-mutant accepted-mutant
              for hook in created accepted; do
                if cmp -s "''${!hook}" "$hook-mutant"; then
                  echo "FAIL: the mutant changed nothing in invitation-$hook"
                  exit 1
                fi
              done
              if judge ./created-mutant ./accepted-mutant > mutant.out; then
                echo "FAIL: hooks slicing the hash in the wrong place were accepted"
                exit 1
              fi
              echo "mutant slicing the hash in the wrong place rejected: $(head -n 1 mutant.out)"
              touch $out
            '';
      };
    };
}
