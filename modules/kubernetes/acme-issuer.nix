# The issuer by which cert-manager gets certificates from step-ca. It checks
# step-ca's own certificate against the root. step-ca checks a name by asking
# for it over HTTP, which the gateway leads to cert-manager's solver.
_: {
  flake.modules.kubernetes.acme-issuer =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      issuer = {
        apiVersion = "cert-manager.io/v1";
        kind = "ClusterIssuer";
        metadata.name = config.gateway.issuer;
        spec.acme = {
          server = config.step-ca.directory;
          email = "admin@local.cluster";
          privateKeySecretRef.name = "${config.gateway.issuer}-account-key";
          solvers = [
            {
              http01.gatewayHTTPRoute.parentRefs = [
                {
                  inherit (config.gateway) name namespace;
                  kind = "Gateway";
                }
              ];
            }
          ];
        };
      };
    in
    {
      units.issuer = {
        timeout = "5m";
        dependsOn = [
          "cert-manager"
          "step-ca"
        ];
        files."issuer.yaml" =
          pkgs.runCommand "issuer.yaml"
            {
              nativeBuildInputs = [ pkgs.jq ];
              issuer = builtins.toJSON issuer;
            }
            ''
              jq --rawfile root ${config.step-ca.rootCertificate} \
                '.spec.acme.caBundle = ($root | @base64)' <<< "$issuer" > $out
            '';
      };
    };
}
