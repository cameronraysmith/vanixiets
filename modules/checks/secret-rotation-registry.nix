# checks.x86_64-linux.secret-rotation-registry: the registry and the tree
# agree. Evaluation reads the vars/ and sops/secrets/ directory names, the
# registry's relations and clan's age plugin list into findings, and judges
# the check's own fixtures. The derivation parses the files under secrets/ and
# compares their encrypted leaves with the legacy ids. It compares with
# readerKeys both the reader keys that .sops.yaml, sops/users and sops/machines
# name and the sops headers of every encrypted file. It prints every finding and
# fails on any. The derivation's inputs are those files, the legacy ids, the
# reader keys, the entries that unlock one, the dated batches, the findings and
# the scripts, so a commit that changes none of them leaves its drvPath
# unchanged.
{
  self,
  config,
  lib,
  ...
}:
let
  registry = config.flake.secretRotation;
  ids = lib.attrNames registry.secrets;
  judges = self.lib.secretRotationRegistry;

  directories =
    path: lib.attrNames (lib.filterAttrs (_: type: type == "directory") (builtins.readDir path));
  # generator -> file -> whether the file directory holds a secret
  generatorsIn =
    dir:
    lib.genAttrs (directories dir) (
      g: lib.genAttrs (directories (dir + "/${g}")) (f: builtins.readDir (dir + "/${g}/${f}") ? secret)
    );
  liveGenerators = lib.zipAttrsWith (_: lib.zipAttrsWith (_: lib.any lib.id)) (
    map (host: generatorsIn (../../vars/per-machine + "/${host}")) (directories ../../vars/per-machine)
    ++ [ (generatorsIn ../../vars/shared) ]
  );
  liveSopsNames = directories ../../sops/secrets;

  tree = {
    ids = [
      "vars:alpha"
      "vars:bundle/token"
      "vars:bundle/secrets"
      "sops:beta"
      "legacy:secrets/shared.yaml#BETA"
    ];
    generators = {
      alpha = {
        key = true;
        "key.pub" = false;
      };
      bundle = {
        token = true;
        secrets = true;
        account-id = false;
      };
    };
    sopsNames = [ "beta" ];
  };
  treeCase = problems: args: {
    judge = _: judges.treeProblems (lib.recursiveUpdate tree args);
    inherit problems;
  };

  relations = {
    secrets = {
      a = {
        mirrors = [ "b" ];
        unlocks = [ "reader" ];
      };
      b = {
        mirrors = [ "a" ];
        unlocks = [ ];
      };
    };
    readerKeys = [ "reader" ];
  };
  relationCase = problems: args: {
    judge = _: judges.relationProblems (lib.recursiveUpdate relations args);
    inherit problems;
  };

  fixture = {
    places.console.description = "a console";
    classes = {
      token = {
        description = "a token";
        intervalDays = 365;
        triggers = [ "exposure" ];
        risk = "outside";
      };
      identifier = {
        description = "not a secret";
        intervalDays = null;
        triggers = [ ];
        risk = "none";
        neverReplaced = true;
      };
    };
    readerKeys.reader = {
      recipient = "age1reader";
      type = "x25519";
      custody = [ "file" ];
      holder = "host";
      roles = [ "machine" ];
    };
    secrets = {
      "vars:alpha" = {
        origin = "generated";
        place = "console";
        procedure = "regenerate";
        class = "token";
        unlocks = [ "reader" ];
      };
      "sops:beta" = {
        origin = "issued";
        place = "console";
        procedure = "reissue-clan-secret";
        class = "token";
        mirrors = [ "legacy:secrets/shared.yaml#BETA" ];
      };
      "legacy:secrets/shared.yaml#BETA" = {
        origin = "issued";
        place = "console";
        procedure = "reissue-legacy";
        class = "token";
        mirrors = [ "sops:beta" ];
      };
      "legacy:secrets/shared.yaml#ID" = {
        origin = "issued";
        class = "identifier";
      };
    };
  };
  # A fixture registry through the registry's own options; the refusal is
  # observed as an evaluation that fails where the accepted fixture does not.
  refused =
    changes:
    let
      evaluated =
        (lib.evalModules {
          modules = [
            ../lib/secret-rotation.nix
            { options.flake.lib = lib.mkOption { type = lib.types.raw; }; }
            { flake.secretRotation = lib.recursiveUpdate fixture changes; }
          ];
        }).config.flake.secretRotation;
    in
    !(builtins.tryEval (
      builtins.deepSeq [
        evaluated.places
        evaluated.classes
        evaluated.secrets
        evaluated.readerKeys
      ] true
    )).success;
  refusalCase = problems: changes: {
    judge = _: lib.optional (refused changes) "the fixture registry is refused";
    inherit problems;
  };
  alpha = changes: { secrets."vars:alpha" = changes; };

  # The rules the registry implements itself are judged by the problem they
  # return, so a mutant another rule also refuses still fails when its own
  # rule is gone.
  problemsOf = self.lib.secretRotationProblems;
  entries = {
    "vars:alpha" = {
      store = "vars";
      select = "alpha";
      origin = "generated";
      class = "token";
      procedure = "regenerate";
      place = "console";
      probe = null;
      ends = null;
    };
    "sops:beta" = {
      store = "clan-secret";
      select = "beta";
      origin = "issued";
      class = "token";
      procedure = "reissue-clan-secret";
      place = "console";
      probe = null;
      ends = "unknown";
    };
    "legacy:secrets/shared.yaml#ID" = {
      store = "legacy";
      select = "secrets/shared.yaml#ID";
      origin = "issued";
      class = "identifier";
      procedure = null;
      place = null;
      probe = null;
      ends = null;
    };
  };
  classes = {
    token = {
      neverReplaced = false;
      triggers = [ "issuer-expiry" ];
    };
    identifier = {
      neverReplaced = true;
      triggers = [ ];
    };
  };
  exactly = expected: got: {
    judge =
      _:
      lib.optional (got != expected) "expected ${builtins.toJSON expected}, got ${builtins.toJSON got}";
    problems = 0;
  };
  entriesCase =
    expected: changes:
    exactly expected (problemsOf.entries classes (lib.recursiveUpdate entries changes));

  # Fixture cases test the check itself and stop evaluation when wrong; the
  # live findings are the tree's and go to the build, which prints them all.
  cases = {
    treeAccepted = treeCase 0 { };
    generatorWithoutEntry = treeCase 1 { generators.gamma.key = true; };
    generatorEntryNamingNothing = treeCase 1 { ids = tree.ids ++ [ "vars:delta" ]; };
    secretFileWithoutEntry = treeCase 1 { generators.bundle.extra = true; };
    fileEntryNamingNothing = treeCase 1 { ids = tree.ids ++ [ "vars:bundle/gone" ]; };
    clanSecretWithoutEntry = treeCase 1 {
      sopsNames = [
        "beta"
        "gamma"
      ];
    };
    clanSecretEntryNamingNothing = treeCase 1 { ids = tree.ids ++ [ "sops:gone" ]; };

    relationsAccepted = relationCase 0 { };
    mirrorOneWay = relationCase 1 { secrets.b.mirrors = [ ]; };
    mirrorTargetMissing = relationCase 1 {
      secrets.a.mirrors = [
        "b"
        "c"
      ];
    };
    unlocksNoReaderKey = relationCase 1 {
      secrets.a.unlocks = [
        "reader"
        "other"
      ];
    };
    readerKeyNotUnlocked = relationCase 1 {
      readerKeys = [
        "reader"
        "other"
      ];
    };

    entriesAccepted = entriesCase [ ] { };
    unknownStorePrefix =
      entriesCase
        [
          "secret:delta: an id starts with one of sops:, legacy:, outside:, vars:"
        ]
        {
          "secret:delta" = entries."legacy:secrets/shared.yaml#ID" // {
            store = null;
          };
        };
    storeDisagrees = entriesCase [ "vars:alpha: store clan-secret takes ids starting sops:" ] {
      "vars:alpha".store = "clan-secret";
    };
    selectDisagrees = entriesCase [ "vars:alpha: select gamma differs from the id" ] {
      "vars:alpha".select = "gamma";
    };
    neverReplacedWithProcedure = entriesCase [
      "legacy:secrets/shared.yaml#ID: class identifier is never replaced and takes procedure null, not reissue-legacy"
    ] { "legacy:secrets/shared.yaml#ID".procedure = "reissue-legacy"; };
    replacedWithoutProcedure = entriesCase [ "vars:alpha: class token needs a procedure" ] {
      "vars:alpha".procedure = null;
    };
    placeMissing = entriesCase [ "vars:alpha: class token needs a place, or place unrecorded" ] {
      "vars:alpha".place = null;
    };
    issuedWithoutEnds = entriesCase [
      "sops:beta: an issued value of class token needs ends: a date (YYYY-MM-DD), never or unknown"
    ] { "sops:beta".ends = null; };
    probedWithoutEnds = entriesCase [ ] {
      "sops:beta" = {
        ends = null;
        probe.host = "host";
      };
    };
    bothForms =
      entriesCase
        [
          "vars:alpha/key: vars:alpha is also entered; a generator is entered whole or file by file"
        ]
        {
          "vars:alpha/key" = entries."vars:alpha" // {
            select = "alpha/key";
          };
        };
    placesAccepted = exactly [ ] (problemsOf.places { console = { }; });
    reservedPlaceName = exactly [
      "places.unrecorded: the name is reserved for a secret whose place has not been established"
    ] (problemsOf.places { unrecorded = { }; });

    # Each of these is refused by the option type that guards its one field.
    fixtureAccepted = refusalCase 0 { };
    placeMisspelt = refusalCase 1 (alpha {
      place = "consol";
    });
    classMisspelt = refusalCase 1 (alpha {
      class = "tokn";
    });
    procedureMisspelt = refusalCase 1 (alpha {
      procedure = "regnerate";
    });
    endsNever = refusalCase 0 (alpha {
      ends = "never";
    });
    endsLeapDay = refusalCase 0 (alpha {
      ends = "2028-02-29";
    });
    endsNoLeapDay = refusalCase 1 (alpha {
      ends = "2027-02-29";
    });
    endsNoSuchDay = refusalCase 1 (alpha {
      ends = "2027-04-31";
    });
    endsMisspelt = refusalCase 1 (alpha {
      ends = "unkown";
    });
    unrecordedBesideCustody = refusalCase 1 {
      readerKeys.reader.custody = [
        "unrecorded"
        "file"
      ];
    };
    mirrorUndeclared = refusalCase 1 (alpha {
      mirrors = [ "sops:gone" ];
    });
    unlocksUndeclared = refusalCase 1 (alpha {
      unlocks = [ "nobody" ];
    });

    pluginsAccepted = exactly [ ] (judges.pluginProblems [ ]);
    pluginNamed = exactly [
      "clan.secrets.age.plugins: names age-plugin-yubikey, which clan resolves in clan-core's nixpkgs ahead of the caller's PATH"
    ] (judges.pluginProblems [ "age-plugin-yubikey" ]);
  };

  liveFindings =
    judges.treeProblems {
      inherit ids;
      generators = liveGenerators;
      sopsNames = liveSopsNames;
    }
    ++ judges.relationProblems {
      secrets = lib.mapAttrs (_: s: { inherit (s) mirrors unlocks; }) registry.secrets;
      readerKeys = lib.attrNames registry.readerKeys;
    }
    ++ judges.pluginProblems self.clan.secrets.age.plugins;
in
{
  perSystem =
    { pkgs, system, ... }:
    let
      legacyIds = pkgs.writeText "secret-rotation-legacy-ids.json" (
        builtins.toJSON (lib.filter (lib.hasPrefix "legacy:") ids)
      );
      readerData = pkgs.writeText "secret-rotation-reader-keys.json" (
        builtins.toJSON {
          readerKeys = lib.mapAttrs (_: k: { inherit (k) recipient type roles; }) registry.readerKeys;
          unlocks = lib.mapAttrs (_: s: s.unlocks) (
            lib.filterAttrs (_: s: s.unlocks != [ ]) registry.secrets
          );
          batches = lib.mapAttrs (_: b: {
            inherit (b) retiresReaderTypes enforced;
          }) registry.datedBatches;
        }
      );
      findings = pkgs.writeText "secret-rotation-findings.json" (builtins.toJSON liveFindings);
      source = lib.fileset.toSource {
        root = ../..;
        fileset = lib.fileset.unions [
          ../../.sops.yaml
          ../../secrets
          ../../sops/users
          ../../sops/machines
          ../../sops/secrets
          ../../vars
        ];
      };
      python = pkgs.python3.withPackages (p: [ p.pyyaml ]);
      legacy = pkgs.runCommand "secret-rotation-registry" { } ''
        failed=0
        ${python}/bin/python3 ${./secret-rotation-registry/legacy_leaves.py} \
          ${source} ${legacyIds} ${findings} > result || failed=1
        ${python}/bin/python3 ${./secret-rotation-registry/reader_keys.py} \
          ${source} ${readerData} >> result || failed=1
        cat result
        [ "$failed" -eq 0 ]
        mv result $out
      '';
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks.secret-rotation-registry.class = "small";
      checks.secret-rotation-registry = self.lib.judgeCases {
        name = "secret-rotation-registry";
        judge = _: [ ];
        inherit cases;
      } legacy;
    };
}
