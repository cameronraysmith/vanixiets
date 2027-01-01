# flake.lib.vars: the one reading of clan's committed vars layout (clan-core
# nixosModules/clanCore/vars/public/in_repo.nix:14-21; world assumption A320).
# A public file's value is the untrimmed contents of <relPath>/value; a
# secret's encrypted contents are <relPath>/secret, and its recipients are
# <relPath>/{machines,groups,users}/<name>. A generator's files sit under
# vars/shared/ when it is shared and vars/per-machine/<machine>/ otherwise.
#
# `path` returns a path value at the repository root, so interpolating it
# copies one file to the store, as the path literals it replaces did; a
# "${self}/…" string would refer into the whole flake source instead. Callers
# keep their own read primitive (readFile, fileContents, trim, hashFile,
# readDir) and their path-or-string kind.
#
# With modules/system/secrets.nix (a host's generators, through
# `vanixiets.secrets`) this file is the secret seam. Outside the two, only
# the files in the `expected` list of
# modules/checks/secrets-seam-confinement.nix spell clan vars or the committed
# layout, each for the reason given there.
#
# Among the files of that list, these spell the committed layout: the
# independent judge in modules/checks/sops-correspondence.nix, and
# modules/checks/langfuse-query.nix, which interpolates encrypted files on
# purpose. The list also has modules/checks/commit-signing-key.nix, which
# spells a delivered key path (/run/secrets/vars/shared/…) in a fixture home,
# not the committed layout. modules/home/ai/omnigent/credentials.nix is not
# on the list: it builds the committed ciphertext's path from the backend's
# rel_dir, read through `flake.lib.secretsBackend.generatorsOf`, to check what
# sops-nix installs, and spells no layout literal.
{ lib, ... }:
let
  relPath =
    {
      generator,
      file,
      machine ? null,
    }:
    if machine == null then
      "vars/shared/${generator}/${file}"
    else
      "vars/per-machine/${machine}/${generator}/${file}";

  path = args: ../.. + "/${relPath args}";

  public = args: builtins.readFile (path args + "/value");

  exists =
    {
      secret ? true,
      ...
    }@args:
    builtins.pathExists (
      path (removeAttrs args [ "secret" ]) + (if secret then "/secret" else "/value")
    );

  isRecipient =
    args:
    {
      machine ? null,
      group ? null,
      user ? null,
    }:
    let
      named = lib.filter (s: s.name != null) [
        {
          dir = "machines";
          name = machine;
        }
        {
          dir = "groups";
          name = group;
        }
        {
          dir = "users";
          name = user;
        }
      ];
      sub = lib.head named;
    in
    assert lib.assertMsg (
      lib.length named == 1
    ) "flake.lib.vars.isRecipient: name exactly one of machine, group, user";
    builtins.pathExists (path args + "/${sub.dir}/${sub.name}");

  entries = dir: if builtins.pathExists dir then builtins.attrNames (builtins.readDir dir) else [ ];

  # Every recipient of one committed secret file, by kind.
  recipients =
    args: lib.genAttrs [ "machines" "groups" "users" ] (kind: entries (path args + "/${kind}"));

  generatorTree =
    {
      generator,
      file ? null,
    }:
    let
      sharedDir = ../.. + "/vars/shared/${generator}";
      perMachineDir = ../.. + "/vars/per-machine";
      shared = builtins.pathExists sharedDir;
      inScope =
        dir: if file == null then builtins.pathExists dir else builtins.pathExists (dir + "/${file}");
      holders = lib.filter (m: inScope (perMachineDir + "/${m}/${generator}")) (entries perMachineDir);
      generatorDirs =
        if shared then [ sharedDir ] else map (m: perMachineDir + "/${m}/${generator}") holders;
      secretDirs = lib.concatMap (
        d:
        map (f: d + "/${f}") (
          lib.filter (f: (file == null || f == file) && builtins.pathExists (d + "/${f}/secret")) (entries d)
        )
      ) generatorDirs;
      linked =
        sub: lib.sort lib.lessThan (lib.unique (lib.concatMap (f: entries (f + "/${sub}")) secretDirs));
    in
    {
      inherit shared;
      machines = if shared then linked "machines" else holders;
      groups = linked "groups";
      users = linked "users";
    };
in
{
  flake.lib.vars = {
    inherit
      relPath
      path
      public
      exists
      isRecipient
      recipients
      generatorTree
      ;
  };
}
