{ ... }:
{
  flake.modules.homeManager.compute =
    { pkgs, flake, ... }:
    let
      # nix2container's patched skopeo with nix: transport for container manifest operations
      skopeo-nix2container =
        flake.inputs.nix2container.packages.${pkgs.stdenv.hostPlatform.system}.skopeo-nix2container;
    in
    {
      home.packages = with pkgs; [
        argo-workflows
        argocd
        argocd-autopilot
        crane
        crossplane-cli
        ctlptl
        cue
        dive
        (google-cloud-sdk.withExtraComponents [
          google-cloud-sdk.components.gke-gcloud-auth-plugin
        ])
        s5cmd
        hcloud
        holos # from nixpkgs (custom version available at .#debug.holos)
        # kcl
        kind
        kluctl
        krew
        kubectl
        clusterctl
        kubectx
        kubernetes-helm
        kustomize
        lima
        namespace-cli
        ngrok
        skopeo-nix2container
        step-cli
        tenv
        timoni
        vcluster
        # https://github.com/NixOS/nixpkgs/issues/381980
        # ❯ yarn dlx wrangler ...
        # wrangler
      ];
    };
}
