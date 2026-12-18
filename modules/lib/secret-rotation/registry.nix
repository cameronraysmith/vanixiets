# The judges of checks.x86_64-linux.secret-rotation-registry that run at
# evaluation: treeProblems compares the registry's ids with the directory
# names of vars/ and sops/secrets/, relationProblems holds mirrors and
# unlocks, and pluginProblems keeps clan's age plugin list empty. All are
# pure over their arguments; the legacy files are judged at build time
# inside the check's derivation.
{ lib, ... }:
let
  treeProblems =
    {
      ids,
      generators,
      sopsNames,
    }:
    let
      vars = map (lib.removePrefix "vars:") (lib.filter (lib.hasPrefix "vars:") ids);
      whole = lib.filter (s: !lib.hasInfix "/" s) vars;
      perFile = lib.filter (lib.hasInfix "/") vars;
      perFileOf = g: lib.filter (lib.hasPrefix "${g}/") perFile;
      sops = map (lib.removePrefix "sops:") (lib.filter (lib.hasPrefix "sops:") ids);
    in
    lib.concatLists (
      lib.mapAttrsToList (
        g: files:
        if lib.elem g whole then
          [ ]
        else if perFileOf g == [ ] then
          [ "vars/**/${g}: generator ${g} has no entry" ]
        else
          map (f: "vars/**/${g}/${f}: secret file of ${g} has no vars:${g}/${f} entry") (
            lib.filter (f: files.${f} && !lib.elem "${g}/${f}" perFile) (lib.attrNames files)
          )
      ) generators
    )
    ++ map (g: "vars:${g}: no generator directory ${g} under vars/") (
      lib.filter (g: !generators ? ${g}) whole
    )
    ++ map (s: "vars:${s}: no file directory ${s} under vars/") (
      lib.filter (
        s:
        let
          parts = lib.splitString "/" s;
          g = lib.head parts;
        in
        !(generators ? ${g} && generators.${g} ? ${lib.last parts})
      ) perFile
    )
    ++ map (n: "sops/secrets/${n}: has no sops:${n} entry") (lib.filter (n: !lib.elem n sops) sopsNames)
    ++ map (n: "sops:${n}: no directory sops/secrets/${n}") (
      lib.filter (n: !lib.elem n sopsNames) sops
    );

  relationProblems =
    { secrets, readerKeys }:
    lib.concatLists (
      lib.mapAttrsToList (
        id: s:
        map (
          m:
          if !secrets ? ${m} then
            "${id}: mirrors ${m}, which is not entered"
          else if !lib.elem id secrets.${m}.mirrors then
            "${id}: mirrors ${m}, which does not mirror it back"
          else
            null
        ) s.mirrors
        ++ map (r: "${id}: unlocks ${r}, which is no reader key") (
          lib.filter (r: !lib.elem r readerKeys) s.unlocks
        )
      ) secrets
    )
    ++ map (r: "readerKeys.${r}: no entry unlocks it") (
      lib.filter (r: !lib.any (s: lib.elem r s.unlocks) (lib.attrValues secrets)) readerKeys
    );

  pluginProblems = map (
    p:
    "clan.secrets.age.plugins: names ${p}, which clan resolves in clan-core's nixpkgs ahead of the caller's PATH"
  );
in
{
  flake.lib.secretRotationRegistry = {
    treeProblems = args: lib.filter (p: p != null) (treeProblems args);
    relationProblems = args: lib.filter (p: p != null) (relationProblems args);
    inherit pluginProblems;
  };
}
