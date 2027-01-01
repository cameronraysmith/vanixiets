# fleet-records-run DIR STAMP PROGRAM ARGUMENT...: one run of PROGRAM, which
# appends to DIR/<table>.jsonl. fleet-records.service runs it.
{
  lib,
  writeShellApplication,
  runCommand,
  coreutils,
  findutils,
}:
let
  # No program writes before the run, so a full file is moved here. The receiver
  # reads both names and knows a moved file by its beginning, so it reads the
  # rest of it and nothing twice.
  #
  # A failed run stands only in the journal, because the store restarts with
  # some deploys and a failed unit makes a deploy unhealthy. FleetRecordsStale reads
  # the age of STAMP, the last success, and also sees a timer that never runs.
  text = ''
    dir=$1 stamp=$2
    shift 2
    find "$dir" -maxdepth 1 -name '*.jsonl' -size +1024k -exec mv -f {} {}.1 \;
    if "$@"; then
      touch "$stamp"
    else
      echo "fleet-records-run: this run failed with status $?" >&2
    fi
  '';

  build =
    text:
    writeShellApplication {
      name = "fleet-records-run";
      runtimeInputs = [
        coreutils
        findutils
      ];
      inherit text;
      meta = {
        description = "Run fleet-records, moving full record files and stamping a success";
        license = lib.licenses.asl20;
        platforms = lib.platforms.unix;
      };
    };

  # Each mutant breaks one rule of the script and must fail a case.
  mutants = {
    sizeIgnored = {
      from = "-size +1024k ";
      to = "";
    };
    neverMoved = {
      from = "-size +1024k ";
      to = "-size +1024M ";
    };
    failureFailsTheUnit = {
      from = "with status $?\" >&2\n";
      to = "with status $?\" >&2\nexit 1\n";
    };
    failureStamped = {
      from = "else\n";
      to = "else touch \"$stamp\"\n";
    };
    successUnrecorded = {
      from = ''touch "$stamp"'';
      to = '': "$stamp"'';
    };
  };
  mutant =
    name:
    { from, to }:
    assert lib.assertMsg (lib.hasInfix from text)
      "fleet-records-run mutant ${name}: the text it replaces no longer occurs in the script";
    lib.getExe (build (builtins.replaceStrings [ from ] [ to ] text));
in
build text
// {
  passthru.tests.unit = runCommand "fleet-records-run-unit" { } ''
    # cases RUN: 0 when RUN passes every case.
    cases() {
      local run=$1 dir stamp
      dir=$(mktemp -d) stamp=$(mktemp -u)
      fail() { echo "  $1"; return 1; }
      head -c 1048577 /dev/zero >"$dir/episode.jsonl"
      echo small >"$dir/look.jsonl"
      touch -d "2 hours ago" "$stamp"
      "$run" "$dir" "$stamp" false || { fail "a failed run failed the unit"; return 1; }
      [ -n "$(find "$stamp" -mmin +60)" ] || { fail "a failed run was stamped as a success"; return 1; }
      [ -e "$dir/episode.jsonl.1" ] && [ ! -e "$dir/episode.jsonl" ] || { fail "a full file was not moved"; return 1; }
      [ "$(cat "$dir/look.jsonl")" = small ] || { fail "a small file was moved"; return 1; }
      "$run" "$dir" "$stamp" cp /dev/null "$dir/episode.jsonl"
      [ -e "$dir/episode.jsonl" ] || { fail "the program did not run with its arguments"; return 1; }
      [ -z "$(find "$stamp" -mmin +60)" ] || { fail "a success was not stamped"; return 1; }
    }
    cases ${lib.getExe (build text)}
    ${lib.concatStrings (
      lib.mapAttrsToList (name: change: ''
        if cases ${mutant name change}; then
          echo "mutant ${name} passed every case"
          exit 1
        fi
        echo "mutant ${name} rejected"
      '') mutants
    )}
    touch "$out"
  '';
}
