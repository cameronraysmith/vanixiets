# Flux, from its own CLI, and the objects by which it follows the cluster's
# repository: one source, one Kustomization over cluster/, which holds one
# Kustomization per unit.
_: {
  flake.modules.kubernetes.flux =
    {
      config,
      lib,
      pkgs,
      writeObjects,
      ...
    }:
    let
      pinned = map (pin: "${pin.imageName}:${pin.finalImageTag}") (lib.importJSON ./images.json);

      kustomization = name: spec: {
        apiVersion = "kustomize.toolkit.fluxcd.io/v1";
        kind = "Kustomization";
        metadata = {
          inherit name;
          namespace = "flux-system";
        };
        spec = {
          interval = "1m";
          retryInterval = "20s";
          prune = true;
          sourceRef = {
            kind = "GitRepository";
            name = "fleet";
          };
        }
        // spec;
      };

      unit =
        name: u:
        kustomization name (
          {
            path = "./${name}";
            wait = true;
            inherit (u) timeout;
          }
          // lib.optionalAttrs (u.dependsOn != [ ]) {
            dependsOn = map (dependency: { name = dependency; }) u.dependsOn;
          }
          // lib.optionalAttrs u.decrypt {
            decryption = {
              provider = "sops";
              secretRef.name = "sops-age";
            };
          }
        );
    in
    {
      bootstrap = {
        # As Flux's CLI prints it, but for one flag: a unit looks again at one it
        # depends on after 5 s, not 30. The build fails when Flux names an image
        # that is not pinned.
        flux =
          pkgs.runCommand "flux-install.yaml"
            {
              nativeBuildInputs = [
                pkgs.fluxcd
                pkgs.yq-go
              ];
              inherit pinned;
            }
            ''
              HOME=$TMPDIR flux install --export \
                --components=source-controller,kustomize-controller,notification-controller |
                yq '(select(.kind == "Deployment" and .metadata.name == "kustomize-controller")
                  | .spec.template.spec.containers[0].args) += "--requeue-dependency=5s"' > $out
              [ "$(grep -c requeue-dependency=5s $out)" = 1 ]
              sed -n 's/^ *image: //p' $out | while read -r image; do
                [[ " $pinned " == *" $image "* ]] || { echo "$image is not in images.json"; exit 1; }
              done
            '';
        flux-sync = writeObjects "flux-sync.yaml" [
          {
            apiVersion = "source.toolkit.fluxcd.io/v1";
            kind = "GitRepository";
            metadata = {
              name = "fleet";
              namespace = "flux-system";
            };
            spec = {
              inherit (config.git) interval url;
              ref.branch = config.git.branch;
            };
          }
          (kustomization "fleet" { path = "./cluster"; })
        ];
      };
      extraFiles."cluster/units.yaml" = writeObjects "units.yaml" (lib.mapAttrsToList unit config.units);
    };
}
