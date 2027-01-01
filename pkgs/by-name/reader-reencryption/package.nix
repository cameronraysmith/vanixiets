# The programs that replace the readers of the repository's sops files.
# apply-public-halves writes new public halves where the tree names their
# keys and plans every file's readers. reencrypt-all carries the plan out,
# one `sops rotate` per file. compare-reencrypted opens every file with a
# reader that stays and compares it with its version at the parent commit.
# replace-keys-and-reencrypt makes the keys the repository stores and runs
# those three in order; unset-leaf removes one leaf from several files.
# Each program's header says what it refuses.
{
  lib,
  stdenv,
  writeShellApplication,
  writeText,
  symlinkJoin,
  runCommand,
  python3,
  sops,
  age,
  gitMinimal,
}:
let
  python = python3.withPackages (p: [ p.pyyaml ]);
  programs = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [
      ./apply_public_halves.py
      ./reencrypt_all.py
      ./compare_reencrypted.py
      ./replace_keys_and_reencrypt.py
      ./unset_leaf.py
      ./plan.json
    ];
  };

  mutant =
    file: name: from: to:
    let
      source = builtins.readFile (./. + "/${file}");
    in
    assert lib.assertMsg (lib.hasInfix from source)
      "reader-reencryption mutant ${name}: the text it replaces no longer occurs in ${file}";
    {
      inherit file;
      program = writeText "${name}.py" (builtins.replaceStrings [ from ] [ to ] source);
    };
  # Each mutant drops one rule of a program, and the named test must fail on
  # an assertion against it.
  mutants = {
    apply-public-halves =
      lib.mapAttrs
        (
          name: m:
          mutant "apply_public_halves.py" name m.from m.to
          // {
            test = "Apply.${m.test}";
          }
        )
        {
          unfinished-step-unnamed = {
            from = "    if unfinished:\n";
            to = "    if False:\n";
            test = "test_a_step_that_stopped_is_refused";
          };
          stray-file-accepted = {
            from = "    if stray:\n";
            to = "    if False:\n";
            test = "test_a_directory_that_is_not_the_procedures_is_refused";
          };
          private-key-unnoticed = {
            from = "    if \"AGE-SECRET-KEY\" in text or \"AGE-PLUGIN\" in text:\n";
            to = "    if False:\n";
            test = "test_a_private_key_in_place_of_a_public_half_is_refused";
          };
          classical-half-accepted = {
            from = "    if not found[0].startswith(\"age1pq1\") or len(found[0]) < 1000:\n";
            to = "    if False:\n";
            test = "test_a_classical_public_half_is_refused";
          };
          stored-readers-unchecked = {
            from = "        if len(have) != len(set(have)) or set(have) != want:\n";
            to = "        if False:\n";
            test = "test_a_public_half_whose_private_half_was_not_stored_is_refused";
          };
          stored-age-unchecked = {
            from = "        if stored.stat().st_mtime_ns < public.stat().st_mtime_ns:\n";
            to = "        if False:\n";
            test = "test_a_public_half_newer_than_the_stored_private_half_is_refused";
          };
          other-recipient-overlooked = {
            from = "        if len(old_hits) != 1 or new_hits:\n";
            to = "        if False:\n";
            test = "test_a_place_that_holds_another_recipient_is_refused";
          };
          second-run-refused = {
            from = "        if len(new_hits) == 1 and not old_hits:\n            return\n";
            to = "";
            test = "test_a_second_run_changes_nothing";
          };
          gain-not-limited-to-its-file = {
            from = "            add |= set(limited.get((file, old), successor.get(old, [])))\n";
            to = "            add |= set(successor.get(old, []))\n";
            test = "test_public_halves_reach_every_place_and_the_table_plans_every_file";
          };
          classical-reader-kept = {
            from = "        if classical:\n";
            to = "        if False:\n";
            test = "test_a_file_that_would_keep_a_classical_reader_is_refused";
          };
          stored-file-unchecked = {
            from = "        if not stored.is_file():\n";
            to = "        if False:\n";
            test = "test_a_stored_private_half_that_is_absent_is_refused";
          };
          same-half-accepted = {
            from = "    if twice:\n";
            to = "    if False:\n";
            test = "test_two_keys_with_the_same_public_half_are_refused";
          };
          second-recipient-ignored = {
            from = "    if len(found) != 1:\n";
            to = "    if False:\n";
            test = "test_a_file_that_names_two_recipients_is_refused";
          };
          twin-anchor-accepted = {
            from = "        if len(holders) > 1:\n";
            to = "        if False:\n";
            test = "test_one_recipient_under_two_anchors_is_refused";
          };
          gain-without-its-file-accepted = {
            from = "        if row is None:\n";
            to = "        if False:\n";
            test = "test_a_gain_whose_file_cannot_take_it_is_refused";
          };
          gain-not-required = {
            from = "        if old not in row[1] and not set(limited[(file, old)]) <= row[3]:\n";
            to = "        if False:\n";
            test = "test_a_gain_whose_file_cannot_take_it_is_refused";
          };
          leftover-scratch-ignored = {
            from = "    if left:\n";
            to = "    if False:\n";
            test = "test_a_scratch_file_left_by_an_interrupted_run_is_refused";
          };
        };
    reencrypt-all =
      lib.mapAttrs
        (
          name: m:
          mutant "reencrypt_all.py" name m.from m.to
          // {
            test = "Reencrypt.${m.test}";
          }
        )
        {
          done-file-rotated-again = {
            from = "    if current == expected:\n        return \"done\"\n";
            to = "";
            test = "test_a_stopped_run_is_resumed_without_rotating_a_file_twice";
          };
          absent-reader-ignored = {
            from = "    if absent:\n";
            to = "    if False:\n";
            test = "test_a_reader_to_remove_that_the_file_lacks_stops_the_run";
          };
          present-reader-added = {
            from = "    adding = add - current\n";
            to = "    adding = add\n";
            test = "test_a_reader_the_file_already_has_is_not_added_twice";
          };
          readers-not-read-back = {
            from = "        if len(after) != len(set(after)) or set(after) != expected:\n";
            to = "        if False:\n";
            test = "test_readers_other_than_the_expected_ones_after_the_call_stop_the_run";
          };
          data-part-compared = {
            from = "        if b.group(0) == a.group(0):\n";
            to = "        if b.group(1) == a.group(1):\n";
            test = "test_ciphertexts_are_compared_as_whole_strings";
          };
          kept-data-key-accepted = {
            from = "            same += 1\n";
            to = "            pass\n";
            test = "test_a_rotation_that_keeps_the_data_key_is_refused";
          };
          changed-value-accepted = {
            from = "            moved += 1\n";
            to = "            pass\n";
            test = "test_a_changed_value_is_refused_without_decrypting_the_copy";
          };
          decrypted-contents-not-compared = {
            from = "        elif replain.stdout != plain.stdout:\n";
            to = "        elif False:\n";
            test = "test_a_reader_that_stays_compares_the_decrypted_contents";
          };
          leftover-copy-ignored = {
            from = "    if left:\n";
            to = "    if False:\n";
            test = "test_a_scratch_copy_left_by_an_interrupted_run_stops_the_next_one";
          };
          copy-not-flushed = {
            from = "        os.fsync(handle.fileno())\n";
            to = "        pass\n";
            test = "test_the_copy_reaches_the_disk_before_it_replaces_the_file";
          };
          table-path-unchecked = {
            from = "        if not file or Path(file).is_absolute() or \"..\" in parts:\n";
            to = "        if False:\n";
            test = "test_a_table_that_cannot_be_followed_is_refused_before_any_file_is_touched";
          };
          table-repeat-unchecked = {
            from = "        if file in seen:\n";
            to = "        if False:\n";
            test = "test_a_table_that_cannot_be_followed_is_refused_before_any_file_is_touched";
          };
        };
    compare-reencrypted =
      lib.mapAttrs
        (
          name: m:
          mutant "compare_reencrypted.py" name m.from m.to
          // {
            test = "Compare.${m.test}";
          }
        )
        {
          difference-accepted = {
            from = "            elif now.stdout != then.stdout:\n";
            to = "            elif False:\n";
            test = "test_a_changed_unencrypted_value_is_reported_by_file_name_only";
          };
          unopened-file-accepted = {
            from = "                unopened.append(file)\n";
            to = "                pass\n";
            test = "test_a_file_the_staying_reader_does_not_open_is_reported";
          };
          unopened-parent-accepted = {
            from = "                parent_unopened.append(file)\n";
            to = "                pass\n";
            test = "test_a_parent_version_the_other_identity_does_not_open_is_reported";
          };
          staying-reader-not-required = {
            from = "        if strangers:\n";
            to = "        if False:\n";
            test = "test_an_identity_that_is_not_a_reader_that_stays_is_refused";
          };
        };
    replace-keys-and-reencrypt =
      lib.mapAttrs
        (
          name: m:
          mutant "replace_keys_and_reencrypt.py" name m.from m.to
          // {
            test = "Replace.${m.test}";
            onlyDarwin = m.onlyDarwin or false;
          }
        )
        {
          terminal-not-required = {
            from = "    if not (os.isatty(0) and os.isatty(2)):\n";
            to = "    if False:\n";
            test = "test_a_run_without_a_terminal_is_refused";
          };
          stray-file-accepted = {
            from = "    if stray:\n";
            to = "    if False:\n";
            test = "test_a_file_of_another_kind_among_the_public_halves_is_refused";
          };
          unfinished-key-accepted = {
            from = "    if unfinished:\n";
            to = "    if False:\n";
            test = "test_a_key_made_elsewhere_that_was_never_stored_is_refused";
          };
          missing-half-accepted = {
            from = "    if missing:\n";
            to = "    if False:\n";
            test = "test_a_key_made_elsewhere_without_its_public_half_is_refused";
          };
          shared-directory-accepted = {
            from = "        if owner.st_uid != os.getuid() or owner.st_mode & 0o022:\n";
            to = "        if False:\n";
            test = "test_public_halves_another_account_can_write_are_refused";
          };
          missing-directory-accepted = {
            from = "        if not folder.is_dir():\n";
            to = "        if False:\n";
            test = "test_a_missing_directory_names_the_command_that_makes_it";
          };
          directory-left-open = {
            from = "        os.chmod(folder, 0o700)\n";
            to = "        pass\n";
            test = "test_make_directory_makes_the_directories_for_this_account_alone";
          };
          # Time Machine is macOS's: on Linux the program asks nothing of it
          # and the test is skipped.
          backup-exclusion-unchecked = {
            from = "            if folder.is_dir() and not excluded_from_backup(folder):\n";
            to = "            if False:\n";
            test = "test_a_directory_time_machine_would_copy_is_refused";
            onlyDarwin = true;
          };
          leftover-ignored = {
            from = "    if left:\n";
            to = "    if False:\n";
            test = "test_a_scratch_file_left_in_the_tree_is_refused";
          };
          parent-unchecked = {
            from = "                parent.replace(file, what, form, current, f\"unmade-{key['name']}\")\n";
            to = "                pass\n";
            test = "test_a_commit_that_is_not_the_prepared_change_is_refused";
          };
          leaf-kept = {
            from = "    if held:\n";
            to = "    if False:\n";
            test = "test_a_leaf_that_was_to_be_gone_is_refused";
          };
          foreign-change-accepted = {
            from = "    if foreign:\n";
            to = "    if False:\n";
            test = "test_a_change_of_another_kind_in_the_working_copy_is_refused";
          };
          expected-commit-unchecked = {
            from = "    if not commit.startswith(run.expect):\n";
            to = "    if False:\n";
            test = "test_a_commit_other_than_the_expected_one_is_refused";
          };
          expected-commit-optional = {
            from = "        or not re.fullmatch(r\"[0-9a-f]{12,40}\", expect)\n";
            to = "";
            test = "test_a_run_told_no_commit_to_expect_is_a_usage_error";
          };
          private-scratch-ignored = {
            from = "    return sorted(str(p) for p in run.private.glob(\".*\") if p.is_file() and SCRATCH.search(p.name))\n";
            to = "    return []\n";
            test = "test_a_scratch_file_among_the_private_halves_is_refused";
          };
          only-the-first-key-file-opened = {
            from = "                f\"{said(opened)}. Run this under with-operator-key\"\n            )\n";
            to = "                f\"{said(opened)}. Run this under with-operator-key\"\n            )\n        return\n";
            test = "test_an_identity_that_opens_only_the_first_stored_key_is_refused";
          };
          lost-private-half-unnoticed = {
            from = "    if not (file and file.exists()):\n";
            to = "    if False:\n";
            test = "test_a_key_kept_outside_whose_private_file_is_gone_stops_the_run";
          };
          private-halves-unmentioned = {
            from = "    for note in still_private(run) + leftover_identity_folders():\n";
            to = "    for note in leftover_identity_folders():\n";
            test = "test_a_finished_tree_is_left_as_it_is_and_compared_again";
          };
          leftover-identity-unnamed = {
            from = "    for note in still_private(run) + leftover_identity_folders():\n";
            to = "    for note in still_private(run):\n";
            test = "test_a_directory_a_killed_wrapper_left_is_named_and_kept";
          };
          default-directory-from-home = {
            from = "    return Path(pwd.getpwuid(os.getuid()).pw_dir) / ";
            to = "    return Path.home() / ";
            test = "test_the_default_directory_is_in_the_accounts_home_whatever_HOME_says";
          };
          unreadable-key-file-unnoticed = {
            from = "        if opened.returncode != 0:\n            raise Stop(\n                f\"no available identity can decrypt";
            to = "        if False:\n            raise Stop(\n                f\"no available identity can decrypt";
            test = "test_an_identity_that_does_not_open_the_stored_keys_is_refused";
          };
          trial-encryption-skipped = {
            from = "    if trial.returncode != 0 or set(apply_public_halves.readers_in(trial.stdout.decode(errors=\"replace\"))) != readers:\n";
            to = "    if False:\n";
            test = "test_readers_sops_cannot_encrypt_to_are_refused";
          };
          stored-key-made-again = {
            from = "    if run.is_stored(key):\n        if not run.unfinished(name).exists():\n";
            to = "    if False:\n        if not run.unfinished(name).exists():\n";
            test = "test_a_key_whose_private_half_is_stored_is_never_made_again";
          };
          outside-key-made-again = {
            from = "    if file and file.exists():\n        outcome, recipient = \"published\", public_half_of_file(file)\n";
            to = "    if False:\n        outcome, recipient = \"published\", public_half_of_file(file)\n";
            test = "test_a_key_whose_private_half_is_stored_is_never_made_again";
          };
          unstored-public-half-published = {
            from = "    run.unfinished(name).unlink(missing_ok=True)\n\n    earlier = b\"\"\n";
            to = "    if run.unfinished(name).exists():\n        publish(run, name)\n        return \"published\"\n\n    earlier = b\"\"\n";
            test = "test_a_public_half_whose_private_half_was_never_stored_is_dropped";
          };
          earlier-identity-dropped = {
            from = "            stdin=identity + earlier,\n";
            to = "            stdin=identity,\n";
            test = "test_one_run_makes_the_keys_reencrypts_and_compares";
          };
          private-half-readable-by-others = {
            from = "            write_flushed(scratch, identity, 0o600)\n";
            to = "            write_flushed(scratch, identity, 0o644)\n";
            test = "test_one_run_makes_the_keys_reencrypts_and_compares";
          };
          tables-written-again = {
            from = "    if not found.tree.changed and listed == [row[0] for row in found.table]:\n";
            to = "    if False:\n";
            test = "test_a_finished_tree_is_left_as_it_is_and_compared_again";
          };
          echo-left-on = {
            from = "    hidden[3] &= ~(termios.ECHO | termios.ICANON)\n";
            to = "    hidden[3] &= ~termios.ICANON\n";
            test = "test_the_recovery_key_is_asked_for_at_the_comparison_and_reaches_only_its_processes";
          };
          clipboard-not-cleared = {
            from = "            clear_clipboard()\n";
            to = "            pass\n";
            test = "test_the_recovery_key_is_asked_for_at_the_comparison_and_reaches_only_its_processes";
          };
          clipboard-kept-on-interrupt = {
            from = "        try:\n            typed = read_hidden(\"  Paste the recovery key and press return (it is not shown): \")\n        finally:\n            # An interruption at the prompt comes after the key was copied.\n            clear_clipboard()\n";
            to = "        typed = read_hidden(\"  Paste the recovery key and press return (it is not shown): \")\n        clear_clipboard()\n";
            test = "test_an_interruption_at_the_prompt_still_clears_the_clipboard";
          };
          # macOS cuts a pasted line longer than its terminal line; Linux
          # passes the lines after it on whole, so the test passes there.
          line-editing-left-on = {
            from = "    hidden[3] &= ~(termios.ECHO | termios.ICANON)\n";
            to = "    hidden[3] &= ~termios.ECHO\n";
            test = "test_one_run_makes_the_keys_reencrypts_and_compares";
            onlyDarwin = true;
          };
          stored-key-unchecked = {
            from = "            if held != expected:\n";
            to = "            if False:\n";
            test = "test_a_stored_file_that_does_not_hold_its_public_halfs_key_fails_the_comparison";
          };
          new-files-told-by-the-table = {
            from = ", written_anew=anew)";
            to = ")";
            test = "test_files_rotated_before_the_table_was_written_again_are_still_compared";
          };
          failed-comparison-accepted = {
            from = "    if failed or wrong:\n";
            to = "    if False:\n";
            test = "test_a_file_that_does_not_hold_what_it_held_stops_at_the_comparison";
          };
        };
    replace-machine-key =
      lib.mapAttrs
        (
          name: m:
          mutant "replace_keys_and_reencrypt.py" name m.from m.to
          // {
            test = "MachineKey.${m.test}";
          }
        )
        {
          piped-key-unchecked = {
            from = "    if len(halves) != len(held) or current not in halves:\n";
            to = "    if False:\n";
            test = "test_a_piped_key_that_is_not_the_machines_is_refused";
          };
          classical-identity-kept = {
            from = "    run.earlier = held[halves.index(current)] + \"\\n\"\n";
            to = "    run.earlier = \"\".join(f\"{i}\\n\" for i in held)\n";
            test = "test_one_run_replaces_the_key_reencrypts_compares_and_installs";
          };
          ancestor-unchecked = {
            from = "    if git(run.root, \"merge-base\", \"--is-ancestor\", commit, head).returncode != 0:\n";
            to = "    if False:\n";
            test = "test_a_commit_that_is_not_under_the_working_copy_is_refused";
          };
          join-difference-unchecked = {
            from = "    if git(run.root, \"diff\", \"--quiet\", commit, head, \"--\", *ours).returncode != 0:\n";
            to = "    if False:\n";
            test = "test_a_join_that_changes_a_file_this_run_writes_is_refused";
          };
          replaced-key-accepted = {
            from = "    if len(readers) == len(set(readers)) and set(readers) == run.planned(key):\n";
            to = "    if False:\n";
            test = "test_a_commit_that_holds_a_replaced_key_is_refused";
          };
          caller-identity-reaches-sops = {
            from = "    reencrypt_all.ENVIRONMENT = isolated(run, run.earlier)\n";
            to = "    reencrypt_all.ENVIRONMENT = None\n";
            test = "test_the_sops_processes_hold_the_piped_key_alone";
          };
          comparison-skipped = {
            from = "written_anew=set())";
            to = "written_anew={row[0] for row in rows})";
            test = "test_a_file_that_does_not_hold_what_it_held_stops_before_the_installed_key";
          };
          stored-key-not-opened-on-resume = {
            from = "        opened = tool(\"sops\", \"decrypt\", str(run.root / stored))\n";
            to = "        opened = tool(\"sops\", \"decrypt\", str(run.root / stored), env=isolated(run, run.earlier))\n";
            test = "test_a_run_stopped_after_the_key_is_stored_resumes_without_making_it_again";
          };
          installed-key-not-written = {
            from = "    if found == want:\n";
            to = "    if True:\n";
            test = "test_one_run_replaces_the_key_reencrypts_compares_and_installs";
          };
          installed-mode-not-set = {
            from = " && chmod 400 \"$1.new\"";
            to = "";
            test = "test_one_run_replaces_the_key_reencrypts_compares_and_installs";
          };
          remote-install-done-here = {
            from = "    if remote is None:\n        return [\"sudo\", *command]\n";
            to = "    if True:\n        return [\"sudo\", *command]\n";
            test = "test_a_remote_run_reads_and_writes_the_installed_key_over_ssh";
          };
          foreign-key-file-replaced = {
            from = "    if found is None or key[\"old\"] not in found:\n";
            to = "    if found is None:\n";
            test = "test_a_key_file_without_the_current_key_is_left_alone";
          };
          expect-compared-with-working-tree = {
            from = "\"diff\", \"--quiet\", commit, head, \"--\", *ours";
            to = "\"diff\", \"--quiet\", commit, \"--\", *ours";
            test = "test_a_second_machine_is_replaced_on_the_same_tree_with_the_same_commit";
          };
        };
    unset-leaf =
      lib.mapAttrs
        (
          name: m:
          mutant "unset_leaf.py" name m.from m.to
          // {
            test = "Unset.${m.test}";
          }
        )
        {
          file-without-the-leaf-not-skipped = {
            from = "    if leaf not in before:\n        return False\n";
            to = "";
            test = "test_the_leaf_leaves_each_file_and_nothing_else_changes";
          };
          other-value-unchecked = {
            from = "        if any(kept[key] != earlier[key] for key in kept):\n";
            to = "        if False:\n";
            test = "test_a_change_to_another_value_is_refused";
          };
          later-files-not-spared = {
            from = "            status = 1\n            break\n";
            to = "            status = 1\n";
            test = "test_the_run_stops_at_the_first_file_it_cannot_change";
          };
        };
  };

  test =
    name: class:
    runCommand "reader-reencryption-${name}"
      {
        nativeBuildInputs = [
          python
          sops
          age
          gitMinimal
        ];
        src = lib.fileset.toSource {
          root = ./.;
          fileset = lib.fileset.unions [
            ./apply_public_halves.py
            ./reencrypt_all.py
            ./compare_reencrypted.py
            ./replace_keys_and_reencrypt.py
            ./unset_leaf.py
            ./test_reader_reencryption.py
          ];
        };
      }
      ''
        export HOME=$TMPDIR
        cp -r $src tests
        chmod -R u+w tests
        python3 tests/test_reader_reencryption.py ${class}
        ${lib.concatMapStrings
          (
            { name, value }:
            ''
              rm -rf mutant
              cp -r tests mutant
              cp ${value.program} mutant/${value.file}
              if python3 mutant/test_reader_reencryption.py ${value.test} > mutant.log 2>&1; then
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
          )
          (
            lib.filter (m: stdenv.hostPlatform.isDarwin || !(m.value.onlyDarwin or false)) (
              lib.attrsToList mutants.${name}
            )
          )
        }
        touch $out
      '';

  program =
    name: file: runtimeInputs:
    writeShellApplication {
      inherit name runtimeInputs;
      text = ''
        READER_REENCRYPTION_INVOKED_AS="$0" exec python3 ${programs}/${file} "$@"
      '';
    };
in
symlinkJoin {
  name = "reader-reencryption";
  paths = [
    (program "apply-public-halves" "apply_public_halves.py" [ python ])
    # age is on PATH for its plugins: sops wraps a data key for a reader held
    # on a hardware key through the plugin it finds there first.
    (program "reencrypt-all" "reencrypt_all.py" [
      python
      sops
      age
    ])
    (program "compare-reencrypted" "compare_reencrypted.py" [
      python
      sops
      age
      gitMinimal
    ])
    (program "replace-keys-and-reencrypt" "replace_keys_and_reencrypt.py" [
      python
      sops
      age
      gitMinimal
    ])
    (program "unset-leaf" "unset_leaf.py" [
      python
      sops
    ])
  ];
  passthru.tests = {
    apply-public-halves = test "apply-public-halves" "Apply";
    reencrypt-all = test "reencrypt-all" "Reencrypt";
    compare-reencrypted = test "compare-reencrypted" "Compare";
    replace-keys-and-reencrypt = test "replace-keys-and-reencrypt" "Replace";
    replace-machine-key = test "replace-machine-key" "MachineKey";
    unset-leaf = test "unset-leaf" "Unset";
  };
  meta = {
    description = "Make the keys the repository stores, write new public halves into the tree, replace every sops file's readers with a renewed data key, and compare the result with a reader that stays";
    license = lib.licenses.asl20;
    mainProgram = "reencrypt-all";
    platforms = lib.platforms.unix;
  };
}
