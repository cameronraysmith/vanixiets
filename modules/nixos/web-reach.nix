# The refusal of a `mesh` web service (flake.fleet.webServices). It is a
# server-level `if`, which nginx evaluates before it chooses a location:
# `allow` and `deny` would let a location's `return`, or a location's own
# `allow`, answer a stranger. $realip_remote_addr stays the connection's
# address where a realip module rewrites $remote_addr. forceSSL gives port 80
# a server of its own for the redirect and the ACME challenge; a service with
# onlySSL brings that server itself.
#
# Limits. The check of a shared backend reads the locations' proxyPass and
# text; it does not see a proxy_pass in a server's free text, through a named
# upstream or by a variable. The refusal has to stand first in the server's
# free text, which the check requires, because an earlier `return` would
# answer a stranger. A request nginx cannot read gets nginx's own error page
# and never reaches the service.
{ config, lib, ... }:
let
  inherit (config.flake.lib) mesh meshWebServices webServices;

  refusal = lib.concatStringsSep " " [
    "This service answers only devices on our private network."
    "If the private network is off on this device, turn it on, wait a minute and reload."
    "If it is on, this device may not have its newest configuration yet: update it, then reload."
  ];

  guard = ''
    if ($vanixiets_outside_mesh) {
      return 418;
    }
    error_page 418 =403 @vanixiets_mesh_only;
    location @vanixiets_mesh_only {
      default_type text/plain;
      add_header Cache-Control no-store always;
      return 403 "${refusal}";
    }
  '';

  # Sets the variable the guard reads. tincr only:
  # flake.lib.nginxMetricsLocation also admits loopback and ZeroTier, on
  # purpose, because it guards scrapes.
  outsideMesh = ''
    geo $realip_remote_addr $vanixiets_outside_mesh {
      default 1;
      ${mesh.prefixOf mesh.instance} 0;
    }
  '';

  # The local or remote server a proxy target names, without scheme and path,
  # loopback under one name.
  backendOf =
    target:
    let
      bare = lib.last (lib.splitString "://" target);
      server =
        if lib.hasPrefix "unix:" bare then
          lib.concatStringsSep ":" (lib.take 2 (lib.splitString ":" bare))
        else
          lib.head (lib.splitString "/" bare);
    in
    builtins.replaceStrings [ "localhost" "[::1]" ] [ "127.0.0.1" "127.0.0.1" ] server;
  backendsOf =
    vhost:
    lib.unique (
      map backendOf (
        lib.concatMap (
          location:
          lib.optional ((location.proxyPass or null) != null) location.proxyPass
          ++ map lib.head (
            lib.filter lib.isList (builtins.split "proxy_pass[[:space:]]+([^;]+);" (location.extraConfig or ""))
          )
        ) (lib.attrValues (vhost.locations or { }))
      )
    );

  # `reaches` is name -> reach for one host's services, `virtualHosts` and
  # `httpConfig` that host's evaluated services.nginx.virtualHosts and
  # services.nginx.appendHttpConfig.
  problems =
    {
      reaches,
      virtualHosts,
      httpConfig,
    }:
    let
      hasCertificate =
        vhost:
        vhost.enableACME or false
        || (vhost.useACMEHost or null) != null
        || vhost.forceSSL or false
        || vhost.addSSL or false
        || vhost.onlySSL or false;
      serverName = key: vhost: if (vhost.serverName or null) == null then key else vhost.serverName;
      declared =
        key: vhost:
        reaches ? ${key}
        && serverName key vhost == key
        && lib.all (alias: (reaches.${alias} or null) == reaches.${key}) (vhost.serverAliases or [ ]);
      isMesh = key: (reaches.${key} or null) == "mesh";
      others = lib.filterAttrs (key: _: !isMesh key) virtualHosts;
      meshNames = lib.filter isMesh (lib.attrNames reaches);
    in
    lib.optional (
      meshNames != [ ] && !lib.hasInfix outsideMesh httpConfig
    ) "nginx's configuration does not say which connections come from outside the mesh"
    ++ lib.concatMap (
      key:
      lib.optional (!lib.hasPrefix guard (virtualHosts.${key}.extraConfig or ""))
        "the virtual host of the mesh service `${key}` does not begin by refusing connections from outside the mesh"
    ) meshNames
    ++ lib.concatLists (
      lib.mapAttrsToList (
        key: vhost:
        lib.optional (hasCertificate vhost && !declared key vhost)
          "nginx serves `${key}` with a certificate, but flake.fleet.webServices has no entry for this host that says who may reach it under each of its names"
        ++ lib.optionals (isMesh key) (
          lib.concatLists (
            lib.mapAttrsToList (
              other: otherVhost:
              map (
                backend:
                "`${other}` proxies to ${backend}, the backend of the mesh service `${key}`, and does not refuse connections from outside the mesh"
              ) (lib.intersectLists (backendsOf vhost) (backendsOf otherVhost))
            ) others
          )
        )
      ) virtualHosts
    );
in
{
  flake.lib.webReach = {
    inherit
      guard
      outsideMesh
      problems
      refusal
      ;
  };

  fleetObligations.webReach = {
    classes = [ "nixos" ];
    failures =
      name: hostConfig:
      lib.optionals hostConfig.services.nginx.enable (problems {
        reaches = lib.mapAttrs (_: service: service.reach) (
          lib.filterAttrs (_: service: service.host == name) webServices
        );
        inherit (hostConfig.services.nginx) virtualHosts;
        httpConfig = hostConfig.services.nginx.appendHttpConfig;
      });
  };

  flake.modules.nixos.base-web-reach =
    { config, ... }:
    let
      names = config.vanixiets.webReach.meshOnly;
    in
    {
      options.vanixiets.webReach.meshOnly = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        internal = true;
        default = lib.attrNames (
          lib.filterAttrs (_: service: service.host == config.networking.hostName) meshWebServices
        );
        defaultText = "the host's `mesh` entries in flake.fleet.webServices";
        description = "The virtual hosts that refuse connections from outside the mesh. Only a runtime test sets it; a service is declared in flake.fleet.webServices.";
      };

      config.services.nginx = lib.mkIf (names != [ ]) {
        appendHttpConfig = outsideMesh;
        virtualHosts = lib.genAttrs names (name: {
          enableACME = true;
          forceSSL = !config.services.nginx.virtualHosts.${name}.onlySSL;
          extraConfig = lib.mkBefore guard;
        });
      };
    };
}
