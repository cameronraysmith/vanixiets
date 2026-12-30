# A tailnet beside the tincr mesh: headscale on the machine in the `server`
# role, tailscaled on every machine in the `peer` role. README.md states the
# trust boundary and how a host or a phone is registered.
{ config, ... }:
let
  inherit (config.flake.lib) fleet;
  # The ranges headscale gives members their addresses from. The address of one
  # member is known only once it is registered.
  tailnetPrefixes = {
    v4 = "100.64.0.0/10";
    v6 = "fd7a:115c:a1e0::/48";
  };
in
{
  flake.clan.modules.headscale =
    { lib, ... }:
    {
      _class = "clan.service";
      manifest.name = "headscale";
      manifest.description = "Self-hosted Tailscale control server and its clients, with a policy generated from the instance";
      manifest.categories = [ "Network" ];
      manifest.readme = builtins.readFile ./README.md;

      roles.server = {
        description = "Runs headscale and its relay on a public address, and offers phones the admitted services.";
        interface =
          { lib, ... }:
          {
            options = {
              hostName = lib.mkOption {
                type = lib.types.str;
                description = "Public name of the control server, whose certificate headscale obtains itself.";
              };
              listenAddress = lib.mkOption {
                type = lib.types.str;
                description = "The one public IPv4 address headscale answers on.";
              };
              baseDomain = lib.mkOption {
                type = lib.types.str;
                description = "Zone of the tailnet's member names.";
              };
              serviceAddress = lib.mkOption {
                type = lib.types.str;
                description = "IPv6 address, on no other network, at which registered phones reach the admitted services.";
              };
              admitted = lib.mkOption {
                type = lib.types.listOf lib.types.str;
                description = "Service labels caddy also serves at `serviceAddress`, under the organization's domain and the fleet's. A site not listed is not served there.";
              };
              sshTargets = lib.mkOption {
                type = lib.types.listOf lib.types.str;
                default = [ ];
                description = "Peers whose sshd every host of the tailnet reaches, for the day the mesh fails.";
              };
              operators = lib.mkOption {
                type = lib.types.listOf lib.types.str;
                description = "Users whose registered devices reach the admitted services.";
              };
            };
          };
        perInstance =
          { settings, roles, ... }:
          {
            nixosModule =
              {
                config,
                pkgs,
                ...
              }:
              let
                cfg = config.services.headscale;
                peers = lib.attrNames roles.peer.machines;
                route = "${settings.serviceAddress}/128";
                admittedNames = lib.concatMap fleet.namesOf settings.admitted;
                policy = {
                  groups."group:operators" = map (user: "${user}@") settings.operators;
                  # No owner: a tag's owner may give it to a device of their
                  # own, and `tag:server` may offer the phones' address. Only
                  # root on this host gives tags.
                  tagOwners = lib.genAttrs (
                    [
                      "tag:fleet"
                      "tag:server"
                    ]
                    ++ map (name: "tag:${name}") peers
                  ) (_: [ ]);
                  hosts.services = route;
                  autoApprovers.routes.${route} = [ "tag:server" ];
                  acls = [
                    # Echo only: it lets hosts find and measure each other and
                    # opens no port.
                    {
                      action = "accept";
                      proto = "icmp";
                      src = [ "tag:fleet" ];
                      dst = [ "tag:fleet:*" ];
                    }
                    {
                      action = "accept";
                      proto = "tcp";
                      src = [ "group:operators" ];
                      dst = [ "services:443" ];
                    }
                  ]
                  ++ lib.optional (settings.sshTargets != [ ]) {
                    action = "accept";
                    proto = "tcp";
                    src = [ "tag:fleet" ];
                    dst = map (name: "tag:${name}:22") settings.sshTargets;
                  };
                };
                register = pkgs.writeShellApplication {
                  name = "tailnet-register";
                  runtimeInputs = [
                    cfg.package
                    pkgs.jq
                  ];
                  text = ''
                    peers=" ${lib.concatStringsSep " " peers} "
                    operators=" ${lib.concatStringsSep " " settings.operators} "
                    server="${lib.concatStringsSep " " (lib.attrNames roles.server.machines)}"
                    usage() {
                      echo "usage: tailnet-register host <name> <id> | tailnet-register phone <user> <id>" >&2
                      exit 2
                    }
                    [ $# -eq 3 ] || usage
                    kind=$1 name=$2 id=''${3##*/}
                    case $kind in
                      host) [[ $peers == *" $name "* ]] || { echo "$name is no peer" >&2; exit 1; }; user=fleet ;;
                      phone) [[ $operators == *" $name "* ]] || { echo "$name is no operator" >&2; exit 1; }; user=$name ;;
                      *) usage ;;
                    esac
                    if ! headscale users list -o json | jq -e --arg u "$user" 'any(.[]?; .name == $u)' > /dev/null; then
                      headscale users create "$user" > /dev/null
                    fi
                    node=$(headscale auth register --user "$user" --auth-id "$id" -o json)
                    nodeId=$(jq -er .id <<< "$node")
                    given=$(jq -er '.given_name // .givenName' <<< "$node")
                    if [ "$kind" = host ]; then
                      if [ "$given" != "$name" ]; then
                        headscale nodes delete --identifier "$nodeId" --force
                        echo "the machine calls itself $given, not $name; it was removed again" >&2
                        exit 1
                      fi
                      tags="tag:fleet,tag:$name"
                      [ "$name" = "$server" ] && tags="$tags,tag:server"
                      headscale nodes tag --identifier "$nodeId" --tags "$tags" > /dev/null
                    fi
                    echo "registered $given"
                  '';
                };
                # Asks the address, not the name, so a wrong DNS record is not
                # reported as a wrong certificate.
                certificateCheck = pkgs.writeShellApplication {
                  name = "headscale-certificate-check";
                  runtimeInputs = [ pkgs.openssl ];
                  text = ''
                    if ! served=$(openssl s_client -connect ${settings.listenAddress}:443 \
                      -servername ${settings.hostName} -verify_hostname ${settings.hostName} \
                      -verify_return_error -CAfile /etc/ssl/certs/ca-certificates.crt < /dev/null 2>&1); then
                      echo "${settings.hostName}: no certificate the system's roots vouch for" >&2
                      echo "$served" >&2
                      exit 1
                    fi
                    end=$(openssl x509 -noout -enddate <<< "$served")
                    if ! openssl x509 -noout -checkend $((14 * 86400)) <<< "$served" > /dev/null; then
                      echo "${settings.hostName}: headscale has not renewed its certificate, $end" >&2
                      exit 1
                    fi
                    echo "${settings.hostName}: trusted, $end"
                  '';
                };
              in
              {
                services.headscale = {
                  enable = true;
                  address = settings.listenAddress;
                  port = 443;
                  settings = {
                    prefixes = tailnetPrefixes;
                    server_url = "https://${settings.hostName}";
                    tls_letsencrypt_hostname = settings.hostName;
                    tls_letsencrypt_challenge_type = "TLS-ALPN-01";
                    grpc_listen_addr = "127.0.0.1:50443";
                    metrics_listen_addr = "127.0.0.1:9098";
                    # Tailscale's control servers and relays learn nothing.
                    derp = {
                      urls = [ ];
                      auto_update_enabled = false;
                      server = {
                        enabled = true;
                        region_id = 900;
                        region_code = "cinnabar";
                        region_name = "cinnabar";
                        verify_clients = true;
                        stun_listen_addr = "${settings.listenAddress}:3478";
                        ipv4 = settings.listenAddress;
                      };
                    };
                    logtail.enabled = false;
                    disable_check_updates = true;
                    dns = {
                      magic_dns = true;
                      base_domain = settings.baseDomain;
                      override_local_dns = false;
                      nameservers = {
                        global = [ ];
                        # A name with no server of its own is answered by the
                        # client itself, from the records below. Without this a
                        # client may send the names to its usual resolver,
                        # which does not know them.
                        split = lib.genAttrs admittedNames (_: [ ]);
                      };
                      extra_records = map (name: {
                        inherit name;
                        type = "AAAA";
                        value = settings.serviceAddress;
                      }) admittedNames;
                    };
                    policy = {
                      mode = "file";
                      path = pkgs.writeText "headscale-policy.json" (builtins.toJSON policy);
                    };
                  };
                };

                systemd.services.headscale.serviceConfig = {
                  # nixpkgs also grants CAP_CHOWN, which headscale never uses.
                  CapabilityBoundingSet = lib.mkForce [ "CAP_NET_BIND_SERVICE" ];
                  AmbientCapabilities = lib.mkForce [ "CAP_NET_BIND_SERVICE" ];
                  # The process that faces the internet reaches neither this
                  # host's loopback services nor any private network; only the
                  # resolver is excepted.
                  IPAddressDeny = [
                    "localhost"
                    "link-local"
                    "multicast"
                    "10.0.0.0/8"
                    "172.16.0.0/12"
                    "192.168.0.0/16"
                    "100.64.0.0/10"
                    "fc00::/7"
                  ];
                  IPAddressAllow = [ "127.0.0.53/32" ];
                };

                networking.firewall = {
                  allowedTCPPorts = [ 443 ];
                  allowedUDPPorts = [ 3478 ];
                };

                networking.interfaces.lo.ipv6.addresses = [
                  {
                    address = settings.serviceAddress;
                    prefixLength = 128;
                  }
                ];
                services.caddy.virtualHosts = lib.listToAttrs (
                  map (
                    label:
                    lib.nameValuePair "${label}.${fleet.domain}" {
                      listenAddresses = [ settings.serviceAddress ];
                    }
                  ) settings.admitted
                );
                vanixiets.tailnet = {
                  advertiseRoutes = [ route ];
                  offers = [ settings.serviceAddress ];
                };

                # A failure is posted because cinnabar's notifiedUnits
                # (modules/lib/observability-hosts.nix) lists the unit.
                systemd.services.headscale-certificate-check = {
                  description = "Verify that ${settings.hostName} serves a trusted certificate with two weeks left";
                  after = [
                    "headscale.service"
                    "network-online.target"
                  ];
                  wants = [ "network-online.target" ];
                  serviceConfig = {
                    Type = "oneshot";
                    DynamicUser = true;
                    TimeoutStartSec = "2min";
                    ExecStart = lib.getExe certificateCheck;
                  };
                };
                systemd.timers.headscale-certificate-check = {
                  wantedBy = [ "timers.target" ];
                  timerConfig = {
                    OnCalendar = "*-*-* 14:10:00 UTC";
                    Persistent = true;
                  };
                };

                environment.systemPackages = [ register ];
              };
          };
      };

      roles.peer = {
        description = "Runs tailscaled as a member of the tailnet, beside the mesh and without using it for mesh addresses.";
        interface = { };
        perInstance =
          { roles, machine, ... }:
          let
            server = lib.head (lib.attrValues roles.server.machines);
            shared =
              { config, pkgs, ... }:
              {
                options.vanixiets.tailnet = {
                  advertiseRoutes = lib.mkOption {
                    type = lib.types.listOf lib.types.str;
                    default = [ ];
                    internal = true;
                    description = "Routes this host offers the tailnet; only the server has one.";
                  };
                  configFile = lib.mkOption {
                    type = lib.types.path;
                    readOnly = true;
                    internal = true;
                    description = "tailscaled's configuration file, applied at every start.";
                  };
                };
                # headscale hands out peers, routes, names and rules, so what a
                # host accepts from it is refused here, not left to its policy.
                config.vanixiets.tailnet.configFile = pkgs.writeText "tailscaled.json" (
                  builtins.toJSON {
                    Version = "alpha0";
                    Locked = true;
                    ServerURL = "https://${server.settings.hostName}";
                    Hostname = machine.name;
                    acceptDNS = false;
                    acceptRoutes = false;
                    exitNode = "";
                    AdvertiseRoutes = config.vanixiets.tailnet.advertiseRoutes;
                    NetfilterMode = "off";
                    RunSSHServer = false;
                    RunWebClient = false;
                    RemoteConfig = false;
                    # A Mac has no firewall of ours on the tailnet's interface.
                    ShieldsUp = pkgs.stdenv.hostPlatform.isDarwin;
                  }
                );
              };
            # tailscaled's configuration is locked, so `tailscale up` is
            # refused; this asks the daemon itself to begin a login.
            join =
              pkgs: tailscale:
              pkgs.writeShellApplication {
                name = "tailnet-join";
                runtimeInputs = [
                  tailscale
                  pkgs.jq
                ];
                text = ''
                  state() { tailscale status --json --peers=false; }
                  if [ "$(state | jq -r .BackendState)" = Running ]; then
                    echo "already a member"
                    exit 0
                  fi
                  tailscale debug localapi POST login-interactive > /dev/null
                  for _ in $(seq 30); do
                    url=$(state | jq -r '.AuthURL // empty')
                    if [ -n "$url" ]; then
                      echo "On ${lib.head (lib.attrNames roles.server.machines)}, as root:"
                      echo "tailnet-register host ${machine.name} ''${url##*/}"
                      exit 0
                    fi
                    sleep 1
                  done
                  echo "the control server gave no login within 30 s" >&2
                  exit 1
                '';
              };
          in
          {
            nixosModule =
              { config, pkgs, ... }:
              let
                inherit (config.vanixiets.tailnet) offers;
                inherit (config.networking) nftables;
                answersSsh = lib.elem machine.name server.settings.sshTargets;
                stopGuard = ''
                  ip46tables -w -D nixos-fw -i tailscale0 -j tailnet-guard 2> /dev/null || true
                  ip46tables -w -F tailnet-guard 2> /dev/null || true
                  ip46tables -w -X tailnet-guard 2> /dev/null || true
                '';
              in
              {
                imports = [ shared ];
                options.vanixiets.tailnet.offers = lib.mkOption {
                  type = lib.types.listOf lib.types.str;
                  default = [ ];
                  internal = true;
                  description = "IPv6 addresses of this host whose TCP port 443 the tailnet may reach. Beyond them the host answers echo requests, and ssh where the server's `sshTargets` names it.";
                };
                config = {
                  services.tailscale = {
                    enable = true;
                    disableUpstreamLogging = true;
                    disableTaildrop = true;
                    extraDaemonFlags = [ "--config=${config.vanixiets.tailnet.configFile}" ];
                  };
                  networking.networkmanager.unmanaged = [ "interface-name:tailscale0" ];
                  environment.systemPackages = [ (join pkgs config.services.tailscale.package) ];

                  # The firewall opens its ports on every interface, this one
                  # included, and Linux takes a packet for any address of the
                  # host on any interface. So the tailnet's packets are judged
                  # here first, by destination address.
                  networking.nftables.tables.tailnet-guard = lib.mkIf nftables.enable {
                    family = "inet";
                    content = ''
                      chain input {
                        type filter hook input priority filter - 10; policy accept;
                        iifname != "tailscale0" accept
                        ct state { established, related } accept
                        meta l4proto { icmp, ipv6-icmp } accept
                        ${lib.concatMapStrings (address: ''
                          ip6 daddr ${address} tcp dport 443 accept
                        '') offers}
                        ${lib.optionalString answersSsh ''
                          ip daddr ${tailnetPrefixes.v4} tcp dport 22 accept
                          ip6 daddr ${tailnetPrefixes.v6} tcp dport 22 accept
                        ''}
                        drop
                      }
                    '';
                  };
                  networking.firewall = lib.mkIf (!nftables.enable) {
                    extraCommands = ''
                      ${stopGuard}
                      ip46tables -w -N tailnet-guard
                      ip46tables -w -A tailnet-guard -m conntrack --ctstate ESTABLISHED,RELATED -j RETURN
                      iptables -w -A tailnet-guard -p icmp -j RETURN
                      ip6tables -w -A tailnet-guard -p ipv6-icmp -j RETURN
                      ${lib.concatMapStrings (address: ''
                        ip6tables -w -A tailnet-guard -d ${address} -p tcp --dport 443 -j RETURN
                      '') offers}
                      ${lib.optionalString answersSsh ''
                        iptables -w -A tailnet-guard -d ${tailnetPrefixes.v4} -p tcp --dport 22 -j RETURN
                        ip6tables -w -A tailnet-guard -d ${tailnetPrefixes.v6} -p tcp --dport 22 -j RETURN
                      ''}
                      ip46tables -w -A tailnet-guard -j DROP
                      ip46tables -w -I nixos-fw 1 -i tailscale0 -j tailnet-guard
                    '';
                    extraStopCommands = stopGuard;
                  };
                };
              };

            darwinModule =
              { config, pkgs, ... }:
              {
                imports = [ shared ];
                services.tailscale.enable = true;
                # nix-darwin starts tailscaled without flags. A plain `utun`
                # takes a free unit, never the mesh's while that is held.
                launchd.daemons.tailscaled = {
                  command = lib.mkForce "${lib.getExe' config.services.tailscale.package "tailscaled"} --tun=utun --config=${config.vanixiets.tailnet.configFile}";
                  serviceConfig.EnvironmentVariables.TS_NO_LOGS_NO_SUPPORT = "true";
                };
                environment.systemPackages = [ (join pkgs config.services.tailscale.package) ];
              };
          };
      };
    };
}
