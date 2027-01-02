# checks.x86_64-linux.release-deploy-rehearsal-keys: what
# pkgs/by-name/release-deploy says of keys, signers and hosts above its
# question. The program runs as built, then each mutant below, which must fail
# exactly the cases listed for it. The repository is a flake without inputs,
# which the program evaluates with the real nix.
{ config, lib, ... }:
let
  # What each landing in keys.git does to the file, as a sed script, and the
  # lines about keys that its release must print. A line that ends in `*` is
  # compared up to there.
  facts = "modules/lib/fleet-convergence.nix";
  onServers = "modules/system/fleet-convergence.nix";
  strong = "  CHANGES KEYS OR WHO MAY RELEASE: ";
  same = "  ${facts} changed; the keys, signers and hosts are the same, the rest of the change is for review";
  inFile = file: script: says: { inherit file script says; };
  inFacts = inFile facts;
  # Merged over the facts file's values by the flake.
  inOther = inFile "modules/other.nix";
  differs = {
    signer-exchanged = inFacts "s/key two/key three/" "${strong}fleetConvergence.signers (different)";
    signer-added = inFacts ''s/"key two"/& "key three"/'' "${strong}fleetConvergence.signers (different)";
    signer-removed = inFacts ''s/ "key two"//'' "${strong}fleetConvergence.signers (different)";
    host-enrolled = inFacts ''s/"pyrite"/& "cinnabar"/'' "${strong}fleetConvergence.enrolled (different)";
    branch-changed = inFacts ''s/"deploy"/"main"/'' "${strong}fleetConvergence.releaseBranch (different)";
    beside-out-path = inFacts "s/here/there/" "${strong}fleetConvergence.source.address (different)";
    user-key-changed =
      inFile "modules/home/users/ada/meta.nix" "s/key one/key three/"
        "${strong}users.ada.meta.steeringKeys (different)";
  };
  setElsewhere = {
    other-file-adds-signer = inOther ''s/{ }/{ signers = [ "key one" "key two" "key three" ]; }/'' "${strong}fleetConvergence.signers (different)";
    other-file-fails = inOther "s/{ }/nowhere/" "${strong}could not be compared (nix failed: error: undefined variable 'nowhere'); no file that usually holds them changed";
  };
  comesOrGoes = {
    signers-new-name = inFacts ''s/^}/  moreSigners = [ "key three" ];\n&/'' "${strong}fleetConvergence.moreSigners (new)";
    text-name-new = inFacts ''s/^  buildNeedsLeftOut.*/&\n  buildNeedsLeftOut."network.target" = "a reason";/'' ''${strong}fleetConvergence.buildNeedsLeftOut."network.target" (new)'';
    many-names =
      let
        names = map (n: "more${lib.fixedWidthNumber 2 n}") (lib.range 1 12);
      in
      inFacts "s/^}/${lib.concatMapStrings (name: "${name} = 1; ") names}&/" "${strong}${
        lib.concatMapStringsSep ", " (name: "fleetConvergence.${name} (new)") (lib.take 10 names)
      } and 2 more";
    signers-gone = inFacts "/signers/d" "${strong}fleetConvergence.signers (gone)";
  };
  changesKind = {
    data-to-function = inFacts ''s/"deploy"/_: &/'' "${strong}fleetConvergence.releaseBranch (was: string, is: function)";
    function-to-data = inFacts "s/_: null/null/" "${strong}fleetConvergence.judge (was: function, is: null)";
    text-to-function = inFacts ''s/"a reason"/_: &/'' ''${strong}fleetConvergence.buildNeedsLeftOut."postgresql.target" (was: string, is: function)'';
    true-to-one = inFacts "s/true/1/" "${strong}fleetConvergence.gated (was: bool, is: int)";
  };
  textOnly.text-changed = inFacts "s/a reason/another reason/" same;
  functionOnly.function-changed = inFacts "s/_: null/_: true/" same;
  withSecret.secret-and-text = inFacts "s/a reason/another reason/" "${strong}vars/\n${same}";
  # What a server accepts is computed there, and no value holds it.
  onServer.server-side-changed =
    inFile onServers "s/first/second/"
      "  ${onServers} changed; the keys, signers and hosts are the same, the rest of the change is for review";
  nothingToSay.readme-changed = inFile "README" "s/^/x/" "";
  failsToEvaluate = {
    inherit (setElsewhere) other-file-fails;
    evaluation-fails = inFacts "s/true/nowhere/" "${strong}could not be compared (nix failed: error: undefined variable 'nowhere'): ${facts}";
    build-to-evaluate = inFacts ''s/true/import (derivation { name = "x"; system = "x86_64-linux"; builder = "\/bin\/sh"; })/'' "${strong}could not be compared (nix failed: *";
  };
  keyCases =
    differs
    // setElsewhere
    // nothingToSay
    // comesOrGoes
    // changesKind
    // textOnly
    // functionOnly
    // withSecret
    // onServer
    // failsToEvaluate;
  # For programs of their own: one that stops a comparison after a second, and
  # one built without nix.
  hurried = [
    "COMPARE_SECONDS = 120"
    "COMPARE_SECONDS = 1"
  ];
  endless = inFacts "s/true/let f = n: if n == 0 then 0 else f (n - 1) + f (n - 1); in f 60/" "${strong}could not be compared (not done after 1 seconds): ${facts}";
  withoutNix = "${strong}could not be compared (nix did not start: No such file or directory): ${facts}";
  # name -> what the mutant replaces in the program, and the cases that must fail
  # against it.
  mutants = keysUnsaid: {
    texts-compared = {
      program = [
        ''TEXTS = {("fleetConvergence", "buildNeedsLeftOut")}''
        "TEXTS = set()"
      ];
      fails = lib.attrNames (textOnly // withSecret);
    };
    new-and-gone-unsaid = {
      program = [
        "return [f\"{shown} ({'new' if old is None else 'gone'})\"]"
        "return []"
      ];
      fails = lib.attrNames comesOrGoes;
    };
    kinds-unsaid = {
      program = [
        ''return [f"{shown} (was: {old[0]}, is: {new[0]})"]''
        "return []"
      ];
      fails = lib.attrNames changesKind;
    };
    sets-as-json = {
      program = [
        "[ type (map (name: [ name (typed value.\${name}) ]) (builtins.attrNames value)) ]"
        "[ type (let all = builtins.mapAttrs (_: typed) value; in if all ? outPath then [ [ \"outPath\" all.outPath ] ] else map (name: [ name all.\${name} ]) (builtins.attrNames all)) ]"
      ];
      fails = [ "beside-out-path" ];
    };
    server-side-unsaid = {
      program = [
        "    \"${onServers}\",\n"
        ""
      ];
      fails = lib.attrNames onServer;
    };
    equal-unsaid = {
      program = [
        "if files and not different:"
        "if False:"
      ];
      fails = lib.attrNames (textOnly // functionOnly // withSecret // onServer);
    };
    incomparable-as-equal = {
      program = [
        "    if process.returncode != 0:\n"
        "    if process.returncode != 0 and args[0] == \"nix\":\n        return \"[[], []]\"\n    if process.returncode != 0:\n"
      ];
      fails = lib.attrNames failsToEvaluate;
    };
    blobs-not-fetched = {
      program = [
        "    if missing:\n"
        "    if False:\n"
      ];
      fails = lib.attrNames (removeAttrs keyCases [ "build-to-evaluate" ]);
    };
    keys-unsaid = {
      program = keysUnsaid;
      fails = lib.attrNames (removeAttrs keyCases [ "readme-changed" ]);
    };
    compared-only-when-watched-file-changed = {
      program = [
        "    lines = []\n"
        "    lines = []\n    if not files:\n        return lines\n"
      ];
      fails = lib.attrNames setElsewhere;
    };
    said-when-nothing-changed = {
      program = [
        "if files and not different:"
        "if not different:"
      ];
      fails = [ "readme-changed" ];
    };
    names-beside-texts-unread = {
      program = [
        "    if old == new:\n        return []\n    shown ="
        "    if old == new or path in TEXTS:\n        return []\n    shown ="
      ];
      fails = [
        "text-name-new"
        "text-to-function"
      ];
    };
    names-uncut = {
      program = [
        "NAMES_SHOWN = 10"
        "NAMES_SHOWN = 99"
      ];
      fails = [ "many-names" ];
    };
  };
in
{
  perSystem =
    {
      pkgs,
      self',
      system,
      ...
    }:
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks.release-deploy-rehearsal-keys = {
        class = "medium";
        measured = false;
      };
      checks.release-deploy-rehearsal-keys =
        let
          rehearsal = config.flake.lib.releaseDeployRehearsal { inherit pkgs self'; };
          inherit (rehearsal) releaseDeploy;
        in
        pkgs.runCommand "release-deploy-rehearsal-keys" { inherit (rehearsal) nativeBuildInputs; } ''
          ${rehearsal.repositories}
          # keys.git: on c1, a flake whose package throws when it is evaluated,
          # and beside each other one landing for each case.
          cp -r origin.git keys.git
          git -C work checkout -qB flake "$c1"
          mkdir -p work/modules/lib work/modules/home/users/ada
          cat >work/flake.nix <<'EOF'
          {
            outputs = _: {
              lib.fleetConvergence = import ./${facts} // import ./modules/other.nix;
              users.ada.meta = import ./modules/home/users/ada/meta.nix;
            };
          }
          EOF
          mkdir -p work/${dirOf onServers}
          echo '"first"' >work/${onServers}
          cat >work/${facts} <<'EOF'
          {
            signers = [ "key one" "key two" ];
            enrolled = [ "pyrite" ];
            releaseBranch = "deploy";
            gated = true;
            judge = _: null;
            source = { outPath = "/"; address = "here"; };
            buildNeedsLeftOut."postgresql.target" = "a reason";
            package = { type = "derivation"; drvPath = throw "evaluated"; };
          }
          EOF
          echo '{ }' >work/modules/other.nix
          echo '{ steeringKeys = [ "key one" ]; }' >work/modules/home/users/ada/meta.nix
          git -C work add -A
          git -C work commit -qm "feat: flake"
          k0=$(git -C work rev-parse HEAD)
          git -C work push -qf "file://$TMPDIR/keys.git" flake:main
          rk=$(commit keys.git "$k0" "$k0" steering "$r1" "$k0")
          pk=$(commit keys.git "$k0" "$k0" none "$p1" "$k0")
          # landing CASE FILE SCRIPT: a commit on k0 that edits FILE, and its
          # proposal, kept as the branches main-CASE and proposed-CASE.
          landing() {
            local new
            git -C work checkout -qB landing "$k0"
            sed -i "$3" "work/$2"
            if [ "$1" = secret-and-text ]; then
              mkdir -p work/vars
              echo x >work/vars/key
            fi
            ! git -C work diff --quiet || { echo "$1 changes nothing"; exit 1; }
            git -C work add -A
            git -C work commit -qm "feat: $1"
            new=$(git -C work rev-parse HEAD)
            git -C work push -q "file://$TMPDIR/keys.git" "landing:main-$1"
            git -C keys.git update-ref "refs/heads/proposed-$1" "$(commit keys.git "$new" "$new" none "$pk" "$new")"
          }
          ${lib.concatStrings (
            lib.mapAttrsToList (name: case: ''
              landing ${name} ${case.file} ${lib.escapeShellArg case.script}
            '') (keyCases // { inherit endless; })
          )}

          ${rehearsal.programRun}
          # about_keys CASE LINES: what the release of main-CASE says of keys.
          about_keys() {
            case=$1
            git -C "$dir/origin.git" update-ref refs/heads/main "refs/heads/main-$1"
            state "$(git -C "$dir/origin.git" rev-parse "refs/heads/proposed-$1")" "$rk"
            run "no\n"
            local lines want=$2
            lines=$(sed -n '/^    [0-9a-f]* [0-9-]* feat: /,/^  TO /{//!p}' <<<"$said")
            if [[ $want = *"*" ]]; then lines=''${lines:0:''${#want}-1}'*'; fi
            if [ "$lines" != "$want" ] || [[ $said != *"  TO pyrite"* ]]; then fail "$case" "$said"; fi
          }
          cases() {
            ${lib.concatStrings (
              lib.mapAttrsToList (name: case: ''
                about_keys ${name} ${lib.escapeShellArg case.says}
              '') keyCases
            )}
          }

          against real ${lib.getExe (releaseDeploy "real" { })} keys.git
          [ ! -s run/real/failed ] || exit 1
          (
            cases() { about_keys endless ${lib.escapeShellArg endless.says}; }
            against hurried ${lib.getExe (releaseDeploy "hurried" { program = hurried; })} keys.git
            cases() { about_keys text-changed ${lib.escapeShellArg withoutNix}; }
            against without-nix ${
              lib.getExe (releaseDeploy "without-nix" { nixVersions.nix_2_35 = pkgs.emptyDirectory; })
            } keys.git
          )
          [ ! -s run/hurried/failed ] && [ ! -s run/without-nix/failed ] || exit 1
          ${rehearsal.mutantsFail "keys.git" (mutants rehearsal.keysUnsaid)}
          touch $out
        '';
    };
}
