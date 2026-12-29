# Multi-architecture container builds using nix2container
#
# Architecture:
# - each image holds the packages nixpkgs builds natively for its architecture,
#   fetched from cache.nixos.org, so no host compiles for another architecture
# - nix2container builds JSON manifests with pre-computed layer digests
# - skopeo pushes via nix: transport, crane creates manifest lists
#
# Platform behavior:
# - Linux hosts: either image is assembled on the host; a package of the other
#   architecture that the cache lacks needs a builder of that architecture
# - aarch64-darwin host: the x86_64-linux images, built on its remote builders;
#   push and manifest apps run natively
#
# Performance: push skips unchanged layers
{
  config,
  inputs,
  lib,
  withSystem,
  ...
}:
let
  defaultTargetNames = [
    "x86_64"
    "aarch64"
  ];

  # Container definitions schema:
  #   name: Container/image name
  #   packages: List of package attribute names from nixpkgs
  #   entrypoint: Binary name for entrypoint (defaults to name)
  #   targets: Optional target list (defaults to defaultTargetNames)
  containerDefs = {
    fd = {
      name = "fd";
      packages = [ "fd" ];
      entrypoint = "fd";
    };
    rg = {
      name = "rg";
      packages = [ "ripgrep" ];
      entrypoint = "rg";
    };
  };
in
{
  perSystem =
    { pkgs, system, ... }:
    let
      isLinux = lib.hasSuffix "-linux" system;
      isDarwin = lib.hasSuffix "-darwin" system;

      nix2container = inputs.nix2container.packages.${system}.nix2container;
      skopeo-nix2container = inputs.nix2container.packages.${system}.skopeo-nix2container; # has nix: transport
      mkMultiArchManifest = config.flake.lib.mkMultiArchManifest pkgs;
      pkgsFor = target: if target == system then pkgs else withSystem target ({ pkgs, ... }: pkgs);

      # Target architectures: system name, its package set, OCI arch label
      allTargets = {
        x86_64 = {
          system = "x86_64-linux";
          targetPkgs = pkgsFor "x86_64-linux";
          arch = "amd64";
        };
        aarch64 = {
          system = "aarch64-linux";
          targetPkgs = pkgsFor "aarch64-linux";
          arch = "arm64";
        };
      };

      selectTargets = targetNames: lib.filterAttrs (n: _: lib.elem n targetNames) allTargets;

      mkBaseLayerForTarget =
        target:
        nix2container.buildLayer {
          deps = [
            target.targetPkgs.bashInteractive
            target.targetPkgs.coreutils
          ];
        };

      # Layer strategy: base (bash, coreutils) rarely changes; app layer changes per container
      mkContainerForTarget =
        {
          name,
          packages,
          entrypoint ? name,
          target,
          tag ? "latest",
        }:
        let
          resolvedPackages = map (pkgName: target.targetPkgs.${pkgName}) packages;
          entrypointPackage = target.targetPkgs.${builtins.head packages};
          baseLayer = mkBaseLayerForTarget target;
          packagePaths = lib.concatMapStringsSep ":" (pkg: "${pkg}/bin") resolvedPackages;
        in
        nix2container.buildImage {
          inherit name tag;
          arch = target.arch;
          layers = [ baseLayer ];
          copyToRoot = pkgs.buildEnv {
            # strips /nix/store prefix
            name = "root";
            paths = resolvedPackages;
            pathsToLink = [ "/bin" ];
          };

          config = {
            entrypoint = [ "${entrypointPackage}/bin/${entrypoint}" ];
            Env = [
              "PATH=${packagePaths}:${target.targetPkgs.coreutils}/bin:${target.targetPkgs.bashInteractive}/bin"
            ];
            Labels = {
              "org.opencontainers.image.description" =
                "Container with ${lib.concatStringsSep ", " packages} (${target.arch})";
              "org.opencontainers.image.source" = "https://github.com/cameronraysmith/vanixiets";
            };
          };
          maxLayers = 2;
        };

      getContainerTargets = def: def.targets or defaultTargetNames;

      # Generates: fdContainer-x86_64, fdContainer-aarch64, rgContainer-x86_64, etc.
      definedContainerPackages = lib.listToAttrs (
        lib.flatten (
          lib.mapAttrsToList (
            containerName: def:
            let
              containerTargets = getContainerTargets def;
              selectedTargets = selectTargets containerTargets;
            in
            lib.mapAttrsToList (targetName: target: {
              name = "${containerName}Container-${targetName}";
              value = mkContainerForTarget (def // { inherit target; });
            }) selectedTargets
          ) containerDefs
        )
      );

      # An image is assembled by programs of the host's system, so darwin uses
      # the x86_64-linux definitions, which a Linux builder can take.
      # Only attribute names are read here; the darwin definitions stay unforced.
      # nix2container's copy apps are passthru of the image, built for the
      # image's system, so they are rebound to darwin's skopeo to run here.
      containerPackages =
        if isDarwin then
          lib.mapAttrs (
            name: _: withNativeCopyApps (withSystem "x86_64-linux" ({ config, ... }: config.packages.${name}))
          ) definedContainerPackages
        else
          definedContainerPackages;

      withNativeCopyApps =
        image:
        let
          ref = "${image.imageName}:${image.imageTag}";
          copyApp =
            name: destination:
            pkgs.writeShellApplication {
              inherit name;
              runtimeInputs = [ skopeo-nix2container ];
              text = ''skopeo --insecure-policy copy nix:${image} ${destination} "$@"'';
            };
        in
        image
        // {
          copyToDockerDaemon = copyApp "copy-to-docker-daemon" "docker-daemon:${ref}";
          copyToRegistry = copyApp "copy-to-registry" "docker://${ref}";
          copyToPodman = copyApp "copy-to-podman" "containers-storage:${ref}";
          copyTo = copyApp "copy-to" "";
        };

      # Env var helpers (require --impure)
      getEnvOr =
        var: default:
        let
          val = builtins.getEnv var;
        in
        if val == "" then default else val;
      getEnvList =
        var:
        let
          val = builtins.getEnv var;
        in
        if val == "" then [ ] else lib.splitString "," val;

      # Manifest generation. Env vars: VERSION, TAGS (comma-separated), GITHUB_REF_NAME
      mkManifest =
        {
          containerName,
          targetNames ? null,
        }:
        let
          actualTargetNames =
            if targetNames != null then targetNames else getContainerTargets containerDefs.${containerName};
          selectedTargets = selectTargets actualTargetNames;
        in
        mkMultiArchManifest {
          name = containerName;
          images = lib.mapAttrs' (
            targetName: target:
            lib.nameValuePair target.system containerPackages."${containerName}Container-${targetName}"
          ) selectedTargets;
          registry = {
            name = "ghcr.io";
            repo = "cameronraysmith/vanixiets/${containerName}";
            username = getEnvOr "GITHUB_ACTOR" "cameronraysmith";
            password = "$GITHUB_TOKEN";
          };
          version = getEnvOr "VERSION" "1.0.0";
          tags = getEnvList "TAGS";
          branch = getEnvOr "GITHUB_REF_NAME" "main";
          skopeo = skopeo-nix2container;
        };

      manifestPackages = lib.listToAttrs (
        lib.flatten (
          lib.mapAttrsToList (
            containerName: def:
            let
              containerTargets = getContainerTargets def;
              selectedTargets = selectTargets containerTargets;
            in
            [
              {
                name = "${containerName}Manifest";
                value = mkManifest { inherit containerName; };
              }
            ]
            ++ lib.mapAttrsToList (targetName: _: {
              name = "${containerName}Manifest-${targetName}";
              value = mkManifest {
                inherit containerName;
                targetNames = [ targetName ];
              };
            }) selectedTargets
          ) containerDefs
        )
      );

    in
    {
      # Linux hosts expose container variants under packages.<system>.* so that
      # `nix flake check`, nix-fast-build, and nixbot discover and (where
      # appropriate) realize them. These packages target *-linux derivations and
      # build natively on a matching Linux host.
      #
      # Darwin hosts expose the same attributes under legacyPackages.<system>.*.
      # The images are the x86_64-linux derivations, so nix dispatches them to
      # the x86_64-linux remote builders; keeping them out of packages.* keeps
      # darwin's `nix flake check` and the packages overlay from carrying a
      # second copy of packages.x86_64-linux. The manifest and copy apps are
      # darwin derivations (skopeo, crane) that reference those images. `nix build
      # .#fdContainer-aarch64` resolves via the standard installable lookup chain
      # (packages.<sys>.X -> legacyPackages.<sys>.X -> X).
      #
      # Usage: VERSION=1.0.0 nix run --impure .#fdManifest
      packages = lib.mkMerge [
        (lib.optionalAttrs isLinux containerPackages)
        (lib.optionalAttrs isLinux manifestPackages)
      ];
      legacyPackages = lib.mkMerge [
        (lib.optionalAttrs isDarwin containerPackages)
        (lib.optionalAttrs isDarwin manifestPackages)
      ];
    };

  # CI matrix data (pure evaluation): nix eval .#containerMatrix --json
  flake.containerMatrix = {
    build = lib.flatten (
      lib.mapAttrsToList (
        containerName: def:
        map (targetName: {
          container = containerName;
          target = targetName;
        }) (def.targets or defaultTargetNames)
      ) containerDefs
    );
    manifest = lib.attrNames containerDefs;
  };
}
