# checks.x86_64-linux.enormous-tests (declare-test-size-classes design D11,
# G6): enormous-tests.service's script run against a stub `nix` and a stub
# `nix-eval-jobs`, so the logic that decides what a run is runs without a
# runtime test. The scripts run with the stubs alone on PATH, less than the unit
# gives them. The fixture revision has eleven tests:
#
#     big-pass       enormous, built, the driver's line: passed, its script time
#     big-present    enormous, its output already in the store: present, no build
#     t-evalerror    did not evaluate: failed, no derivation
#     t-fail         medium, the build fails; a dependency's log carries a
#                    `test script finished in` line, which is not the test's:
#                    failed
#     t-fits         large, needs 5352 + 3840 MiB, which only "available" and the
#                    ZFS cache above its minimum together give: passed
#     t-late         large, needs one MiB more, which is there at the second
#                    look: passed
#     t-locked       small, never gets the build lock: not_run, with that reason
#     t-nomem        large, needs one MiB more than t-fits: not_run, no build
#     t-pressure     small, memory pressure never falls: not_run, with that
#                    reason
#     t-substituted  small, the build succeeds without the driver's line: present
#     t-timeout      small, the driver's timer fires: timed_out, the 60 s limit
#
# The judge requires:
# - those records in that order (the enormous tests first), each with exactly
#   devloop.runtime_test_result's columns;
# - one build, with `--builders ''`, per test that evaluated, is not already
#   present, fits in memory and got the build lock and low memory pressure;
# - one evaluation under `nix-eval-jobs --gc-roots-dir`;
# - a root per passing or present test, and the removal of the stale root of a
#   test no longer declared;
# - exit 1.
#
# A second revision whose two tests pass or are present must exit 0, and a third
# whose one test is not run must exit 1.
#
# The first run's fetch fails twice before it succeeds, within its three tries.
# A fourth run's fails three times and would succeed then: it must exit 2 and
# record nothing.
#
# Each mutant of the script, alone, must fail the judge's named clause:
# - presentAsPassed: a build without the driver's line recorded as passed;
# - timeoutAsFailure: the timeout line not read;
# - exitZero: exit 0 after a failure;
# - buildPresent: no store lookup before building;
# - buildAnyway: too little memory does not stop the build;
# - bashByName: bash looked up on PATH;
# - cacheIgnored: only "available" counts;
# - oneLook: no second look for memory;
# - notRunSilent: a test not run leaves exit 0;
# - fetchOnce: a failed fetch ends the run;
# - fetchForEver: the tries are not counted.
{ self, lib, ... }:
let
  inherit (self.lib.enormousTestsRun) runner;
  columns = map (c: c.name) self.lib.otelCollectorSchema.devloop.tables.runtime_test_result.columns;
  scriptText = builtins.readFile ../nixos/enormous-tests/run.sh;

  mutants = {
    presentAsPassed = {
      old = ''emit present null "$build_ms" "$drv"'';
      new = ''emit passed 0 "$build_ms" "$drv"'';
      clause = "t-substituted";
    };
    timeoutAsFailure = {
      old = "'timeout reached; test terminating'";
      new = "'no such line in any log'";
      clause = "t-timeout";
    };
    exitZero = {
      old = ''exit "$((failed + not_run > 0))"'';
      new = "exit 0";
      clause = "exit";
    };
    buildAnyway = {
      old = "return 75";
      new = ":";
      clause = "t-nomem";
    };
    bashByName = {
      old = ''nix-build-locked "$BASH"'';
      new = "nix-build-locked bash";
      clause = "t-fits";
    };
    oneLook = {
      old = ''[ "$try" -ge "$tries" ]'';
      new = ''[ "$((try * tries))" -ge 1 ]'';
      clause = "t-late";
    };
    cacheIgnored = {
      old = ''[ "$((available + cache))" -lt "$2" ]'';
      new = ''[ "$available" -lt "$2" ]'';
      clause = "t-fits";
    };
    notRunSilent = {
      old = ''exit "$((failed + not_run > 0))"'';
      new = ''exit "$((failed > 0))"'';
      clause = "exit";
    };
    fetchOnce = {
      old = ''[ "$try" -lt "$fetch_tries" ]'';
      new = ''[ "$fetch_tries" -lt 0 ]'';
      clause = "fetch";
    };
    fetchForEver = {
      old = ''[ "$try" -lt "$fetch_tries" ]'';
      new = ''[ "$fetch_tries" -gt 0 ]'';
      clause = "fetch";
    };
    buildPresent = {
      old = ''if nix path-info "$out" >/dev/null 2>&1; then'';
      new = "if false; then";
      clause = "builds";
    };
  };
in
{
  perSystem =
    { pkgs, system, ... }:
    let
      # The runner as the module renders it, with one replacement in its body.
      settings = {
        hostName = "fixture-host";
        tries = 2;
        pause = 0;
        fetchTries = 3;
        fetchPause = 0;
        proc = "proc";
      };
      variant =
        name: m:
        assert lib.assertMsg (lib.hasInfix m.old scriptText)
          "enormous-tests check: mutant ${name} found nothing to replace";
        runner pkgs (
          settings
          // {
            body = builtins.replaceStrings [ m.old ] [ m.new ] scriptText;
          }
        );
      unmutated = runner pkgs settings;

      log = derivation: lines: lib.concatMapStrings (l: "${derivation}> ${l}\n") lines;
      job = name: {
        attr = name;
        attrPath = [ name ];
        drvPath = "/fixture/${name}.drv";
        name = "vm-test-run-${name}";
        outputs.out = "/fixture/out/${name}";
        system = "x86_64-linux";
      };
      fixture = pkgs.runCommand "enormous-tests-fixture" { } ''
        mkdir -p $out/source $out/logs $out/status $out/second $out/third $out/proc/spl/kstat/zfs
        printf 'MemTotal: 16000000 kB\nMemFree: 1 kB\nMemAvailable: 5242880 kB\n' > $out/proc/meminfo
        printf 'c_min 4 1073741824\nc_max 4 9999999999\nsize 4 5343543296\n' > $out/proc/spl/kstat/zfs/arcstats
        cat > $out/sizes.json <<'EOF'
        ${builtins.toJSON {
          big-pass = {
            class = "enormous";
            limit = 3600;
          };
          big-present = {
            class = "enormous";
            limit = 3600;
          };
          t-evalerror = {
            class = "medium";
            limit = 300;
          };
          t-fail = {
            class = "medium";
            limit = 300;
          };
          t-fits = {
            class = "large";
            limit = 900;
            guestMemoryMiB = 5352;
          };
          t-late = {
            class = "large";
            limit = 900;
            guestMemoryMiB = 5353;
          };
          t-locked = {
            class = "small";
            limit = 60;
          };
          t-nomem = {
            class = "large";
            limit = 900;
            guestMemoryMiB = 5353;
          };
          t-pressure = {
            class = "small";
            limit = 60;
          };
          t-substituted = {
            class = "small";
            limit = 60;
          };
          t-timeout = {
            class = "small";
            limit = 60;
          };
        }}
        EOF
        cat > $out/jobs.jsonl <<'EOF'
        ${builtins.toJSON (job "t-timeout")}
        ${builtins.toJSON (job "t-fail")}
        ${builtins.toJSON {
          attr = "t-evalerror";
          attrPath = [ "t-evalerror" ];
          error = "error: vmTests.x86_64-linux.t-evalerror has no testSizes.vmTests entry";
        }}
        ${builtins.toJSON (job "big-present")}
        ${builtins.toJSON (job "t-substituted")}
        ${builtins.toJSON (job "big-pass")}
        ${builtins.toJSON (job "t-nomem")}
        ${builtins.toJSON (job "t-late")}
        ${builtins.toJSON (job "t-locked")}
        ${builtins.toJSON (job "t-pressure")}
        ${builtins.toJSON (job "t-fits")}
        EOF
        cat > $out/third/jobs.jsonl <<'EOF'
        ${builtins.toJSON (job "t-nomem")}
        EOF
        cat > $out/second/jobs.jsonl <<'EOF'
        ${builtins.toJSON (job "big-pass")}
        ${builtins.toJSON (job "big-present")}
        EOF
        printf '%s\n' /fixture/out/big-present > $out/present
        cat > $out/logs/big-pass <<'EOF'
        ${
          log "vm-test-run-big-pass" [
            "[0.01s] Test will time out and terminate in 3600.0 seconds"
            "[1690.53s] (finished: run the VM test script, in 1690.50 seconds)"
            "[1690.53s] test script finished in 1690.50s"
          ]
        }EOF
        echo 0 > $out/status/big-pass
        cat > $out/logs/t-fail <<'EOF'
        ${log "vm-test-run-some-dependency" [ "[3.00s] test script finished in 2.00s" ]}${
          log "vm-test-run-t-fail" [
            "[0.01s] Test will time out and terminate in 300.0 seconds"
            "[40.00s] Traceback (most recent call last):"
            "[40.00s] AssertionError: fixture"
          ]
        }error: builder for '/fixture/t-fail.drv' failed with exit code 1
        EOF
        echo 1 > $out/status/t-fail
        for name in t-fits t-late t-locked t-nomem t-pressure; do
          echo "vm-test-run-$name> [9.00s] test script finished in 8.00s" > $out/logs/$name
          echo 0 > $out/status/$name
        done
        : > $out/logs/t-substituted
        echo 0 > $out/status/t-substituted
        cat > $out/logs/t-timeout <<'EOF'
        ${
          log "vm-test-run-t-timeout" [
            "[0.01s] Test will time out and terminate in 60.0 seconds"
            "[60.00s] timeout reached; test terminating..."
          ]
        }error: builder for '/fixture/t-timeout.drv' failed with exit code 1
        EOF
        echo 1 > $out/status/t-timeout
        echo 0 > $out/status/big-present
        : > $out/logs/big-present
      '';

      stubs = pkgs.runCommand "enormous-tests-stubs" { } ''
        mkdir -p $out/bin
        cat > $out/bin/nix <<'EOF'
        #!${pkgs.runtimeShell}
        printf '%q ' nix "$@" >> "$CALLS"; echo >> "$CALLS"
        case "$1" in
          flake)
            fetched=$(($(cat fetches) + 1))
            echo "$fetched" > fetches
            if [ "$fetched" -le "$FETCH_FAILS" ]; then
              echo "error: unable to download: Could not resolve hostname" >&2
              exit 1
            fi
            shift 2
            link=""
            while [ $# -gt 0 ]; do
              case $1 in
                --out-link) link=$2; shift 2 ;;
                *) shift ;;
              esac
            done
            ln -sfn "$FIXTURE/source" "$link"
            echo '{"locked":{"rev":"fixture-rev"},"storePath":"/fixture/source"}'
            ;;
          eval) cat "$FIXTURE/sizes.json" ;;
          path-info) grep -qxF "$2" "$FIXTURE/present" ;;
          build)
            for a in "$@"; do drv=$a; done
            name=$(basename "''${drv%^*}" .drv)
            cat "$FIXTURE/logs/$name"
            exit "$(cat "$FIXTURE/status/$name")"
            ;;
          *) echo "stub nix: unexpected $*" >&2; exit 64 ;;
        esac
        EOF
        cat > $out/bin/nix-eval-jobs <<'EOF'
        #!${pkgs.runtimeShell}
        printf '%q ' nix-eval-jobs "$@" >> "$CALLS"; echo >> "$CALLS"
        cat "$JOBS"
        EOF
        cat > $out/bin/nix-build-locked <<'EOF'
        #!${pkgs.runtimeShell}
        gave_up() {
          echo "nix-build-locked: gave up after 600s waiting $1; the build did not run" >&2
          exit 75
        }
        case "$*" in
          *t-locked*) gave_up "for the host build lock" ;;
          *t-pressure*) gave_up "for memory pressure to fall below 20" ;;
          *t-late*)
            status=0
            "$@" || status=$?
            if [ "$status" = 75 ]; then available=5243904; else available=5242880; fi
            echo "MemAvailable: $available kB" > proc/meminfo
            exit "$status"
            ;;
        esac
        exec "$@"
        EOF
        chmod +x $out/bin/*
      '';

      judge = pkgs.writeText "enormous-tests-judge.py" ''
        import json, os, sys

        work = sys.argv[1]
        exits = [int(code) for code in sys.argv[2:]]
        columns = ${builtins.toJSON columns}
        records = [json.loads(line) for line in open(f"{work}/record.jsonl")]
        calls = open(f"{work}/calls").read().splitlines()
        failed = []

        def clause(name, ok, detail=""):
            if not ok:
                failed.append(name)
                print(f"FAIL {name}: {detail}")

        first, second, third = records[:11], records[11:13], records[13:]
        clause("order", [r["test"] for r in first] == ["big-pass", "big-present", "t-evalerror", "t-fail", "t-fits", "t-late", "t-locked", "t-nomem", "t-pressure", "t-substituted", "t-timeout"], [r["test"] for r in first])
        clause("columns", all(list(r) == columns for r in records), [list(r) for r in records])
        by = {r["test"]: r for r in first}
        want = {
            "big-pass": ("passed", 1690500, "enormous", 3600),
            "big-present": ("present", None, "enormous", 3600),
            "t-evalerror": ("failed", None, "medium", 300),
            "t-fail": ("failed", None, "medium", 300),
            "t-fits": ("passed", 8000, "large", 900),
            "t-late": ("passed", 8000, "large", 900),
            "t-locked": ("not_run", None, "small", 60),
            "t-nomem": ("not_run", None, "large", 900),
            "t-pressure": ("not_run", None, "small", 60),
            "t-substituted": ("present", None, "small", 60),
            "t-timeout": ("timed_out", 60000, "small", 60),
        }
        for test, (outcome, script, klass, limit) in want.items():
            r = by.get(test, {})
            clause(test, (r.get("outcome"), r.get("script_ms"), r.get("class"), r.get("limit_s")) == (outcome, script, klass, limit), r)
        clause("unbuilt", by.get("big-present", {}).get("build_ms") is None and by.get("t-evalerror", {}).get("drv_path") is None, by)
        memory = {name: tuple(by.get(name, {}).get(k) for k in ("available_mib", "zfs_cache_mib", "needed_mib", "reason")) for name in want}
        clause("memory", memory == {
            "big-pass": (5120, 4072, None, None),
            "big-present": (None, None, None, None),
            "t-evalerror": (None, None, None, None),
            "t-fail": (5120, 4072, None, None),
            "t-fits": (5120, 4072, 9192, None),
            "t-late": (5121, 4072, 9193, None),
            "t-locked": (None, None, None, "600s waiting for the host build lock"),
            "t-nomem": (5120, 4072, 9193, "9192 MiB usable of 9193 MiB needed"),
            "t-pressure": (None, None, None, "600s waiting for memory pressure to fall below 20"),
            "t-substituted": (5120, 4072, None, None),
            "t-timeout": (5120, 4072, None, None),
        }, memory)
        clause("fields", all(r["host"] == "fixture-host" and r["revision"] == "fixture-rev" for r in records), records)
        builds = sorted(c.split("/fixture/")[1].split(".drv")[0] for c in calls if c.startswith("nix build "))
        # big-pass is built again by the second revision's run.
        clause("builds", builds == ["big-pass", "big-pass", "t-fail", "t-fits", "t-late", "t-substituted", "t-timeout"], builds)
        clause("builders", all("--builders \'\'" in c and "--print-build-logs" in c and ".drv" in c and "^" in c for c in calls if c.startswith("nix build ")), calls)
        evals = [c for c in calls if c.startswith("nix-eval-jobs ")]
        clause("evaluation", len(evals) == 3 and all("--flake path:" in c and "vmTests.x86_64-linux" in c and "--gc-roots-dir" in c for c in evals), evals)
        roots = sorted(os.listdir(f"{work}/roots-second"))
        clause("roots", roots == ["big-pass", "big-present"] and os.readlink(f"{work}/roots-second/big-pass") == "/fixture/out/big-pass", roots)
        clause("fetch", exits[0] == 1 and exits[3] == 2 and len(records) == 14, (exits, len(records)))
        clause("exit", exits[:3] == [1, 0, 1], exits)
        clause("third", [(r["test"], r["outcome"]) for r in third] == [("t-nomem", "not_run")], third)
        clause("second", [(r["test"], r["outcome"]) for r in second] == [("big-pass", "passed"), ("big-present", "present")], second)
        print(json.dumps(failed))
      '';

      # run SCRIPT LABEL: both revisions against the stubs, then the judge;
      # prints the judge's failing clauses as the last line.
      runAndJudge = ''
        run() {
          local script=$1 work=$2
          mkdir -p "$work/roots"
          ln -s /fixture/out/gone-test "$work/roots/gone-test"
          export CALLS=$work/calls FIXTURE=${fixture} ENORMOUS_TESTS_FLAKE=github:fixture/flake/main
          export ENORMOUS_TESTS_RECORD=$work/record.jsonl ENORMOUS_TESTS_ROOTS=$work/roots TMPDIR=$work
          cp -r --no-preserve=mode ${fixture}/proc "$work/proc"
          pushd "$work" > /dev/null
          echo 0 > fetches
          FETCH_FAILS=2 PATH=${stubs}/bin JOBS=${fixture}/jobs.jsonl "$script" > first.out 2>&1 && first=0 || first=$?
          export FETCH_FAILS=0
          PATH=${stubs}/bin JOBS=${fixture}/second/jobs.jsonl "$script" > second.out 2>&1 && second=0 || second=$?
          cp -a roots roots-second
          PATH=${stubs}/bin JOBS=${fixture}/third/jobs.jsonl "$script" > third.out 2>&1 && third=0 || third=$?
          echo 0 > fetches
          FETCH_FAILS=3 PATH=${stubs}/bin JOBS=${fixture}/third/jobs.jsonl "$script" > fourth.out 2>&1 && fourth=0 || fourth=$?
          popd > /dev/null
          python3 ${judge} "$work" "$first" "$second" "$third" "$fourth" | tee "$work/judge.out" | tail -n 1
        }
      '';
    in
    {
      testSizes.checks = lib.optionalAttrs (system == "x86_64-linux") {
        enormous-tests.class = "small";
      };
      checks = lib.optionalAttrs (system == "x86_64-linux") {
        enormous-tests =
          pkgs.runCommand "enormous-tests"
            {
              nativeBuildInputs = [ pkgs.python3 ];
              meta.description = "enormous-tests.service's run logic against a stub nix and nix-eval-jobs, with its mutants";
            }
            ''
              ${runAndJudge}
              verdict=$(run ${lib.getExe unmutated} "$TMPDIR/unmutated")
              if [ "$verdict" != "[]" ]; then
                cat "$TMPDIR/unmutated/first.out" "$TMPDIR/unmutated/judge.out"
                echo "enormous-tests: the unmutated script fails $verdict" >&2
                exit 1
              fi
              echo "ok: unmutated: $(wc -l < "$TMPDIR/unmutated/record.jsonl") records, every clause holds"
              ${lib.concatStrings (
                lib.mapAttrsToList (name: m: ''
                  verdict=$(run ${lib.getExe (variant name m)} "$TMPDIR/${name}")
                  case "$verdict" in
                    *'"${m.clause}"'*) echo "mutant ${name} rejected: fails $verdict" ;;
                    *) cat "$TMPDIR/${name}/judge.out"; echo "enormous-tests: mutant ${name} did not fail ${m.clause}: $verdict" >&2; exit 1 ;;
                  esac
                '') mutants
              )}
              touch $out
            '';
      };
    };
}
