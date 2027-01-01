# flake.modules.nixos.nginx-logs: nginx writes requests into the journal without
# what follows the `?` of an address, which can hold private words: what a reader
# typed, or the code of a sign-in.
#
# The format is nginx's `combined`, with the request and the Referer cut at the
# first `?` or `#`, so what reads these lines reads them as before, for example
# queue-delivery-probe. It is the default of every server. One that needs an
# access log of its own names the format `no_query` or defines another; an
# assertion refuses `combined`.
#
# Error lines have no format: nginx adds the whole request and Referer to each.
# At the default level it writes one whenever the program behind a server does
# not answer. A server whose addresses hold private words therefore sets
# `error_log stderr crit`.
#
# flake.modules.nixos.srvos-nginx is srvos' nginx for the fleet's servers, with
# nginx-logs in place of srvos' own access log, which has whole addresses. A
# host imports it instead of srvos' mixins-nginx.
{ config, inputs, ... }:
let
  nginxLogs = config.flake.modules.nixos.nginx-logs;
in
{
  flake.modules.nixos.srvos-nginx =
    {
      config,
      options,
      lib,
      ...
    }@args:
    let
      mixin = import "${inputs.srvos}/nixos/mixins/nginx.nix" args;
    in
    mixin
    // {
      imports = [ nginxLogs ];
      assertions = [
        {
          assertion = mixin.services.nginx.commonHttpConfig == "access_log syslog:server=unix:/dev/log;";
          message = "srvos' nginx sets more in commonHttpConfig than its access log, and srvos-nginx leaves that out";
        }
      ];
      services = mixin.services // {
        nginx = removeAttrs mixin.services.nginx [ "commonHttpConfig" ];
      };
    };

  flake.modules.nixos.nginx-logs =
    { config, lib, ... }:
    let
      inherit (config.services.nginx) appendHttpConfig commonHttpConfig virtualHosts;
      # The arguments of each `directive` in a text.
      uses =
        directive: text:
        map (found: lib.filter (word: word != "") (lib.splitString " " (lib.head found))) (
          lib.filter lib.isList (builtins.split "${directive}[[:space:]]+([^;]+);" text)
        );
      formats = map lib.head (uses "log_format" commonHttpConfig);
      unnamed =
        lib.filter
          (words: words != [ "off" ] && !(lib.length words > 1 && lib.elem (lib.elemAt words 1) formats))
          (
            lib.concatMap (uses "access_log") (
              [
                commonHttpConfig
                appendHttpConfig
              ]
              ++ lib.concatMap (
                server:
                [ server.extraConfig ] ++ map (location: location.extraConfig) (lib.attrValues server.locations)
              ) (lib.attrValues virtualHosts)
            )
          );
    in
    {
      assertions = [
        {
          assertion = unnamed == [ ];
          message = "nginx would log whole addresses, with what follows the `?`: ${
            lib.concatMapStringsSep "; " (words: "access_log ${toString words}") unnamed
          }. Name the format no_query of modules/nixos/nginx-logs.nix.";
        }
      ];
      services.nginx.commonHttpConfig = ''
        map $request $no_query_request {
          default $request;
          "~^(?<no_query_start>[^?#]*)[?#].*?(?<no_query_version> HTTP/[0-9.]+)?$" "$no_query_start$no_query_version";
        }
        map $http_referer $no_query_referer {
          default $http_referer;
          "" -;
          "~^(?<no_query_from>[^?#]*)[?#]" $no_query_from;
        }
        log_format no_query '$remote_addr - $remote_user [$time_local] '
                            '"$no_query_request" $status $body_bytes_sent '
                            '"$no_query_referer" "$http_user_agent"';
        access_log syslog:server=unix:/dev/log no_query;
      '';
    };
}
