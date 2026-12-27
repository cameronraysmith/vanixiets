# An aarch64-linux builder in a VM on the Mac, booted per build (README.md,
# "The Linux builder on stibnite"). No machine here can build a changed guest,
# nixbot included, so every setting below must leave
# nixosConfig.system.build.toplevel the one cache.nixos.org has.
{ inputs, ... }:
let
  nixpkgs = inputs.nixpkgs-linux-builder;
in
{
  flake.modules.darwin.linux-builder =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      # The host's servers and what reaching them needs, nothing else of it.
      dnsConfig = (pkgs.formats.toml { }).generate "dnscrypt-proxy.toml" {
        listen_addresses = [ "127.0.0.1:53" ];
        inherit (config.services.dnscrypt-proxy.settings)
          server_names
          static
          require_dnssec
          require_nolog
          require_nofilter
          bootstrap_resolvers
          ignore_system_dns
          netprobe_address
          ;
      };

      guest =
        { config, pkgs, ... }:
        let
          host = config.virtualisation.host.pkgs;

          # The read-only store image under the writable store: the guest's own
          # garbage collection, which has no root for these paths, hides them
          # from /nix/store permanently.
          inImage = path: "/nix/.ro-store/${baseNameOf path}";

          dnsUnit = host.writeText "doh.service" ''
            [Unit]
            ConditionPathExists=!/etc/initrd-release
            RequiresMountsFor=/etc/ssl/certs
            After=dhcpcd.service
            Before=network-online.target
            [Service]
            Type=notify
            TimeoutStartSec=30
            Restart=always
            DynamicUser=yes
            AmbientCapabilities=CAP_NET_BIND_SERVICE
            ExecStartPre=+/bin/sh -c 'echo nameserver 127.0.0.1 | ${lib.getExe' config.networking.resolvconf.package "resolvconf"} -x -a doh'
            ExecStart=${inImage "${pkgs.dnscrypt-proxy}"}/bin/dnscrypt-proxy -config ${inImage "${dnsConfig}"}
          '';

          # sshd waits for network-online.target, so a build waits for DNS.
          onlineDropin = host.writeText "network-online.conf" ''
            [Unit]
            Wants=doh.service
          '';
        in
        {
          virtualisation = {
            cores = 6;
            darwin-builder = {
              memorySize = 8 * 1024;
              diskSize = 40 * 1024;
            };
            additionalPaths = [
              pkgs.dnscrypt-proxy
              dnsConfig
            ];
            vz = {
              idleTimeout = 5 * 60;
              # Rewrites the configuration the profile wrote, then runs vzvm.
              # Command line: arm64 Linux cuts one off at 2048 bytes.
              # Keys: the profile shares the public key from a store path that
              # nothing roots, which harmonia-gc would delete under the waiting
              # daemon and so fail the next boot; a copy in the daemon's
              # directory stays.
              package = host.writeShellApplication {
                name = "vzvm";
                runtimeInputs = [
                  host.coreutils
                  host.jq
                ];
                text = ''
                  install -d -m 0755 "$PWD/public-key"
                  install -m 0444 "$KEYS"/*.pub "$PWD/public-key/"
                  jq --arg keys "$PWD/public-key" --rawfile unit ${dnsUnit} --rawfile online ${onlineDropin} '
                    .cmdline += " systemd.set_credential_binary=systemd.extra-unit.doh.service:\($unit | @base64)"
                      + " systemd.set_credential_binary=systemd.unit-dropin.network-online.target:\($online | @base64)"
                    | (.shares[] | select(.tag == "keys")).path = $keys
                    | if (.cmdline | utf8bytelength) < 2048 then . else error("kernel command line too long") end
                  ' "$1" > "$1.new"
                  mv "$1.new" "$1"
                  exec ${lib.getExe host.vzvm} "$1"
                '';
              };
            };
          };
        };
    in
    {
      nix.linux-builder = {
        enable = true;
        # pkgs.darwin.linux-builder-vz with the guest's modules and packages
        # from the input and the host's side from this host's pkgs.
        package = lib.makeOverridable (
          { modules }:
          (import (nixpkgs + "/nixos") {
            system = null;
            configuration = {
              imports = [ (nixpkgs + "/nixos/modules/profiles/nix-builder-vz-vm.nix") ] ++ modules;
              virtualisation.host = { inherit pkgs; };
              nixpkgs.hostPlatform = "aarch64-linux";
            };
          }).config.system.build.macos-builder-installer
        ) { modules = [ ]; };
        config = guest;
        maxJobs = 4;
        # Without kvm and nixos-test: it builds what a test needs and runs none.
        supportedFeatures = [ "big-parallel" ];
      };

      launchd.daemons.linux-builder.serviceConfig = {
        StandardOutPath = "/var/log/linux-builder.log";
        StandardErrorPath = "/var/log/linux-builder.log";
      };
    };
}
