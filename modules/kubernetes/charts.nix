# flake.lib.renderChart: a Helm chart as one manifest, rendered in a build. Its
# hooks are left out: Flux applies objects and runs no hook. The build fails
# when the chart names an image that `images`, a file of pins, does not hold.
_: {
  flake.lib.renderChart =
    {
      pkgs,
      name,
      namespace,
      chart,
      values,
      images,
    }:
    let
      inherit (pkgs) lib;
    in
    pkgs.runCommand "${name}.yaml"
      {
        nativeBuildInputs = [ pkgs.kubernetes-helm ];
        pinned = map (pin: "${pin.imageName}:${pin.finalImageTag}") (lib.importJSON images);
        values = builtins.toJSON values;
        passAsFile = [ "values" ];
      }
      ''
        HOME=$TMPDIR helm template ${name} ${chart} --namespace ${namespace} \
          --no-hooks --skip-tests \
          --kube-version ${lib.head (lib.splitString "+" pkgs.k3s.version)} --values "$valuesPath" > $out
        sed -nE 's/^ *(- )?(image: |--acme-http01-solver-image=)"?([^" ]+)"?$/\3/p' $out > images
        [ -s images ]
        while read -r image; do
          [[ " $pinned " == *" $image "* ]] || { echo "$image is not in ${baseNameOf images}"; exit 1; }
        done < images
      '';
}
