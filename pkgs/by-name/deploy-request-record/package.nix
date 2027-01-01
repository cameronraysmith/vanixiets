# deploy-request-record: copies the ended deploys of the fleet deployer's
# request record, without who asked and why, into a file that the collector
# ships to the telemetry store. deploy-request-record.service runs it
# (modules/nixos/deploy-request-record.nix).
{
  lib,
  writers,
  runCommand,
  python3,
}:
let
  source = builtins.readFile ./deploy_request_record.py;

  # Each mutant breaks one rule, and the named test must fail on an assertion
  # against it.
  mutants = {
    everything-leaves = {
      from = "return {name: fields[name] for name in COLUMNS if name in fields}";
      to = "return request | fields";
      test = "test_only_the_columns_leave";
    };
    offset-forgotten = {
      from = "offset, before = read_state(args.state)";
      to = "offset, before = 0, read_state(args.state)[1]";
      test = "test_a_line_is_written_once";
    };
    releases-too = {
      from = ''if verb == "release" or request.get("machine") is None:'';
      to = ''if request.get("machine") is None:'';
      test = "test_only_deploys_of_a_machine";
    };
    commit-unread = {
      from = "fields[name] = matching(form, request[name])";
      to = "fields[name] = request[name]";
      test = "test_a_line_without_the_form_is_counted_and_fails_one_run";
    };
    uncounted = {
      from = "malformed += 1";
      to = "pass";
      test = "test_a_line_without_the_form_is_counted_and_fails_one_run";
    };
    half-a-line = {
      from = ''new = new[:new.rfind(b"\n") + 1]'';
      to = "pass";
      test = "test_a_line_that_is_still_being_written_waits";
    };
    shorter-file-unread = {
      from = "                    offset = 0\n";
      to = "                    pass\n";
      test = "test_a_file_that_began_anew_is_read_from_its_start";
    };
    cut-line-spoils-the-next = {
      from = ''lines = "\n" + lines'';
      to = "pass";
      test = "test_a_cut_line_spoils_no_other";
    };
  };
  mutant =
    name:
    { from, to, ... }:
    assert lib.assertMsg (lib.hasInfix from source)
      "deploy-request-record mutant ${name}: the text it replaces no longer occurs in deploy_request_record.py";
    builtins.toFile "deploy-request-record-mutant-${name}.py" (
      builtins.replaceStrings [ from ] [ to ] source
    );
in
writers.writePython3Bin "deploy-request-record" { flakeIgnore = [ "E501" ]; } source
// {
  passthru.tests.unit =
    runCommand "deploy-request-record-unit" { nativeBuildInputs = [ python3 ]; }
      ''
        mkdir tests
        cp ${./deploy_request_record.py} tests/deploy_request_record.py
        cp ${./test_deploy_request_record.py} tests/test_deploy_request_record.py
        python3 tests/test_deploy_request_record.py
        ${lib.concatMapStrings (
          { name, value }:
          ''
            rm -rf mutant
            mkdir mutant
            cp tests/test_deploy_request_record.py mutant/
            cp ${mutant name value} mutant/deploy_request_record.py
            if python3 mutant/test_deploy_request_record.py Record.${value.test} > mutant.log 2>&1; then
              echo "mutant ${name}: ${value.test} passed against it"
              exit 1
            fi
            if ! grep -q '^FAIL: ${value.test} ' mutant.log; then
              cat mutant.log
              echo "mutant ${name}: ${value.test} did not fail on an assertion"
              exit 1
            fi
            echo "mutant ${name}: ${value.test} fails"
          ''
        ) (lib.attrsToList mutants)}
        touch $out
      '';
  meta = {
    description = "Copy the fleet deployer's ended deploys into a record for the telemetry store";
    license = lib.licenses.asl20;
    mainProgram = "deploy-request-record";
    platforms = lib.platforms.unix;
  };
}
