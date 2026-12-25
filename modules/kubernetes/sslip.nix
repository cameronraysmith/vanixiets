# Names such as greptimedb.192.168.1.2.sslip.io, answered inside the cluster with
# the address they hold: a resolver with protection against DNS rebinding drops
# private addresses, and a test has no internet. k3s's CoreDNS reads the
# ConfigMap `coredns-custom`.
_: {
  flake.modules.kubernetes.sslip =
    { lib, writeObjects, ... }:
    let
      byte = "25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9]?[0-9]";
      address = lib.concatMapStringsSep "\\." (group: "(?P<${group}>${byte})") [
        "a"
        "b"
        "c"
        "d"
      ];
    in
    {
      bootstrap.coredns-custom = writeObjects "coredns-custom.yaml" [
        {
          apiVersion = "v1";
          kind = "ConfigMap";
          metadata = {
            name = "coredns-custom";
            namespace = "kube-system";
          };
          data."sslip.server" = ''
            sslip.io:53 {
                template IN A sslip.io {
                    match "^(?:[^.]+\.)*${address}\.sslip\.io\.$"
                    answer "{{ .Name }} 60 IN A {{ .Group.a }}.{{ .Group.b }}.{{ .Group.c }}.{{ .Group.d }}"
                    fallthrough
                }
                forward . 1.1.1.1 8.8.8.8
                cache 30
            }
          '';
        }
      ];
    };
}
