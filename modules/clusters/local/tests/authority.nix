# A certificate authority made at each start, in the place of the cluster's own:
# its certificates and its two encrypted Secrets go into the repository before
# k3s starts. Extends vm-test-cluster-repository, whose option `keys` it reads.
_: {
  flake.modules.nixos.vm-test-cluster-authority =
    {
      config,
      lib,
      options,
      pkgs,
      ...
    }:
    {
      assertions = [
        {
          assertion = options ? testing;
          message = "vm-test-cluster-authority makes a certificate authority that nobody keeps: it is for the machines of a NixOS test only";
        }
      ];
      systemd.services.fleet-repository = {
        path = [ pkgs.step-cli ];
        script = lib.mkAfter ''
          cd ${config.vanixiets.clusterTest.keys}
          od -An -tx1 -N24 /dev/urandom | tr -d ' \n' > authority-password
          step certificate create "Test Root" root.crt root.key \
            --profile root-ca --password-file authority-password
          step certificate create "Test Intermediate" intermediate.crt intermediate.key \
            --profile intermediate-ca --ca root.crt --ca-key root.key \
            --ca-password-file authority-password --password-file authority-password

          cd /root/fleet
          jq --rawfile root ${config.vanixiets.clusterTest.keys}/root.crt --rawfile intermediate ${config.vanixiets.clusterTest.keys}/intermediate.crt \
            '.data = { "root_ca.crt": $root, "intermediate_ca.crt": $intermediate }' \
            step-ca/certificates.yaml > /tmp/certificates.yaml
          mv /tmp/certificates.yaml step-ca/certificates.yaml
          jq --rawfile root ${config.vanixiets.clusterTest.keys}/root.crt '.spec.acme.caBundle = ($root | @base64)' \
            issuer/issuer.yaml > /tmp/issuer.yaml
          mv /tmp/issuer.yaml issuer/issuer.yaml

          secret() {
            jq -n --arg name "step-ca-step-certificates-$1" --arg key "$2" --rawfile value "$3" '{
              apiVersion: "v1", kind: "Secret",
              metadata: { name: $name, namespace: "step-ca" },
              stringData: { ($key): $value }
            }' | sops encrypt --age "$(age-keygen -y ${config.vanixiets.clusterTest.keys}/age.agekey)" \
              --encrypted-regex '^(data|stringData)$' \
              --input-type json --output-type yaml --filename-override secret.yaml /dev/stdin \
              > "step-ca/$1.yaml"
          }
          secret ca-password password ${config.vanixiets.clusterTest.keys}/authority-password
          secret secrets intermediate_ca_key ${config.vanixiets.clusterTest.keys}/intermediate.key
          git add .
          git commit -m "a certificate authority of this test's own"
          git push origin HEAD:main
        '';
      };
    };
}
