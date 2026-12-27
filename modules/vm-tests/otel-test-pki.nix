# Throwaway certificates for the container tests that run the ingress's
# otlp/mesh receiver. They are made at test build by flake.lib.otelPki, the
# recipe the otel-ca and otel-cert generators run, so no test reads the real
# vars and the certificates carry the deployed ones' extensions. The output
# holds a test CA (`ca.crt`), the ingress's certificate (`ingress.{crt,key}`,
# SAN IP:127.0.0.1, serverAuth and clientAuth), an agent's (`agent.{crt,key}`,
# clientAuth), and a rogue CA (`rogue-ca.crt`) with a client certificate it
# signed (`rogue.{crt,key}`).
{ config, lib, ... }:
let
  inherit (config.flake.lib) otelPki;
  ca =
    name:
    otelPki.caScript {
      key = "${name}.key";
      crt = ''"$out"/${name}.crt'';
      cn = name;
    };
  issue =
    {
      caName,
      name,
      usage,
      san ? "",
    }:
    otelPki.certScript {
      key = ''"$out"/${name}.key'';
      csr = "${name}.csr";
      ext = "${name}.ext";
      caCrt = ''"$out"/${caName}.crt'';
      caKey = "${caName}.key";
      crt = ''"$out"/${name}.crt'';
      cn = name;
      inherit usage san;
    };
in
{
  flake.lib.otelTestPki =
    pkgs:
    pkgs.runCommand "otel-test-pki" { nativeBuildInputs = [ pkgs.openssl ]; } (
      lib.concatStringsSep "\n" [
        ''mkdir -p "$out"''
        (ca "ca")
        (ca "rogue-ca")
        (issue {
          caName = "ca";
          name = "ingress";
          usage = "serverAuth,clientAuth";
          san = "IP:127.0.0.1";
        })
        (issue {
          caName = "ca";
          name = "agent";
          usage = "clientAuth";
        })
        (issue {
          caName = "rogue-ca";
          name = "rogue";
          usage = "clientAuth";
        })
        ''chmod 0444 "$out"/*''
      ]
    );
}
