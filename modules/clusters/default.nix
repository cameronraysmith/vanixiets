# The module class `kubernetes`: what a cluster is made of. A part, as
# modules/kubernetes/cilium/default.nix, is a named module of the class; a
# cluster is a directory here that names its parts. flake.lib.evalCluster
# evaluates one; flake.modules.nixos.cluster-node gives a NixOS host the same
# options as `vanixiets.cluster` and hands k3s what it needs before Git.
# Parts give finished files, and nothing here merges Kubernetes objects: a cluster
# changes a part only through the options that the part declares.
{ config, lib, ... }:
let
  inherit (lib) mkOption types;
  inherit (config.flake.lib) pinnedImages;
  files = types.lazyAttrsOf types.path;

  class =
    { config, pkgs, ... }:
    {
      options = {
        git = {
          url = mkOption {
            type = types.str;
            description = "The repository that Flux follows.";
          };
          branch = mkOption {
            type = types.str;
            default = "main";
            description = "The branch that Flux follows.";
          };
          interval = mkOption {
            type = types.str;
            default = "1m";
            description = "How often Flux asks for a new commit.";
          };
        };
        cache = {
          url = mkOption {
            type = types.str;
            description = "Where the nodes fetch the store paths that pods name.";
          };
          publicKey = mkOption {
            type = types.str;
            description = "The key that signs that cache's paths.";
          };
        };
        k3s = mkOption {
          type = types.package;
          default = pkgs.k3s;
          defaultText = lib.literalExpression "pkgs.k3s";
          description = "The k3s that the nodes run, and that judges the cluster's objects. A cluster sets it in its own module, not on a host.";
        };
        bootstrap = mkOption {
          type = files;
          default = { };
          description = "Manifests that k3s applies itself, because Flux needs them before it reads Git.";
        };
        installs = mkOption {
          type = types.attrsOf types.str;
          default = { };
          description = "What must hold of the objects that the Flux Operator makes: jq conditions on the list of its Deployments and Services, by the words in which a failed build names them.";
        };
        units = mkOption {
          default = { };
          description = "What Flux applies from Git: each unit is a directory and one Kustomization.";
          type = types.lazyAttrsOf (
            types.submodule {
              options = {
                files = mkOption {
                  type = files;
                  default = { };
                  description = "The directory's files.";
                };
                timeout = mkOption {
                  type = types.str;
                  description = "How long the unit's objects may take to become ready.";
                };
                dependsOn = mkOption {
                  type = types.listOf types.str;
                  default = [ ];
                  description = "Units that must be ready before this one.";
                };
                decrypt = mkOption {
                  type = types.bool;
                  default = false;
                  description = "Whether Flux decrypts the unit's files with the Secret `sops-age`.";
                };
              };
            }
          );
        };
        extraFiles = mkOption {
          type = files;
          default = { };
          description = "Files of the repository that belong to no unit.";
        };
        files = mkOption {
          type = types.package;
          readOnly = true;
          description = "The repository's files.";
        };
        rendered = mkOption {
          type = types.package;
          readOnly = true;
          description = "All manifests: `git`, the repository's files, and `k3s`, those that k3s applies itself. Building it fails unless k3s accepts them.";
        };
      };

      config = {
        _module.args.writeObjects =
          name: objects: pkgs.writeText name (lib.concatMapStringsSep "\n---\n" builtins.toJSON objects);
        files = pkgs.linkFarm "fleet" (
          config.extraFiles
          // lib.concatMapAttrs (
            unit: u: lib.mapAttrs' (file: lib.nameValuePair "${unit}/${file}") u.files
          ) config.units
        );
        rendered =
          let
            judge = pkgs.writeShellApplication {
              name = "judge-objects";
              runtimeInputs = [
                pkgs.flux-web-ui
                pkgs.jq
                config.k3s
                pkgs.util-linux
                pkgs.yq-go
              ];
              runtimeEnv = {
                FLUX_DATA = "${pkgs.flux-web-ui.src}/config/data";
                IMAGES = ../kubernetes/images.json;
                INSTALLS = pkgs.writeText "installs.json" (builtins.toJSON config.installs);
              };
              text = builtins.readFile ./judge-objects.sh;
            };
            manifests = pkgs.linkFarm "cluster-files" {
              git = config.files;
              k3s = pkgs.linkFarm "k3s-manifests" (
                lib.mapAttrs' (name: lib.nameValuePair "${name}.yaml") config.bootstrap
              );
            };
          in
          pkgs.runCommand "cluster-files" { nativeBuildInputs = [ judge ]; } ''
            judge-objects ${manifests}
            ln -s ${manifests} $out
          '';
      };
    };

  modulesFor = pkgs: [
    class
    { _module.args.pkgs = pkgs; }
  ];
in
{
  flake.lib.evalCluster =
    { pkgs, modules }:
    (lib.evalModules {
      class = "kubernetes";
      modules = modulesFor pkgs ++ modules;
    }).config;

  flake.modules.nixos.cluster-node =
    {
      config,
      pkgs,
      lib,
      ...
    }:
    let
      server = config.services.k3s.role == "server";
    in
    {
      options.vanixiets.cluster = mkOption {
        type = types.submoduleWith {
          class = "kubernetes";
          modules = modulesFor pkgs;
        };
        description = "The cluster this host is a node of.";
      };
      config = {
        networking.firewall.allowedTCPPorts = [ 10250 ] ++ lib.optional server 6443;
        services.k3s = {
          enable = true;
          package = config.vanixiets.cluster.k3s;
          images = pinnedImages pkgs ../kubernetes/images.json;
          manifests = lib.mkIf server (
            lib.mapAttrs (_: source: { inherit source; }) config.vanixiets.cluster.bootstrap
          );
        };
      };
    };
}
