# What stands in for the world around the cluster, on its server: Git over HTTP,
# unsigned, a cache of this machine's own store, and keys made at each start.
_: {
  flake.modules.nixos.vm-test-cluster-repository =
    {
      config,
      lib,
      options,
      pkgs,
      ...
    }:
    let
      cfg = config.vanixiets.clusterTest;
      inherit (config.vanixiets) cluster;
      withGreptimedb = cluster ? greptimedb;
      message =
        if withGreptimedb then
          "nixkube, and GreptimeDB ${cluster.greptimedb.package.version}"
        else
          "the cluster's files";
      # The part greptimedb has its users in an encrypted Secret of the repository.
      login = lib.optionalString withGreptimedb ''
        jq -n --rawfile password ${cfg.keys}/password '{
          apiVersion: "v1", kind: "Secret",
          metadata: { name: "greptimedb-users", namespace: "default" },
          stringData: { users: "reader=\($password)\n" }
        }' | sops encrypt --age "$(age-keygen -y ${cfg.keys}/age.agekey)" \
          --encrypted-regex '^(data|stringData)$' \
          --input-type json --output-type yaml --filename-override users.yaml /dev/stdin \
          > apps/greptimedb-users.yaml
      '';
    in
    {
      options.vanixiets.clusterTest.keys = lib.mkOption {
        type = lib.types.str;
        description = "The directory in the machine that holds the keys made at its start.";
      };
      config = {
        assertions = [
          {
            assertion = options ? testing;
            message = "vm-test-cluster-repository serves Git to anyone, as root: it is for the machines of a NixOS test only";
          }
        ];
        environment.systemPackages = [ pkgs.jq ];
        networking.firewall.allowedTCPPorts = [ 8080 ];
        services = {
          harmonia.cache = {
            enable = true;
            signKeyPaths = [ "${cfg.keys}/cache.sec" ];
          };
          fcgiwrap.instances.git = {
            process.user = "root";
            process.group = "root";
            socket = {
              user = "nginx";
              group = "nginx";
            };
          };
          nginx = {
            enable = true;
            virtualHosts.default = {
              listen = [
                {
                  addr = "0.0.0.0";
                  port = 8080;
                }
              ];
              locations."/" = {
                proxyPass = "http://127.0.0.1:5000";
                extraConfig = "proxy_buffering off;";
              };
              locations."~ ^/git(/.*)$".extraConfig = ''
                include ${config.services.nginx.package}/conf/fastcgi_params;
                fastcgi_param SCRIPT_FILENAME ${pkgs.git}/bin/git-http-backend;
                fastcgi_param GIT_PROJECT_ROOT /srv/git;
                fastcgi_param GIT_HTTP_EXPORT_ALL 1;
                fastcgi_param PATH_INFO $1;
                fastcgi_pass unix:${config.services.fcgiwrap.instances.git.socket.address};
              '';
            };
          };
        };
        programs.git = {
          enable = true;
          config = {
            init.defaultBranch = "main";
            user = {
              name = "test";
              email = "test@example.invalid";
            };
          };
        };
        # Makes the keys, hands Flux the age key as a real server would
        # before Git is read, and makes the first commit.
        systemd.services.fleet-repository = {
          wantedBy = [ "multi-user.target" ];
          before = [
            "harmonia.service"
            "k3s.service"
            "nginx.service"
          ];
          path = [
            pkgs.age
            pkgs.git
            pkgs.jq
            pkgs.nix
            pkgs.sops
          ];
          environment.HOME = "/root";
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            UMask = "0077";
          };
          script = ''
            mkdir -p ${cfg.keys}
            cd ${cfg.keys}
            nix --extra-experimental-features nix-command key generate-secret --key-name cluster-from-git-1 > cache.sec
            nix --extra-experimental-features nix-command key convert-secret-to-public < cache.sec > cache.pub
            age-keygen -o age.agekey
            od -An -tx1 -N24 /dev/urandom | tr -d ' \n' > password

            manifests=/var/lib/rancher/k3s/server/manifests
            mkdir -p "$manifests"
            jq -n --rawfile key age.agekey '{
              apiVersion: "v1", kind: "Secret",
              metadata: { name: "sops-age", namespace: "flux-system" },
              stringData: { "age.agekey": $key }
            }' > "$manifests/sops-age.yaml"

            git init --bare /srv/git/fleet.git
            git clone /srv/git/fleet.git /root/fleet
            cp -rL --no-preserve=mode ${cluster.files}/. /root/fleet/
            cd /root/fleet
            sed -i "s|@cachePublicKey@|$(cat ${cfg.keys}/cache.pub)|" nixkube/nixkube.yaml
            ${login}git add .
            git commit -m "${message}"
            git push origin HEAD:main
          '';
        };
      };
    };
}
