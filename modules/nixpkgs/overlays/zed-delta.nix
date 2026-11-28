# Zed Industries' Delta agent workspace, from the Linux-only delta-nix flake.
# It is exposed as zed-delta because `delta` names the git diff pager that git,
# jujutsu and lazygit invoke (modules/home/development/git.nix).
# Delta runs git in the bare clones it manages under ~/.local/share/delta,
# which the account's safe.bareRepository = explicit refuses, so this wrapper
# sets it to all through GIT_CONFIG_COUNT for Delta's process tree only. It
# wraps delta-nix's wrapper, which keeps LD_LIBRARY_PATH and
# DELTA_UPDATE_EXPLANATION; the desktop entries are rewritten to exec it.
{ inputs, ... }:
{
  nixpkgsOverlaysByName.zed-delta = [
    (
      _final: prev:
      prev.lib.optionalAttrs prev.stdenv.hostPlatform.isLinux {
        zed-delta =
          let
            delta = inputs.delta.packages.${prev.stdenv.hostPlatform.system}.delta;
          in
          prev.runCommand "zed-delta-${delta.version}"
            {
              nativeBuildInputs = [ prev.makeWrapper ];
              meta = delta.meta // {
                mainProgram = "zed-delta";
              };
            }
            ''
              makeWrapper ${delta}/bin/delta $out/bin/zed-delta \
                --set GIT_CONFIG_COUNT 1 \
                --set GIT_CONFIG_KEY_0 safe.bareRepository \
                --set GIT_CONFIG_VALUE_0 all
              mkdir -p $out/share/applications
              for entry in ${delta}/share/*; do
                if [ "$(basename "$entry")" != applications ]; then
                  ln -s "$entry" $out/share/
                fi
              done
              for desktopFile in ${delta}/share/applications/*.desktop; do
                substitute "$desktopFile" "$out/share/applications/$(basename "$desktopFile")" \
                  --replace-fail "Exec=${delta}/bin/delta " "Exec=$out/bin/zed-delta "
              done
            '';
      }
    )
  ];
}
