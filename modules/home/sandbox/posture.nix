{
  config,
  inputs,
  lib,
  self,
  ...
}:
let
  sourcePrefix = toString self + "/";
  sopsNixModule = "${inputs.sops-nix}/modules/home-manager/sops.nix";
  definingFile =
    file: lib.removePrefix sourcePrefix (builtins.head (lib.splitString ", via option " file));

  graphicalHomeAggregates = [
    "development-gui"
    "linux-workstation"
  ];
in
{
  flake.lib = {
    # profile: the flake.users key; secrets: [ { name; file; } ], file as the
    # module system records a definition's location.
    sandboxSecretProblems =
      profile: secrets:
      map
        (
          s:
          "the sandbox home defines the secret ${s.name} in ${definingFile s.file}, outside modules/home/users/${profile}/; a sandbox home declares only its own profile's secrets"
        )
        (
          lib.filter (
            s:
            !(lib.hasPrefix "modules/home/users/${profile}/" (definingFile s.file))
            && definingFile s.file != sopsNixModule
          ) secrets
        );

    # units: { service = [ name ]; timer = [ name ]; socket = [ name ]; }.
    sandboxUnitProblems =
      units:
      lib.concatLists (
        lib.mapAttrsToList (
          kind: names:
          map (
            name:
            "the sandbox home enables the user ${kind} ${name}, but it has no per-user service manager (vanixiets.sandbox.userServiceManager is false); the part defining it must read that fact as `config.vanixiets.sandbox.userServiceManager or true`"
          ) (lib.filter (name: name != "sops-nix") names)
        ) units
      );

    inherit graphicalHomeAggregates;

    # home: the configuration's name; graph: its `graph`, the import tree.
    sandboxGraphicalProblems =
      home: graph:
      let
        names = map (r: r.name) (config.flake.lib.compositionRoutes "homeManager" graph);
      in
      lib.optional (!lib.elem "sandbox" names)
        "${home}: sandbox is not among its named modules; either it is no sandbox home or namedModule in modules/lib/composition.nix no longer matches the module system's labels"
      ++ map (name: "${home} reaches the graphical aggregate ${name}, but a sandbox has no display") (
        lib.filter (name: lib.elem name names) graphicalHomeAggregates
      );
  };
}
