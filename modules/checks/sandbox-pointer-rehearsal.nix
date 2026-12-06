# checks.x86_64-linux.sandbox-pointer-rehearsal: pkgs/by-name/sandbox-pointer
# against ./sandbox-pointer-nixbot.py, serving the recorded nixbot fixtures
# under the rehearsal's own trees, commits and manifest paths, a signed
# file:// cache and a local bare remote. nix-store comes from the program's
# wrapper, so a change in the dry run's wording fails the miss cases. Each
# mutant removes one rule and must fail every case that rule decides.
{ lib, ... }:
let
  source = builtins.readFile ../../pkgs/by-name/sandbox-pointer/sandbox_pointer.py;
  # name -> { cases = the cases the removed rule decides; edits = [ [ from to ] ]; }
  mutants = {
    skip-dry-run = {
      cases = [
        "top-level-miss"
        "deep-miss"
      ];
      edits = [
        [
          ''missing = Store(os.path.join(private, "empty"), options, cache).unserved(named)''
          "missing = []"
        ]
      ];
    };
    ignore-dry-run-output = {
      cases = [
        "top-level-miss"
        "deep-miss"
      ];
      edits = [
        [
          "if line.startswith(MISSING):"
          "if False:"
        ]
      ];
    };
    unsigned = {
      cases = [ "claim-batch-tip" ];
      edits = [
        [
          ''"commit-tree", "-S", tree]''
          ''"commit-tree", tree]''
        ]
        [
          "require_verified(new, "
          "False and require_verified(new, "
        ]
      ];
    };
    key-without-newline = {
      cases = [ "claim-batch-tip" ];
      edits = [
        [
          ''f.write(key if key.endswith("\n") else key + "\n")''
          "f.write(key)"
        ]
      ];
    };
    no-self-verify = {
      cases = [
        "unlisted-key"
        "empty-signers"
      ];
      edits = [
        [
          "require_verified(new, "
          "False and require_verified(new, "
        ]
      ];
    };
    no-tree-check = {
      cases = [ "attached-other-tree" ];
      edits = [
        [
          "if not same_tree(build, tree):"
          "if False:"
        ]
      ];
    };
    by-commit = {
      cases = [
        "fallback-batch-tip"
        "merge-tree-record"
      ];
      edits = [
        [
          ''if same_tree(item, tree) and field(item, "Build", "status")''
          ''if item.get("commit_sha") == rev and field(item, "Build", "status")''
        ]
      ];
    };
    first-tree-match = {
      cases = [ "differing-paths" ];
      edits = [
        [
          "for item in candidates:"
          "for item in candidates[:1]:"
        ]
      ];
    };
    any-status = {
      cases = [
        "failed-attribute"
        "build-not-succeeded"
      ];
      edits = [
        [
          "if status not in ACCEPTED:"
          "if False:"
        ]
        [
          ''if status != "succeeded":''
          "if False:"
        ]
      ];
    };
    unbounded = {
      cases = [ "beyond-bound" ];
      edits = [
        [
          "PAGES = 3"
          "PAGES = 4"
        ]
      ];
    };
    prints-token = {
      cases = [ "claim-batch-tip" ];
      edits = [
        [
          ''print(f"sandbox-pointer: the id token names build id {build_id}")''
          ''print(f"sandbox-pointer: the id token names build id {build_id} ({token})")''
        ]
      ];
    };
    skipped-local-only = {
      cases = [ "fresh-build" ];
      edits = [
        [
          ''ACCEPTED = ("succeeded", "skipped_local")''
          ''ACCEPTED = ("skipped_local",)''
        ]
      ];
    };
    no-detail-id-check = {
      cases = [ "detail-other-id" ];
      edits = [
        [
          ''if field(build, "Build", "id") != field(item, "Build", "id"):''
          ''if field(build, "Build", "id") is None:''
        ]
      ];
    };
    no-detail-tree-check = {
      cases = [ "detail-other-tree" ];
      edits = [
        [
          ''if not same_tree(field(detail, "BuildDetail", "build"), tree):''
          "if False:"
        ]
      ];
    };
    id-token-variables-kept = {
      cases = [ "child-environment" ];
      edits = [
        [
          ''os.environ.pop("NIXBOT_ID_TOKEN_REQUEST_URL", ""), os.environ.pop("NIXBOT_ID_TOKEN_REQUEST_TOKEN", "")''
          ''os.environ.get("NIXBOT_ID_TOKEN_REQUEST_URL", ""), os.environ.get("NIXBOT_ID_TOKEN_REQUEST_TOKEN", "")''
        ]
      ];
    };
  };
  mutate =
    name: edits:
    let
      text = lib.foldl' (
        text: edit:
        assert lib.assertMsg (lib.hasInfix (lib.elemAt edit 0) text)
          "sandbox-pointer-rehearsal: mutant ${name} no longer matches the program";
        builtins.replaceStrings [ (lib.elemAt edit 0) ] [ (lib.elemAt edit 1) ] text
      ) source edits;
    in
    assert lib.assertMsg (text != source) "sandbox-pointer-rehearsal: mutant ${name} changes nothing";
    text;
  principal = "sandbox-pointer@vanixiets";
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
      testSizes.checks.sandbox-pointer-rehearsal = {
        class = "medium";
        measured = false;
      };
      checks.sandbox-pointer-rehearsal =
        let
          programs = {
            real = self'.packages.sandbox-pointer;
          }
          // lib.mapAttrs (
            name: mutant: self'.packages.sandbox-pointer.override { programText = mutate name mutant.edits; }
          ) mutants;
          text = pkgs.writeText;
          deep = text "pointer-rehearsal-deep" "deep\n";
          home = text "home-manager-generation" "home ${deep}\n";
          setup = text "sandbox-setup" "setup\n";
          claudeSetup = text "claude-sandbox-setup" "claude setup\n";
          shell = text "inputDerivation-nix-shell" "shell\n";
          inputs = text "flake-input-sources" "inputs\n";
          otherInputs = text "flake-input-sources" "other inputs\n";
          noContext = builtins.unsafeDiscardStringContext;
          manifest =
            lines:
            text "sandbox-manifest-x86_64-linux" (
              lib.concatLines (
                [
                  "format 1"
                  "system x86_64-linux"
                ]
                ++ map noContext lines
              )
            );
          manifestA = manifest [
            "setup sandbox-setup ${setup}"
            "setup claude-sandbox-setup ${claudeSetup}"
            "home antigravity ${home}"
            "devshell default ${shell}"
            "inputs ${inputs}"
          ];
          manifestB = manifest [
            "setup sandbox-setup ${setup}"
            "home antigravity ${home}"
            "inputs ${otherInputs}"
          ];
          manifestBad = manifest [
            "setup sandbox-setup ${claudeSetup}"
            "inputs ${inputs}"
          ];
          manifestDrv = manifest [
            "setup sandbox-setup ${setup}"
            "home antigravity /nix/store/0000000000000000000000000000000a-home-manager-generation.drv"
          ];
          wrongName = text "gitleaks-check" "gitleaks\n";
          closure = pkgs.closureInfo {
            rootPaths = [
              manifestA
              manifestB
              manifestBad
              manifestDrv
              wrongName
              home
              setup
              claudeSetup
              shell
              inputs
              otherInputs
            ];
          };
          hash = path: lib.head (lib.splitString "-" (lib.removePrefix "/nix/store/" (noContext path)));
        in
        pkgs.runCommand "sandbox-pointer-rehearsal"
          {
            nativeBuildInputs = [
              pkgs.git
              pkgs.openssh
              pkgs.jq
              pkgs.nix
              pkgs.python3
            ];
            fixtures = ../../pkgs/by-name/sandbox-pointer/fixtures;
            meta.description = "behavioural check: the sandbox-pointer program against a stand-in nixbot, a file:// cache and a local remote, and its mutants";
          }
          ''
            set -euo pipefail
            export HOME=$TMPDIR GIT_CONFIG_NOSYSTEM=1 GIT_PAGER=cat
            export GIT_AUTHOR_NAME=rehearsal GIT_AUTHOR_EMAIL=rehearsal@example.invalid
            export GIT_COMMITTER_NAME=rehearsal GIT_COMMITTER_EMAIL=rehearsal@example.invalid
            git config --global init.defaultBranch main
            cd "$TMPDIR"

            ssh-keygen -q -t ed25519 -N "" -C pointer -f pointer-key
            ssh-keygen -q -t ed25519 -N "" -C other -f other-key
            printf '%s namespaces="git" %s\n' ${principal} "$(cat pointer-key.pub)" >signers
            printf '%s namespaces="git" %s\n' ${principal} "$(cat other-key.pub)" >signers-other
            cat signers signers-other >signers-both
            : >signers-none

            # The cache: the closure loaded into a scratch store, copied out
            # signed, then copies each missing one narinfo.
            mkdir -p src/nix/store
            cp -a $(cat ${closure}/store-paths) src/nix/store/
            nix-store --store "local?root=$TMPDIR/src" --load-db <${closure}/registration
            nix-store --generate-binary-cache-key rehearsal-cache-1 cache.secret cache.public
            nix --extra-experimental-features nix-command copy --no-check-sigs \
              --from "local?root=$TMPDIR/src" --to "file://$TMPDIR/cache?compression=none&secret-key=$TMPDIR/cache.secret" \
              $(cat ${closure}/store-paths)
            for miss in top:${hash home} deep:${hash deep} manifest:${hash manifestA}; do
              cp -r cache "cache-''${miss%%:*}"
              rm "cache-''${miss%%:*}/''${miss#*:}.narinfo"
            done

            # main: c0, m1, R1 merging the pull request head H, R2, R3, R4;
            # S on another branch; Tm the tree of a merge not on main.
            git init -q --bare origin.git
            git -C origin.git config uploadpack.allowFilter true
            git -C origin.git config uploadpack.allowAnySHA1InWant true
            remote=file://$TMPDIR/origin.git
            git init -q work
            commit() {
              echo "$1" >"work/$1"
              git -C work add -A
              git -C work commit -qm "$1"
              git -C work rev-parse HEAD
            }
            commit c0 >/dev/null
            git -C work checkout -qb pr
            H=$(commit pr-head)
            git -C work checkout -q main
            commit m1 >/dev/null
            git -C work merge -q --no-ff --no-edit pr
            R1=$(git -C work rev-parse HEAD)
            R2=$(commit r2)
            R3=$(commit r3)
            R4=$(commit r4)
            git -C work push -q "$remote" main
            git -C work checkout -qb side
            S=$(commit side)
            git -C work push -q "$remote" side
            Tm=$(git -C work rev-parse "$(commit merge-preview)^{tree}")
            tree() { git -C work rev-parse "$1^{tree}"; }

            cat >map <<EOF
            c29e4a7c1f3b7c6d30ffc5f595937faa7f55a199 $(tree "$R1")
            d0c6e23a8227cf7e8eacb0786bb5edc0e38654ea $H
            6af0a5e3a7c15e4fc0ebb88c281aab5c452e6bd6 $(tree "$R2")
            85e7ec1b385d7b6b2344f771772b89c56366f00a $R2
            39705f1afad0cfdf6f50e0d1d25048547433c174 $(tree "$R3")
            9f9c664b2c44e300b5d7503fdaef1a68e102c553 $R3
            0e5900a1ff6e9a4e4f58b5061cf76729ccae6b50 $H
            9b4fc9027e62fa8f32f6879172af231e04d42c15 $Tm
            6113941e612dfc087be9f340273c0c8b0b4d2952 $R4
            /nix/store/6v1cz7zihc2y3qhj0m2kg8ch3y5qhk57-sandbox-manifest-x86_64-linux ${noContext manifestA}
            EOF

            jq -e '.attributes[] | select(.attr == "checks.x86_64-linux.sandbox-manifest")
              | .status == "skipped_local" and .cached == true and (.outputs.out | type) == "string"' \
              "$fixtures/build-4063.json" >/dev/null \
              || { echo "the reused build's fixture is not a skipped_local, cached manifest with outputs.out"; exit 1; }
            [ "$(tree "$H")" != "$(tree "$R1")" ] && [ "$Tm" != "$(tree "$R4")" ] \
              || { echo "the pull request head shares the merge's tree, or Tm is R4's tree"; exit 1; }
            jq -e '.build.status == "cancelled" and .attributes == [] and .build.tree_hash == input.build.tree_hash' \
              "$fixtures/build-3809.json" "$fixtures/build-3812.json" >/dev/null \
              || { echo "the cancelled fixture is not a cancelled record of the succeeded fixture's tree"; exit 1; }

            request_token=task-token-$RANDOM$RANDOM
            api_token=api-token-$RANDOM$RANDOM
            signature=id-token-signature-$RANDOM$RANDOM
            MANIFEST_B=${noContext manifestB} WRONG_NAME=${noContext wrongName} MANIFEST_BAD=${noContext manifestBad} \
              MANIFEST_DRV=${noContext manifestDrv} \
              python3 ${./sandbox-pointer-nixbot.py} "$fixtures" map port requests "$request_token" rehearsal-audience "$signature" &
            nixbot_pid=$!
            trap 'kill $nixbot_pid 2>/dev/null' EXIT
            while [ ! -s port ]; do sleep 0.1; done
            api=http://127.0.0.1:$(cat port)

            # git and nix-store that write their environment to recorded/
            # before running the real tool.
            mkdir recording-bin recorded
            for tool in git:${pkgs.git}/bin/git nix-store:${pkgs.nix}/bin/nix-store; do
              printf '#!%s\n%s >"$RECORD_DIR/%s.$$"\nexec %s "$@"\n' \
                "$BASH" ${pkgs.coreutils}/bin/env "''${tool%%:*}" "''${tool#*:}" >"recording-bin/''${tool%%:*}"
              chmod +x "recording-bin/''${tool%%:*}"
            done

            head_of() { git -C origin.git rev-parse -q --verify refs/heads/sandbox-pointer || true; }
            # seed REV: a pointer head for REV signed by the pointer key, or
            # no branch for -.
            seed() {
              git -C origin.git update-ref -d refs/heads/sandbox-pointer
              [ "$1" = - ] && return
              local blob tree
              blob=$(printf 'format 1\ncommit %s\nmanifest x86_64-linux %s\n' "$1" ${noContext manifestA} | git -C origin.git hash-object -w --stdin)
              tree=$(printf '100644 blob %s\tpointer\n' "$blob" | git -C origin.git mktree)
              git -C origin.git update-ref refs/heads/sandbox-pointer "$(printf 'sandbox-pointer: main %s\n\nMain: %s\n' "$1" "$1" \
                | git -C origin.git -c gpg.format=ssh -c user.signingkey="$TMPDIR/pointer-key" commit-tree -S "$tree" -F -)"
            }

            # run CASE SCENARIO REV [option=value...]: sets status and said,
            # with the key handed over without its final newline. Options:
            # token=none|refused, cache=, subs= (the substituters as given),
            # key=, signers=, api=, record=yes (the unwrapped program with the
            # recording tools first on PATH and a git header in the
            # environment).
            run() {
              local case=$1 scenario=$2 rev=$3 token=ok key=pointer-key signers=signers url=$api/$2 record=no
              local subs="file://$TMPDIR/cache"
              shift 3
              for o in "$@"; do
                case $o in
                  token=*) token=''${o#token=} ;;
                  cache=*) subs="file://$TMPDIR/''${o#cache=}" ;;
                  subs=*) subs=''${o#subs=} ;;
                  key=*) key=''${o#key=} ;;
                  signers=*) signers=''${o#signers=} ;;
                  api=*) url=''${o#api=} ;;
                  record=*) record=''${o#record=} ;;
                esac
              done
              local env=(NIXBOT_API_URL="$url" NIXBOT_API_TOKEN="$api_token") command=("$prog")
              [ "$key" = none ] || env+=(SANDBOX_POINTER_SIGNING_KEY="$(cat "$key")")
              case $token in
                ok) env+=(NIXBOT_ID_TOKEN_REQUEST_URL="$api/$scenario/api/v1/id-token" NIXBOT_ID_TOKEN_REQUEST_TOKEN="$request_token") ;;
                refused) env+=(NIXBOT_ID_TOKEN_REQUEST_URL="$api/$scenario+refused/api/v1/id-token" NIXBOT_ID_TOKEN_REQUEST_TOKEN="$request_token") ;;
              esac
              if [ "$record" = yes ]; then
                env+=(PATH="$TMPDIR/recording-bin:${
                  lib.makeBinPath [
                    pkgs.git
                    pkgs.openssh
                    pkgs.nix
                  ]
                }" PYTHONPATH=${self'.packages.advance-deploy.branchModule} RECORD_DIR="$TMPDIR/recorded")
                env+=(GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=http.extraHeader GIT_CONFIG_VALUE_0="X-Rehearsal: git-only")
                command=("$unwrapped")
              fi
              : >requests
              status=0
              said=$(env "''${env[@]}" "''${command[@]}" --remote "$remote" --signers "$TMPDIR/$signers" --rev "$rev" \
                --nixbot-repo github/cameronraysmith/vanixiets --audience rehearsal-audience --system x86_64-linux \
                --substituters "$subs" --trusted-public-keys "$(cat cache.public)" 2>&1) || status=$?
              echo "$said" | sed "s/^/$case> /"
              if [[ $said == *"$request_token"* || $said == *"$api_token"* || $said == *"$signature"* ]]; then
                bad "$case" "its output holds a token"
              fi
              if [ "$(grep -c 'builds?page=' requests)" -gt 3 ] || [ "$(grep -c id-token requests)" -gt 1 ]; then
                bad "$case" "read more than three pages or requested more than one token: $(cat requests)"
              fi
              if [[ $said == *"no matching record"* ]] && [ "''${expect_no_record:-}" != "$case" ]; then
                bad "$case" "printed the no-record message"
              fi
            }
            bad() {
              echo "FAILED $1: $2"
              failed_cases+=("$1")
            }
            verifies() { git -C origin.git -c gpg.ssh.allowedSignersFile="$TMPDIR/$2" verify-commit "$1" 2>/dev/null; }
            # written CASE REV PARENT MANIFEST [SIGNERS]
            written() {
              local new=$(head_of) expected
              expected=$(printf 'format 1\ncommit %s\nmanifest x86_64-linux %s' "$2" "$4")
              if [ "$status" != 0 ] || [ -z "$new" ] || [ "$new" = "$3" ]; then
                bad "$1" "status $status, no new head"
                return
              fi
              [ "$(git -C origin.git log -1 --format=%P "$new")" = "$3" ] || bad "$1" "parent is not '$3'"
              [ "$(git -C origin.git ls-tree --name-only "$new")" = pointer ] || bad "$1" "the tree holds more than pointer"
              [ "$(git -C origin.git show "$new:pointer")" = "$expected" ] || bad "$1" "pointer: $(git -C origin.git show "$new:pointer")"
              [ "$(git -C origin.git log -1 --format=%B "$new")" = "$(printf 'sandbox-pointer: main %s\n\nMain: %s' "$2" "$2")" ] \
                || bad "$1" "message: $(git -C origin.git log -1 --format=%B "$new")"
              verifies "$new" "''${5:-signers}" || bad "$1" "the pushed head does not verify against the signers"
              [ "''${5:-signers}" != signers ] || ! verifies "$new" signers-other || bad "$1" "the pushed head verifies against the other key"
            }
            # kept CASE STATUS TEXT HEAD
            kept() {
              if [ "$status" != "$2" ] || [[ $said != *"$3"* ]] || [ "$(head_of)" != "$4" ]; then
                bad "$1" "status $status, head $(head_of) (was $4); expected status $2 and: $3"
              fi
            }

            M=${noContext manifestA}
            case_claim-batch-tip() {
              seed -; run claim-batch-tip batch-tip "$R1"; written claim-batch-tip "$R1" "" "$M"
              grep -q '^POST .*/id-token' requests || bad claim-batch-tip "no id token was requested"
            }
            case_fallback-batch-tip() {
              seed -; run fallback-batch-tip batch-tip "$R1" token=none; written fallback-batch-tip "$R1" "" "$M"
              ! grep -q id-token requests || bad fallback-batch-tip "a token was requested"
            }
            case_token-refused() {
              seed -; run token-refused batch-tip "$R1" token=refused; written token-refused "$R1" "" "$M"
              [[ $said == *"the id token request failed"* ]] || bad token-refused "the fallback was not announced"
            }
            case_fast-forward-reused() {
              seed "$R1"; local before=$(head_of)
              run fast-forward-reused reused "$R2"; written fast-forward-reused "$R2" "$before" "$M"
            }
            case_again() { seed "$R2"; local h=$(head_of); run again reused "$R2"; kept again 0 "already names main" "$h"; }
            case_superseded() { seed "$R2"; local h=$(head_of); run superseded batch-tip "$R1"; kept superseded 0 "the pointer is newer" "$h"; }
            case_not-on-main() { seed -; run not-on-main batch-tip "$S"; kept not-on-main 1 "$S is not on main" ""; }
            case_cancelled-beside-succeeded() {
              seed -; run cancelled-beside-succeeded cancelled "$R3" token=none; written cancelled-beside-succeeded "$R3" "" "$M"
            }
            case_merge-tree-record() {
              seed -; expect_no_record=merge-tree-record
              run merge-tree-record merge-tree "$R4" token=none
              kept merge-tree-record 1 "sandbox-pointer: no matching record for $R4 (tree $(tree "$R4"))" ""
            }
            case_attached-other-tree() {
              seed -; run attached-other-tree batch-tip "$R2"
              kept attached-other-tree 1 "evaluated tree $(tree "$R1"), not $R2's tree $(tree "$R2")" ""
            }
            case_beyond-bound() {
              seed -; expect_no_record=beyond-bound
              run beyond-bound beyond "$R1"
              kept beyond-bound 1 "sandbox-pointer: no matching record for $R1 (tree $(tree "$R1"))" ""
              [ "$(grep -c 'builds?page=' requests)" = 3 ] || bad beyond-bound "did not read exactly three pages"
            }
            case_no-record() {
              seed -; expect_no_record=no-record
              run no-record batch-tip "$R2" token=none
              kept no-record 1 "sandbox-pointer: no matching record for $R2 (tree $(tree "$R2"))" ""
            }
            case_differing-paths() {
              seed -; run differing-paths differing "$R2" token=none
              kept differing-paths 1 "name different x86_64-linux manifests: $(printf '%s\n' "$M" ${noContext manifestB} | sort | tr '\n' ' ' | sed 's/ $//')" ""
            }
            case_same-path-twice() { seed -; run same-path-twice same-path "$R2" token=none; written same-path-twice "$R2" "" "$M"; }
            case_failed-attribute() {
              seed -; run failed-attribute failed-attribute "$R2"
              kept failed-attribute 1 "checks.x86_64-linux.sandbox-manifest has status failed" ""
            }
            case_absent-attribute() {
              seed -; run absent-attribute absent-attribute "$R1"
              kept absent-attribute 1 "has 0 checks.x86_64-linux.sandbox-manifest attributes" ""
            }
            case_two-attributes() {
              seed -; run two-attributes two-attributes "$R2"
              kept two-attributes 1 "has 2 checks.x86_64-linux.sandbox-manifest attributes" ""
            }
            case_build-not-succeeded() {
              seed -; run build-not-succeeded build-failed "$R2"
              kept build-not-succeeded 1 "build 4063 has status failed, not succeeded" ""
            }
            case_missing-field() { seed -; run missing-field missing-field "$R2"; kept missing-field 1 "nixbot's answer has no Build.tree_hash" ""; }
            case_wrong-name() {
              seed -; run wrong-name wrong-name "$R2"
              kept wrong-name 1 "is not a sandbox-manifest-x86_64-linux store path" ""
            }
            case_bad-manifest() {
              seed -; run bad-manifest bad-manifest "$R2"
              kept bad-manifest 1 "names no store path of the form" ""
            }
            case_top-level-miss() {
              seed -; run top-level-miss reused "$R2" cache=cache-top
              kept top-level-miss 1 "the caches do not serve these paths:
              ${noContext home}" ""
            }
            case_deep-miss() {
              seed -; run deep-miss reused "$R2" cache=cache-deep
              kept deep-miss 1 "the caches do not serve these paths:
              ${noContext deep}" ""
            }
            case_manifest-not-served() {
              seed -; run manifest-not-served reused "$R2" cache=cache-manifest
              kept manifest-not-served 1 "$M is not served by the caches" ""
            }
            case_unlisted-key() {
              seed -; run unlisted-key reused "$R2" key=other-key
              kept unlisted-key 1 "does not verify against $TMPDIR/signers, so SANDBOX_POINTER_SIGNING_KEY is not a committed signer" ""
            }
            case_empty-signers() {
              seed -; run empty-signers reused "$R2" signers=signers-none
              kept empty-signers 1 "does not verify against $TMPDIR/signers-none" ""
            }
            case_two-signers() {
              seed -; run two-signers reused "$R2" key=other-key signers=signers-both
              written two-signers "$R2" "" "$M" signers-both
            }
            case_no-key() { seed -; run no-key reused "$R2" key=none; kept no-key 1 "SANDBOX_POINTER_SIGNING_KEY is not set" ""; }
            case_api-down() {
              seed -; run api-down reused "$R2" token=none api=http://127.0.0.1:9/reused
              kept api-down 1 "GET http://127.0.0.1:9/reused/api/repos/github/cameronraysmith/vanixiets/builds?page=1 failed" ""
            }
            case_fresh-build() { seed -; run fresh-build fresh "$R2"; written fresh-build "$R2" "" "$M"; }
            case_detail-other-id() {
              seed -; run detail-other-id detail-other-id "$R2"
              kept detail-other-id 1 "nixbot's build 4063 is not the listed build" ""
            }
            case_detail-other-tree() {
              seed -; run detail-other-tree detail-other-tree "$R2" token=none
              kept detail-other-tree 1 "build 4063's detail names another tree than its list entry" ""
            }
            case_cache-down() {
              seed -; run cache-down reused "$R2" subs=http://127.0.0.1:9
              kept cache-down 1 "$M is not served by the caches" ""
            }
            case_drv-manifest() {
              seed -; run drv-manifest drv-manifest "$R2"
              kept drv-manifest 1 "that is not a .drv" ""
            }
            case_child-environment() {
              seed -; rm -f recorded/*
              run child-environment reused "$R2" record=yes
              written child-environment "$R2" "" "$M"
              if ! ls recorded/git.* >/dev/null 2>&1 || ! ls recorded/nix-store.* >/dev/null 2>&1; then
                bad child-environment "no git or no nix-store environment was recorded"
                return
              fi
              if grep -lE '^(NIXBOT_ID_TOKEN_REQUEST_URL|NIXBOT_ID_TOKEN_REQUEST_TOKEN|NIXBOT_API_URL|NIXBOT_API_TOKEN|SANDBOX_POINTER_SIGNING_KEY)=' recorded/*; then
                bad child-environment "the child environments above hold a nixbot variable or the key"
              fi
              if grep -lF -e "$request_token" -e "$api_token" -e "$(sed -n 2p pointer-key)" recorded/*; then
                bad child-environment "the child environments above hold a token or a line of the key"
              fi
              grep -qs '^GIT_CONFIG_VALUE_0=X-Rehearsal: git-only$' recorded/git.* || bad child-environment "git lost its header"
              if grep -ls '^GIT_CONFIG_' recorded/nix-store.*; then
                bad child-environment "nix-store received git's configuration"
              fi
            }

            cases=(${
              lib.concatStringsSep " " [
                "claim-batch-tip"
                "fallback-batch-tip"
                "token-refused"
                "fast-forward-reused"
                "again"
                "superseded"
                "not-on-main"
                "cancelled-beside-succeeded"
                "merge-tree-record"
                "attached-other-tree"
                "beyond-bound"
                "no-record"
                "differing-paths"
                "same-path-twice"
                "failed-attribute"
                "absent-attribute"
                "two-attributes"
                "build-not-succeeded"
                "missing-field"
                "wrong-name"
                "bad-manifest"
                "top-level-miss"
                "deep-miss"
                "manifest-not-served"
                "unlisted-key"
                "empty-signers"
                "two-signers"
                "no-key"
                "api-down"
                "fresh-build"
                "detail-other-id"
                "detail-other-tree"
                "cache-down"
                "drv-manifest"
                "child-environment"
              ]
            })

            set +e
            prog=${lib.getExe programs.real}
            unwrapped=${programs.real.unwrapped}/bin/sandbox-pointer
            failed_cases=()
            for c in "''${cases[@]}"; do "case_$c"; done
            if [ ''${#failed_cases[@]} != 0 ]; then
              echo "the program failed: ''${failed_cases[*]}"
              exit 1
            fi
            echo "the program passed ''${#cases[@]} cases"

            ${lib.concatStrings (
              lib.mapAttrsToList (name: mutant: ''
                prog=${lib.getExe programs.${name}}
                unwrapped=${programs.${name}.unwrapped}/bin/sandbox-pointer
                failed_cases=()
                for c in ${lib.escapeShellArgs mutant.cases}; do "case_$c" >>"mutant-${name}.log"; done
                for c in ${lib.escapeShellArgs mutant.cases}; do
                  if [[ " ''${failed_cases[*]} " != *" $c "* ]]; then
                    cat "mutant-${name}.log"
                    echo "mutant ${name} passed case $c"
                    exit 1
                  fi
                done
                echo "mutant ${name} failed ${lib.concatStringsSep ", " mutant.cases}:"
                grep '^FAILED' "mutant-${name}.log" | sed 's/^/  /'
              '') mutants
            )}
            touch $out
          '';
    };
}
