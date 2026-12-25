# What regenerate-nixkube evaluates; no check and no test does. nixkube's
# Kubernetes objects as the text of one manifest, rendered by its own
# easykubenix module with the nixpkgs its lock names.
{ commit }:
let
  src = builtins.fetchTree {
    type = "github";
    owner = "nixidae";
    repo = "nixkube";
    rev = commit;
  };
  nixkubeFor = system: import src { inherit system; };
  nixkube = nixkubeFor "x86_64-linux";
  inherit (nixkube.internal) lib;

  # kubenix/config.nix reads a built nix.conf, which is import-from-derivation.
  # The option takes any file, so this one is written during evaluation. Nix's
  # own check of the file is lost with that.
  conf =
    text:
    lib.mkForce {
      file = builtins.toFile "nix.conf" ''
        experimental-features = nix-command flakes read-only-local-store ca-derivations dynamic-derivations recursive-nix
        narinfo-cache-negative-ttl = 0
        narinfo-cache-positive-ttl = 0
        substituters = @cacheUrl@
        trusted-public-keys = @cachePublicKey@
        trusted-users = root
        connect-timeout = 5
        ${text}
      '';
    };

  inherit
    (nixkube.internal.kubenixInstance {
      module = {
        nixkube = {
          systems = {
            x86_64-linux = true;
            aarch64-linux = true;
          };
          # A preloaded image has a tag; the default names the index by digest.
          images.scratch = "ghcr.io/nixidae/nixkube/scratch:1.0.2";
          imagePullPolicy = "IfNotPresent";
          pynixd.enable = false;
          buildPods.enable = false;
          node.compat = false;
          # A store path that no cache has fails after this many seconds.
          nodeBuildTimeout = 60;
          node.nixConfig.nixConf = conf "store = daemon";
          pynixd.controller.nixConfig.nixConf = conf "";
        };
        # The node environment that the published image carries, which differs
        # from the default by pynixd. The default one is in no public cache.
        _module.args.csiPkgs = lib.mkForce (
          lib.genAttrs [ "x86_64-linux" "aarch64-linux" ] (
            system:
            let
              inherit ((nixkubeFor system).internal) pkgs;
            in
            pkgs
            // {
              nixkube-node-env = pkgs.callPackage "${src}/environments/node" { withPynixd = true; };
            }
          )
        );
      };
    })
    config
    ;

  # The controller of NixKubeBundle objects, which no cluster here uses, runs
  # from an environment that is in no public cache and in no image.
  objects = lib.filter (
    object: !(object.kind == "Deployment" && object.metadata.name == "nixkube-bundles")
  ) config.kubernetes.generated;
in
# Without string context: nothing here is to be built.
builtins.unsafeDiscardStringContext (lib.concatMapStringsSep "\n---\n" builtins.toJSON objects)
