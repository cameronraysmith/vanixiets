# Throwaway keys and broken encryption for the tests of the services' own
# off-host copies (flake.modules.nixos.postgresql-backup).
_: {
  flake.lib.ownCopyTestKeys =
    { pkgs, lib }:
    rec {
      softRootKey = pkgs.buildGoModule {
        pname = "age-plugin-softroot";
        inherit (pkgs.age) version src vendorHash;
        postPatch = ''
          mkdir tag/internal/age-plugin-softroot
          cp ${./own-copy-keys/root-key.go} tag/internal/age-plugin-softroot/main.go
        '';
        subPackages = [ "tag/internal/age-plugin-softroot" ];
        doCheck = false;
      };

      # Encrypting that fails, and encrypting that says nothing is wrong.
      broken = {
        failing = pkgs.writeShellScriptBin "age" "exec ${lib.getExe pkgs.age} -R /dev/null";
        empty = pkgs.writeShellScriptBin "age" "exec cat > /dev/null";
      };

      # Shell text with age and softRootKey on PATH: the identities root-1, root-2,
      # recovery and machine, and `recipients`, which leaves the machine's out.
      makeKeys = lib.removeSuffix "\n" ''
        # In place of the two root keys and the recovery key, and a machine's.
        for root in root-1 root-2; do age-plugin-softroot --new $root > $root.both; done
        for root in root-1 root-2; do head -n 1 $root.both > $root; tail -n 1 $root.both >> recipients; done
        for key in recovery machine; do age-keygen -pq -o $key; done
        age-keygen -y recovery >> recipients
      '';

      # Python text for a test whose machine is `idp` and which has BROKEN, the
      # paths of `broken`.
      ageIs =
        service:
        lib.removeSuffix "\n" ''
          DROP_IN = "/run/systemd/system/${service}-backup-check.service.d"


          def age_is(kind: str) -> str:
              """The command that gives this server's check one of the broken programs in place of age."""
              path = "systemctl show -P Environment ${service}-backup-check | grep -o 'PATH=[^ ]*' | cut -d= -f2"
              return (
                  f"rm -rf {DROP_IN} && systemctl daemon-reload && mkdir -p {DROP_IN} && path=$({path}) && "
                  f"printf '[Service]\\nEnvironment=PATH=%s\\n' \"{BROKEN[kind]}/bin:$path\" > {DROP_IN}/age.conf && "
                  "systemctl daemon-reload"
              )
        '';
    };
}
