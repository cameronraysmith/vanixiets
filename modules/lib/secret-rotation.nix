# flake.secretRotation: the registry of every managed secret and every age
# reader key, read as `.#secretRotation`. Entries are written beside the
# definition of the secret they describe; places, classes, destroyed readers
# and dated batches are declared once, under modules/lib/secret-rotation/.
# Nothing here reads a host configuration or the clock: `resolved` reads the
# committed vars tree through flake.lib.vars only.
{ config, lib, ... }:
let
  inherit (lib) types mkOption;
  cfg = config.flake.secretRotation;

  stores = {
    vars = "vars";
    clan-secret = "sops";
    legacy = "legacy";
    outside = "outside";
  };
  storeOfPrefix = lib.mapAttrs' (store: prefix: lib.nameValuePair prefix store) stores;

  readerKeyTypes = [
    "x25519"
    "x25519-from-ssh"
    "mlkem768-x25519"
    "mlkem768-p256-tag"
  ];
  classRisks = [
    "outside"
    "trust"
    "inside"
    "data"
    "none"
  ];

  sourcesOption = mkOption {
    type = types.listOf types.str;
    default = [ ];
    description = "References this rests on, each its title and URL.";
  };

  placeModule = {
    options = {
      description = mkOption {
        type = types.str;
        description = "Where the operator goes, and what to open there.";
      };
      url = mkOption {
        type = types.nullOr types.str;
        default = null;
        description = "The console's address; null for a place without one.";
      };
      account = mkOption {
        type = types.nullOr types.str;
        default = null;
        description = "The account to sign in as; null when the place has none or one only.";
      };
    };
  };

  classModule = {
    options = {
      description = mkOption {
        type = types.str;
        description = "What the class holds.";
      };
      intervalDays = mkOption {
        type = types.nullOr types.ints.positive;
        description = "Days between rotations; null for a class due on events only. The interval is this fleet's own choice, following a source only where that source names an interval; a class's sources otherwise support the need to rotate and its triggers, and where one argues against fixed schedules the two disagree, pending a decision.";
      };
      expiryLeadDays = mkOption {
        type = types.nullOr types.ints.positive;
        default = null;
        description = "Days before an issuer-side or certificate expiry at which a value is due, when that comes before its interval.";
      };
      triggers = mkOption {
        type = types.listOf (
          types.enum [
            "exposure"
            "reader-removed"
            "offboarding"
            "issuer-expiry"
            "ca-expiry"
            "host-reinstall"
          ]
        );
        description = "Events that make a value of this class due at once.";
      };
      sources = sourcesOption;
      risk = mkOption {
        type = types.enum classRisks;
        description = "The class's default risk, which orders replacements in a dated batch.";
      };
      neverReplaced = mkOption {
        type = types.bool;
        default = false;
        description = "Whether the class's values are never replaced; such a value takes no procedure.";
      };
    };
  };

  secretModule =
    { name, ... }:
    let
      parsed = builtins.match "(${lib.concatStringsSep "|" (lib.attrValues stores)}):(.+)" name;
    in
    {
      options = {
        store = mkOption {
          type = types.nullOr (types.enum (lib.attrNames stores));
          default = if parsed == null then null else storeOfPrefix.${lib.head parsed};
          defaultText = lib.literalMD "the store the id's prefix names";
          description = "The store holding the value; null only for an id with no store's prefix, which the registry refuses.";
        };
        select = mkOption {
          type = types.str;
          default = if parsed == null then name else lib.elemAt parsed 1;
          defaultText = lib.literalMD "the id after its prefix";
          description = "The generator, `<generator>/<file>` for one file of a generator entered file by file, the clan secret name or `<file>#<key>` the entry describes; a description for an `outside` entry.";
        };
        origin = mkOption {
          type = types.enum [
            "generated"
            "issued"
            "imported"
          ];
          description = "Whether the fleet generates the value, an issuer issues it, or it is made elsewhere and stored here.";
        };
        place = mkOption {
          type = types.nullOr (types.enum (lib.attrNames cfg.places ++ [ "unrecorded" ]));
          default = null;
          description = "Where the value is rotated; `unrecorded` means the place has not been established, and names no issuer. Null only for a value of a class with `neverReplaced`.";
        };
        procedure = mkOption {
          type = types.nullOr (
            types.enum [
              "regenerate"
              "reissue-prompt"
              "reissue-set"
              "reissue-clan-secret"
              "reissue-legacy"
              "reissue-actions"
              "rekey-reader"
              "regenerate-and-mirror"
              "ca-overlap"
              "signing-overlap"
              "event-only"
              "relogin"
              "unrecorded"
            ]
          );
          default = null;
          description = "The steps that rotate the value; null, and only null, for a value of a class with `neverReplaced`. `relogin` is a sign-in again through the application that holds the value, which stores the new one itself. `unrecorded` means the procedure for replacing it has not been established, and names no steps.";
        };
        class = mkOption {
          type = types.enum (lib.attrNames cfg.classes);
          description = "The class whose interval and triggers apply.";
        };
        overlap = mkOption {
          type = types.bool;
          default = false;
          description = "True states that the issuer is known to accept the old and the new value at the same time; false states nothing and is the safe default.";
        };
        ends = mkOption {
          type = types.nullOr (types.either (types.enum openEnds) calendarDate);
          default = null;
          description = "The UTC date on which the value expires at its issuer, as YYYY-MM-DD; `never` if it does not expire, `unknown` if the date has not been established. An issued value of a class with the trigger `issuer-expiry` must set one of these unless `probe` reads its expiry date; null states nothing. The fleet alert rules SecretValueEndsSoon and SecretValueEnded read the dates, so a replacement updates this with the value.";
        };
        mirrors = mkOption {
          type = types.listOf (types.enum (lib.remove name (lib.attrNames cfg.secrets)));
          default = [ ];
          description = "Ids of the copies that rotate with this value.";
        };
        retired = mkOption {
          type = types.bool;
          default = false;
          description = "Whether the value has no definition left and waits for deletion.";
        };
        risk = mkOption {
          type = types.nullOr (types.enum (classRisks ++ [ "accepted" ]));
          default = null;
          description = "An override of the class's risk; `accepted` marks a value the person treats as disclosed.";
        };
        unlocks = mkOption {
          type = types.listOf (types.enum (lib.attrNames cfg.readerKeys));
          default = [ ];
          description = "Names of the reader keys whose private halves the value holds.";
        };
        probe = mkOption {
          type = types.nullOr (
            types.submodule {
              options = {
                host = mkOption {
                  type = types.str;
                  description = "The fleet host holding the database; on any other host the report reaches it as root@<host>.sciexp.internal.";
                };
                database = mkOption {
                  type = types.str;
                  description = "Absolute path of the omp agent.db holding the grant.";
                };
                python = mkOption {
                  type = types.nullOr types.str;
                  default = null;
                  description = "Absolute path of a python3 on the host that can read the database, which reads it there and prints only the sign-in and disable fields; needed when the report runs elsewhere.";
                };
                user = mkOption {
                  type = types.nullOr types.str;
                  default = null;
                  description = "The account owning the database, as which the python runs on another host, so that no file sqlite creates beside the database belongs to root; needed when the report runs elsewhere.";
                };
              };
            }
          );
          default = null;
          description = "Where `secret-rotation-report --omp-grants` reads the sign-in time of an omp grant of a class the issuer ends a fixed time after sign-in; null leaves its date unknown.";
        };
      };
    };

  openEnds = [
    "never"
    "unknown"
  ];
  # Only days the calendar has: the alert rules compute with the date.
  calendarDate =
    types.strMatching "20[0-9]{2}-((0[13578]|1[02])-(0[1-9]|[12][0-9]|3[01])|(0[469]|11)-(0[1-9]|[12][0-9]|30)|02-(0[1-9]|1[0-9]|2[0-8]))|20([02468][048]|[13579][26])-02-29"
    // {
      description = "date of the calendar written YYYY-MM-DD";
    };

  readerKeyModule = {
    options = {
      recipient = mkOption {
        type = types.str;
        description = "The age recipient, as the tree names it.";
      };
      type = mkOption {
        type = types.enum readerKeyTypes;
        description = "The kind of key; `x25519-from-ssh` is computed from an SSH key.";
      };
      custody = mkOption {
        type =
          types.addCheck (types.nonEmptyListOf (
            types.enum [
              "file"
              "password-manager"
              "hardware"
              "offline"
              "unrecorded"
            ]
          )) (custody: !lib.elem "unrecorded" custody || custody == [ "unrecorded" ])
          // {
            description = "non-empty list of file, password-manager, hardware or offline, or exactly [ \"unrecorded\" ]";
          };
        description = "Where the private half is kept, as declared; `unrecorded` alone means its custody has not been established, never that it is held nowhere.";
      };
      holder = mkOption {
        type = types.str;
        description = "The person, host or runner holding the key.";
      };
      roles = mkOption {
        type = types.nonEmptyListOf (
          types.enum [
            "root"
            "home"
            "machine"
            "deployer"
            "ci"
            "recovery"
          ]
        );
        description = "What the key is used for.";
      };
      clanUsers = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = "The clan users (`sops/users/<name>`) whose `key.json` lists this recipient; a clan user holding several keys is named by each of their entries.";
      };
      reads = mkOption {
        type = types.nullOr (types.nonEmptyListOf types.str);
        default = null;
        description = "When set, the only encrypted files, as repository-relative paths, whose sops header may name this recipient, each of which must; null leaves the key's reach to the rules and groups that name it.";
      };
      description = mkOption {
        type = types.nullOr types.str;
        default = null;
        description = "What the custody leaves out, such as a seed the hardware releases with its PIN.";
      };
    };
  };

  datedBatchModule = {
    options = {
      date = mkOption {
        type = types.nullOr (types.strMatching "[0-9]{4}-[0-9]{2}-[0-9]{2}");
        description = "The day after which every unfinished value of the batch is due; null until set.";
      };
      description = mkOption {
        type = types.str;
        description = "What the batch moves.";
      };
      sources = sourcesOption;
      retiresReaderTypes = mkOption {
        type = types.listOf (types.enum readerKeyTypes);
        description = "Reader key types no file may keep once the batch is done.";
      };
      reencryptions = mkOption {
        type = types.listOf (types.strMatching "[0-9a-f]{40}");
        default = [ ];
        description = "Hashes on main of the batch's re-encryption commits, which are not rotations.";
      };
      enforced = mkOption {
        type = types.bool;
        default = false;
        description = "Whether a reader of a retired type fails the registry check.";
      };
    };
  };

  # The rules for the entries:
  #
  # - Store and select must agree with the id, which the report and the checks
  #   match against the tree.
  # - A generator is entered whole or file by file, never both.
  # - A value of a class whose values are never replaced has no procedure and
  #   may have no place. Every other value has both.
  # - An issued value that its issuer may end says when, or that nobody knows.
  #
  # Each rule returns its problems as data, and `refuse` is the one place that
  # throws them.
  entryProblems =
    classes: secrets:
    lib.concatLists (
      lib.mapAttrsToList (
        id: s:
        (
          if s.store == null then
            [
              "${id}: an id starts with one of ${
                lib.concatMapStringsSep ", " (p: "${p}:") (lib.attrValues stores)
              }"
            ]
          else if !lib.hasPrefix "${stores.${s.store}}:" id then
            [ "${id}: store ${s.store} takes ids starting ${stores.${s.store}}:" ]
          else
            lib.optional (
              s.store != "outside" && id != "${stores.${s.store}}:${s.select}"
            ) "${id}: select ${s.select} differs from the id"
        )
        ++ lib.optional (
          classes.${s.class}.neverReplaced && s.procedure != null
        ) "${id}: class ${s.class} is never replaced and takes procedure null, not ${s.procedure}"
        ++ lib.optional (
          !classes.${s.class}.neverReplaced && s.procedure == null
        ) "${id}: class ${s.class} needs a procedure"
        ++ lib.optional (
          !classes.${s.class}.neverReplaced && s.place == null
        ) "${id}: class ${s.class} needs a place, or place unrecorded"
        ++ lib.optional (
          s.origin == "issued"
          && lib.elem "issuer-expiry" classes.${s.class}.triggers
          && s.probe == null
          && s.ends == null
        ) "${id}: an issued value of class ${s.class} needs ends: a date (YYYY-MM-DD), never or unknown"
        ++ (
          let
            whole = "vars:${lib.head (lib.splitString "/" s.select)}";
          in
          lib.optional (
            s.store == "vars" && lib.hasInfix "/" s.select && secrets ? ${whole}
          ) "${id}: ${whole} is also entered; a generator is entered whole or file by file"
        )
      ) secrets
    );

  placeProblems =
    places:
    lib.optional (
      places ? unrecorded
    ) "places.unrecorded: the name is reserved for a secret whose place has not been established";

  refuse =
    what: problems: value:
    if problems == [ ] then value else throw "${what}:\n${lib.concatLines problems}";
in
{
  options.flake.secretRotation = {
    places = mkOption {
      type = types.attrsOf (types.submodule placeModule);
      default = { };
      apply = places: refuse "flake.secretRotation.places" (placeProblems places) places;
      description = "Places where values are rotated: a console account, clan, or a local procedure.";
    };
    classes = mkOption {
      type = types.attrsOf (types.submodule classModule);
      default = { };
      description = "Interval classes with their triggers, sources and default risk.";
    };
    secrets = mkOption {
      type = types.attrsOf (types.submodule secretModule);
      default = { };
      apply = secrets: refuse "flake.secretRotation.secrets" (entryProblems cfg.classes secrets) secrets;
      description = "One entry per managed secret, keyed `vars:<generator>` or `vars:<generator>/<file>`, `sops:<name>`, `legacy:<file>#<key>` or `outside:<name>`.";
    };
    destroyedReaders = mkOption {
      type = types.listOf (types.strMatching "age1[0-9a-z]+");
      default = [ ];
      description = "Former readers' recipients whose private halves are recorded as destroyed.";
    };
    readerKeys = mkOption {
      type = types.attrsOf (types.submodule readerKeyModule);
      default = { };
      description = "Every age reader key the tree names.";
    };
    datedBatches = mkOption {
      type = types.attrsOf (types.submodule datedBatchModule);
      default = { };
      description = "Rotations every value of a set is due for by one date.";
    };
    resolved = mkOption {
      type = types.attrsOf (types.attrsOf types.raw);
      readOnly = true;
      description = ''
        Per `vars` entry, read from the committed tree: `hosts`, the machines
        holding a per-machine generator (or its file) or linked beside a
        shared generator's secret files (or that file), and `readers`, the
        `users` and `groups` linked beside them.
      '';
    };
  };

  config.flake.lib.secretRotationProblems = {
    places = placeProblems;
    entries = entryProblems;
  };

  # id -> date, for each live value with a dated end.
  config.flake.lib.secretEnds = lib.mapAttrs (_: s: s.ends) (
    lib.filterAttrs (_: s: !s.retired && s.ends != null && !lib.elem s.ends openEnds) cfg.secrets
  );

  config.flake.secretRotation.resolved = lib.mapAttrs (
    _: s:
    let
      parts = lib.splitString "/" s.select;
      tree = config.flake.lib.vars.generatorTree {
        generator = lib.head parts;
        file = if lib.length parts == 2 then lib.last parts else null;
      };
    in
    {
      hosts = tree.machines;
      readers = {
        inherit (tree) users groups;
      };
    }
  ) (lib.filterAttrs (_: s: s.store == "vars") cfg.secrets);
}
