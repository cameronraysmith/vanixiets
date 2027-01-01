{
  lib,
  writeShellApplication,
  writeText,
  runCommand,
  python3,
  git,
  vanixiets-root,
  nix,
  openssl,
  gh,
  sops,
  age,
  inputs,
}:
let
  python = python3.withPackages (p: [ p.pyyaml ]);
  source = builtins.readFile ./report.py;
  mutant =
    name: from: to:
    assert lib.assertMsg (lib.hasInfix from source)
      "secret-rotation-report mutant ${name}: the text it replaces no longer occurs in report.py";
    writeText "report-mutant-${name}.py" (builtins.replaceStrings [ from ] [ to ] source);
  # Each mutant breaks one rule of the report, and the named test must fail on
  # an assertion against it.
  mutants = {
    interval-boundary = {
      program =
        mutant "interval-boundary" "if due is not None and due <= as_of:"
          "if due is not None and due < as_of:";
      test = "Sections.test_a_value_is_due_on_the_last_day_of_its_interval";
    };
    bare-rotate-counts = {
      program =
        mutant "bare-rotate-counts" "    shared = set(newer[\"values\"]) & set(older[\"values\"])\n"
          "    if newer[\"recipients\"] == older[\"recipients\"]:\n        return False\n    shared = set(newer[\"values\"]) & set(older[\"values\"])\n";
      test = "Dates.test_a_bare_rotate_across_a_multi_value_file_keeps_the_date";
    };
    uncertainty-dropped = {
      program =
        mutant "uncertainty-dropped"
          "\"uncertain\": UNCERTAIN if changed_before and len(current[\"values\"]) == 1 else None,"
          "\"uncertain\": None,";
      test = "Dates.test_a_changed_single_value_is_marked_as_not_distinguishable";
    };
    removal-unnamed = {
      program =
        mutant "removal-unnamed" "name = f\"{name or recipient} [left in {where}]\""
          "name = name or recipient";
      test = "Dates.test_a_removed_reader_makes_a_value_due_unless_destroyed";
    };
    removal-dated-by-the-run = {
      program =
        mutant "removal-dated-by-the-run"
          "return \"due\", \"now\", [\"readable by a reader that was removed since\"]"
          "return \"due\", as_of, [\"readable by a reader that was removed since\"]";
      test = "Dates.test_a_removed_reader_makes_a_value_due_unless_destroyed";
    };
    expiry-lead-ignored = {
      program =
        mutant "expiry-lead-ignored" "by_expiry = parse_date(expires) - datetime.timedelta(days=lead)"
          "by_expiry = parse_date(expires)";
      test = "Sections.test_a_certificate_is_due_its_lead_before_it_expires";
    };
    fixture-classified = {
      program =
        mutant "fixture-classified"
          "    if cls.get(\"neverReplaced\"):\n        return \"never\", None, []\n"
          "";
      test = "Sections.test_a_fixture_is_never_due_even_with_a_removed_reader";
    };
    unrecorded-procedure-silent = {
      program =
        mutant "unrecorded-procedure-silent"
          "problems.append((\"procedure\", entry_id, f\"How is {entry_id} replaced?\"))"
          "pass";
      test = "Sections.test_an_unrecorded_procedure_is_a_question_not_a_step";
    };
    relogin-without-steps = {
      program = mutant "relogin-without-steps" "elif procedure == \"relogin\":" "elif False:";
      test = "Steps.test_a_relogin_revokes_at_its_place_then_signs_in_again";
    };
    device-bound-grant-told-to-revoke = {
      program =
        mutant "device-bound-grant-told-to-revoke"
          "elif procedure == \"relogin\" and row[\"class\"] == \"device-bound-grant\":"
          "elif False:";
      test = "Steps.test_a_device_bound_grant_only_signs_in_again";
    };
    relogin-gets-issuer-expiry = {
      program = mutant "relogin-gets-issuer-expiry" "and procedure != \"relogin\"" "and True";
      test = "Steps.test_a_relogin_forge_token_gets_no_issuer_expiry";
    };
    issuer-expiry-dropped = {
      program = mutant "issuer-expiry-dropped" "and procedure != \"relogin\"" "and False";
      test = "Steps.test_another_forge_token_gets_the_issuer_expiry";
    };
    issuer-end-ignored = {
      program = mutant "issuer-end-ignored" "if by_end <= as_of:" "if False:";
      test = "Sections.test_a_value_is_due_on_the_day_its_issuer_ends_it";
    };
    data-only-compared = {
      program =
        mutant "data-only-compared" "values[\"/\".join(prefix)] = node"
          "values[\"/\".join(prefix)] = re.search(r\"data:([^,]*)\", node).group(1)";
      test = "Sections.test_a_renewal_that_left_a_short_values_data_unchanged_is_still_a_renewal";
    };
    renewal-not-skipped = {
      program = mutant "renewal-not-skipped" "if renewal(newer, doc):" "if False:";
      test = "Dates.test_a_data_key_renewal_with_new_readers_keeps_the_date";
    };
    rename-not-followed = {
      program = mutant "rename-not-followed" "\"log\", \"--follow\"," "\"log\",";
      test = "Dates.test_a_rename_keeps_the_date";
    };
    unchanged-ciphertext-ends-the-walk = {
      program = mutant "unchanged-ciphertext-ends-the-walk" "if theirs == cipher:" "if False:";
      test = "Dates.test_updatekeys_keeps_the_date";
    };
    other-values-count = {
      program = mutant "other-values-count" "theirs = leaves_under(doc, leaf)" "theirs = doc[\"values\"]";
      test = "Dates.test_deleting_a_key_leaves_the_others";
    };
    names-only-compared = {
      program = mutant "names-only-compared" "if theirs == cipher:" "if theirs.keys() == cipher.keys():";
      test = "Dates.test_a_new_value_takes_a_new_date";
    };
    destroyed-ignored = {
      program =
        mutant "destroyed-ignored" "removed = sorted(set(value.get(\"removed\", ())) - set(destroyed))"
          "removed = sorted(set(value.get(\"removed\", ())))";
      test = "Dates.test_a_removed_reader_makes_a_value_due_unless_destroyed";
    };
    mirrors-not-pulled = {
      program =
        mutant "mirrors-not-pulled" "for other in row[\"mirrors\"] + derived:"
          "for other in derived:";
      test = "Batches.test_a_copy_joins_the_batch_of_its_value";
    };
    dependents-not-pulled = {
      program =
        mutant "dependents-not-pulled" "for other in row[\"mirrors\"] + derived:"
          "for other in row[\"mirrors\"]:";
      test = "Batches.test_a_certificate_authority_comes_before_its_certificates";
    };
    overlap-ignored = {
      program =
        mutant "overlap-ignored" "(not r[\"overlap\"], dependency_rank(r),"
          "(dependency_rank(r),";
      test = "Batches.test_overlapping_values_come_first";
    };
    dependency-ignored = {
      program =
        mutant "dependency-ignored" "(not r[\"overlap\"], dependency_rank(r), r[\"pulledBy\"]"
          "(not r[\"overlap\"], r[\"pulledBy\"]";
      test = "Batches.test_a_due_certificate_authority_precedes_a_certificate_due_sooner";
    };
    batch-per-value = {
      program =
        mutant "batch-per-value" "key = (row[\"place\"] or \"unrecorded\", hosts)"
          "key = (row[\"place\"] or \"unrecorded\", hosts, row[\"id\"])";
      test = "Batches.test_two_generators_on_one_host_share_a_batch_and_one_update";
    };
    custody-not-transitive = {
      program = mutant "custody-not-transitive" "frontier.append(unlocked)" "pass";
      test = "Custody.test_a_stolen_key_opens_what_the_keys_it_unlocks_read";
    };
    custody-of-every-key = {
      program =
        mutant "custody-of-every-key" "if not set(key[\"custody\"]) & {\"file\", \"password-manager\"}:"
          "if False:";
      test = "Custody.test_a_stolen_key_opens_what_the_keys_it_unlocks_read";
    };
    sealed-row-unexplained = {
      program = mutant "sealed-row-unexplained" "if any(r[\"sealed\"] for r in live):" "if False:";
      test = "Grants.test_a_sealed_row_stays_unknown_with_its_reason";
    };
    disabled-grant-unread = {
      program = mutant "disabled-grant-unread" "if latest.get(\"disabledCause\"):" "if False:";
      test = "Grants.test_a_grant_omp_disabled_last_is_due_with_its_cause";
    };
    declared-reencryption-not-skipped = {
      program =
        mutant "declared-reencryption-not-skipped"
          "if retired is not None and reencrypted(newer, doc, retired, typer):"
          "if False:";
      test = "Batch.test_a_listed_reencryption_is_no_rotation_and_exempts_its_removed_readers";
    };
    unlisted-reencryption-skipped = {
      program =
        mutant "unlisted-reencryption-skipped" "retired = declared.get(newer_sha)"
          "retired = declared.get(newer_sha, {\"x25519\", \"x25519-from-ssh\"})";
      test = "Batch.test_an_unlisted_reencryption_is_a_rotation_and_its_removed_readers_make_the_value_due";
    };
    rotation-readers-dropped = {
      program =
        mutant "rotation-readers-dropped"
          "before = 1 if changed_before and len(current[\"values\"]) == 1 and not recorded else 0"
          "before = 0";
      test = "Batch.test_an_unlisted_reencryption_is_a_rotation_and_its_removed_readers_make_the_value_due";
    };
    any-public-half-taken-as-replacement = {
      program =
        mutant "any-public-half-taken-as-replacement"
          "recorded = replaced_in is not None and sha == replaced_in"
          "recorded = replaced_in is not None";
      test = "Batch.test_a_reencrypted_key_pair_with_a_classical_reader_left_stays_due_through_the_removed_one";
    };
    recorded-replacement-ignored = {
      program =
        mutant "recorded-replacement-ignored" "recorded = replaced_in is not None and sha == replaced_in"
          "recorded = False";
      test = "Batch.test_a_replacement_recorded_by_its_public_half_is_not_due_through_the_old_readers";
    };
    retired-reader-left-ignored = {
      program =
        mutant "retired-reader-left-ignored"
          " and not any(typer(r) in retired for r in newer[\"recipients\"])"
          "";
      test = "Batch.test_a_listed_commit_leaving_a_classical_reader_is_a_rotation";
    };
    exemption-outside-listed = {
      program =
        mutant "exemption-outside-listed" "if left in passed and typer(recipient) in passed[left]:"
          "if typer(recipient) in {\"x25519\", \"x25519-from-ssh\"}:";
      test = "Batch.test_a_reader_removed_outside_a_listed_reencryption_keeps_the_value_due";
    };
    split-reencryption-unwarned = {
      program =
        mutant "split-reencryption-unwarned"
          "if only_removed and second[\"recipients\"] == first[\"recipients\"] and every_value_changed(second, first):"
          "if False:";
      test = "Batch.test_updatekeys_and_rotate_in_two_commits_are_warned_of";
    };
    held-over-all-history = {
      program =
        mutant "held-over-all-history" "holding = states[: earliest + 1 + before]"
          "holding = states";
      test = "Batch.test_a_value_replaced_after_a_listed_reencryption_is_replaced";
    };
    still-classical-unclassified = {
      program =
        mutant "still-classical-unclassified"
          "        if retired & set(row[\"readerTypes\"]):\n            return \"still-classical\"\n"
          "";
      test = "Batch.test_a_mixed_file_is_still_classical";
    };
    destroyed-clears-exposure = {
      program =
        mutant "destroyed-clears-exposure" "\"heldTypes\": types_of(registry, value.get(\"held\", ())),"
          "\"heldTypes\": types_of(registry, set(value.get(\"held\", ())) - set(destroyed)),";
      test = "Batch.test_a_value_a_destroyed_reader_held_is_not_replaced";
    };
  };
  testInputs = [
    python
    git
    sops
    age
    openssl
  ];
in
(writeShellApplication {
  name = "secret-rotation-report";
  runtimeInputs = [
    python
    git
    vanixiets-root
    nix
    openssl
    gh
  ];
  runtimeEnv.FLEET_DOMAIN = inputs.self.lib.fleet.domain;
  text = ''
    report=${./report.py}
    for arg in "$@"; do
      case "$arg" in
        --registry | --registry=*) exec python3 "$report" "$@" ;;
      esac
    done
    top=$(vanixiets-root)
    registry=$(mktemp)
    trap 'rm -f "$registry"' EXIT
    nix --extra-experimental-features 'nix-command flakes' eval --json "$top#secretRotation" >"$registry"
    python3 "$report" --registry "$registry" --tree "$top" "$@"
  '';
  meta = {
    description = "Report which managed secrets are due for rotation, which questions about them are open, and why";
    license = lib.licenses.asl20;
    mainProgram = "secret-rotation-report";
    platforms = lib.platforms.unix;
  };
}).overrideAttrs
  (old: {
    passthru = (old.passthru or { }) // {
      tests.unit =
        runCommand "secret-rotation-report-unit"
          {
            nativeBuildInputs = testInputs;
            src = lib.fileset.toSource {
              root = ./.;
              fileset = lib.fileset.unions [
                ./report.py
                ./test_report.py
              ];
            };
          }
          ''
            export HOME=$TMPDIR
            cp -r $src tests
            chmod -R u+w tests
            python3 tests/test_report.py
            ${lib.concatMapStrings (
              { name, value }:
              ''
                rm -rf mutant
                cp -r tests mutant
                cp ${value.program} mutant/report.py
                if python3 mutant/test_report.py ${value.test} > mutant.log 2>&1; then
                  echo "mutant ${name}: ${value.test} passed against it"
                  exit 1
                fi
                if ! grep -q '^FAIL: ${lib.last (lib.splitString "." value.test)} ' mutant.log; then
                  cat mutant.log
                  echo "mutant ${name}: ${value.test} did not fail on an assertion"
                  exit 1
                fi
                echo "mutant ${name}: ${value.test} fails"
              ''
            ) (lib.attrsToList mutants)}
            touch $out
          '';
    };
  })
