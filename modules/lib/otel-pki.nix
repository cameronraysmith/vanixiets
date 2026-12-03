# The openssl recipes of the collectors' mutual-TLS certificates: P-256 keys,
# a CA, and a leaf certificate it signs for one extended key usage and, on the
# ingress, its subject alternative names. The otel-ca and otel-cert
# generators and the test certificates of flake.lib.otelTestPki run these same
# scripts, so the tests' certificates carry the deployed ones' extensions.
# Every path argument is shell text, quoted by the caller.
{ lib, ... }:
{
  flake.lib.otelPki = {
    # A self-signed CA: its key at `key`, its certificate at `crt`.
    caScript =
      {
        key,
        crt,
        cn,
      }:
      ''
        openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out ${key}
        openssl req -x509 -new -key ${key} -sha256 -days 3650 -subj "/CN=${cn}" \
          -addext "basicConstraints=critical,CA:TRUE" \
          -addext "keyUsage=critical,keyCertSign,cRLSign" \
          -addext "subjectKeyIdentifier=hash" -out ${crt}
      '';
    # A leaf certificate signed by the CA at caCrt and caKey, its request
    # and extensions written to csr and ext; `san` empty for none.
    certScript =
      {
        key,
        csr,
        ext,
        caCrt,
        caKey,
        crt,
        cn,
        usage,
        san ? "",
      }:
      ''
        openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out ${key}
        openssl req -new -key ${key} -subj "/CN=${cn}" -out ${csr}
        {
          echo "basicConstraints=critical,CA:FALSE"
          echo "keyUsage=critical,digitalSignature"
          echo "extendedKeyUsage=${usage}"
          ${lib.optionalString (san != "") ''echo "subjectAltName=${san}"''}
        } > ${ext}
        openssl x509 -req -in ${csr} -CA ${caCrt} -CAkey ${caKey} \
          -set_serial "0x$(openssl rand -hex 16)" -sha256 -days 3650 -extfile ${ext} -out ${crt}
      '';
  };
}
