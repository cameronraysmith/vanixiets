# checks.x86_64-linux.omp-fastembed-runtime: omp's own embed worker, run
# unwrapped (no LD_LIBRARY_PATH) from the omp the home installs, must load
# pkgs/by-name/omp-fastembed-runtime linked at its homeTarget and embed with
# it, installing nothing. Without the link it must try to install at the
# package's versionKey from the package's package.json, which a closed
# registry refuses. Three mutants (a link at another key, the unpatched
# install, an edited package.json) must each fail with their own message.
# x86_64-linux only, as is the package.
{ inputs, lib, ... }:
{
  perSystem =
    {
      self',
      pkgs,
      system,
      ...
    }:
    lib.mkIf (system == "x86_64-linux") {
      testSizes.checks.omp-fastembed-runtime = {
        class = "medium";
        measured = false;
      };
      checks.omp-fastembed-runtime =
        let
          omp = inputs.llm-agents.packages.${system}.omp;
          runtime = self'.packages.omp-fastembed-runtime;
          refused = "ConnectionRefused downloading package manifest";
        in
        pkgs.runCommand "omp-fastembed-runtime"
          {
            nativeBuildInputs = [ pkgs.jq ];
            meta.description = "omp's embed worker loads omp-fastembed-runtime at its key and embeds with it, and installs omp's manifest without it";
          }
          ''
            failed=0
            fail() {
              echo "FAIL: $*" >&2
              failed=1
            }
            root=${dirOf runtime.homeTarget}

            # Sends init and embed to omp's embed worker in HOME $1 and keeps
            # each reply in $1. A closed registry makes any install fail.
            worker() {
              local call to from pid reply
              call='"model":"${runtime.modelId}","cacheDir":"${runtime.model}"'
              coproc w {
                exec env -i HOME="$1" BUN_CONFIG_REGISTRY=http://127.0.0.1:9 \
                  ${omp}/lib/omp/omp __omp_worker_mnemopi_embed 2>"$1/stderr"
              }
              to=''${w[1]} from=''${w[0]} pid=$w_PID
              printf '%s\n' "{\"type\":\"init\",\"id\":\"1\",$call}" >&"$to"
              read -r -t 60 -u "$from" reply || reply='{"type":"timeout"}'
              printf '%s\n' "$reply" >"$1/init"
              printf '%s\n' "{\"type\":\"embed\",\"id\":\"2\",$call,\"texts\":[\"alpha\",\"beta\"]}" >&"$to"
              read -r -t 60 -u "$from" reply || reply='{"type":"timeout"}'
              printf '%s\n' "$reply" >"$1/embed"
              exec {to}>&-
              wait "$pid" 2>/dev/null || true
            }
            home() {
              mkdir -p "$TMPDIR/$1/$root"
              echo "$TMPDIR/$1"
            }
            embeds() {
              jq -e '.type == "ready"' "$1/init" >/dev/null || {
                echo "init: $(head -c 4000 "$1/init")"
                return 1
              }
              jq -e '.type == "vectors" and (.vectors | length) == 2 and all(.vectors[]; length == 384)' \
                "$1/embed" >/dev/null || {
                echo "embed: $(head -c 4000 "$1/embed")"
                return 1
              }
              local entries
              entries=$(ls -A "$1/$root")
              [ "$entries" = ${lib.escapeShellArg runtime.versionKey} ] || {
                echo "omp left $(echo $entries) in $root"
                return 1
              }
            }
            refused() {
              jq -e --arg m ${lib.escapeShellArg refused} '.type == "error" and (.error | contains($m))' \
                "$1/init" >/dev/null || {
                echo "init: $(head -c 4000 "$1/init")"
                return 1
              }
            }
            ompKey() {
              find "$1/$root" -mindepth 1 -maxdepth 1 -type d -printf '%f\n'
            }
            matchesKey() {
              local key
              key=$(ompKey "$1")
              [ "$key" = ${lib.escapeShellArg runtime.versionKey} ] || {
                echo "omp ${omp.version} keys the runtime '$key', the package '${runtime.versionKey}'"
                return 1
              }
            }
            matchesManifest() {
              diff -u "$2" "$1/$root/$(ompKey "$1")/package.json" || {
                echo "omp ${omp.version} writes a different runtime package.json"
                return 1
              }
            }
            rejects() {
              local mutant=$1 expected=$2 msg
              shift 2
              if msg=$("$@" 2>&1); then
                fail "mutant $mutant: accepted"
              elif [[ $msg != *"$expected"* ]]; then
                fail "mutant $mutant: rejected without '$expected': $msg"
              else
                echo "mutant $mutant: rejected with '$expected'"
              fi
            }

            linked=$(home linked)
            ln -s ${runtime} "$linked/${runtime.homeTarget}"
            worker "$linked"
            msg=$(embeds "$linked") || fail "omp did not embed with the runtime at ${runtime.homeTarget}: $msg"

            unlinked=$(home unlinked)
            worker "$unlinked"
            msg=$(refused "$unlinked") || fail "omp's install did not fail at the closed registry: $msg"
            msg=$(matchesKey "$unlinked") || fail "$msg"
            msg=$(matchesManifest "$unlinked" ${runtime}/package.json) || fail "$msg"

            wrongKey=$(home wrong-key)
            ln -s ${runtime} "$wrongKey/$root/fastembed-0.0.0_transitive-ort"
            worker "$wrongKey"
            rejects wrong-key ${lib.escapeShellArg refused} embeds "$wrongKey"
            msg=$(matchesKey "$wrongKey") || fail "mutant wrong-key: $msg"

            unpatched=$(home unpatched)
            ln -s ${runtime.installed} "$unpatched/${runtime.homeTarget}"
            worker "$unpatched"
            rejects unpatched "libstdc++.so.6: cannot open shared object file" embeds "$unpatched"

            jq '.dependencies.fastembed = "0.0.0"' ${runtime}/package.json >"$TMPDIR/edited.json"
            rejects edited-manifest "writes a different runtime package.json" \
              matchesManifest "$unlinked" "$TMPDIR/edited.json"

            [ "$failed" = 0 ]
            touch $out
          '';
    };
}
