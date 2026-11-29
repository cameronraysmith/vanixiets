# checks.x86_64-linux.vanixiets-secrets: pkgs/by-name/vanixiets-secrets run
# with stub `bw`, `sops` and `gh` in a scratch repository, under strace.
#
# - provision-bridge-key: the age key ssh-to-age derives from a fixture SSH key
#   reaches sops on stdin (the stub writes its digest as the "ciphertext"), and
#   neither it nor the SSH key appears on any exec's argv or environment or in
#   any file under the repository, HOME or TMPDIR; when sops fails, the
#   previous target is unchanged and the program exits non-zero
#   (secret-custody-interface).
# - check: prints the GITHUB variable names shared.yaml sets, never a value.
# - ghsecrets: each value reaches gh on stdin, never its argv, with the
#   repository from GH_REPO and GITHUB_TOKEN unset.
# - show, validate, update-all-keys: the files they hand to sops.
#
# Negative controls: mutants that pass the derived key on argv or tee it to
# disk, print values from check, or pass a value to gh as --body, must each be
# caught.
{ lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    lib.mkIf (system == "x86_64-linux") {
      # nixbot: 0 runs, too few to class
      testSizes.checks.vanixiets-secrets = {
        class = "medium";
        measured = false;
      };
      checks.vanixiets-secrets =
        let
          stubSops = pkgs.writeShellApplication {
            name = "sops";
            runtimeInputs = [
              pkgs.bash
              pkgs.coreutils
            ];
            text = ''
              case "$1" in
                encrypt)
                  if [ -n "''${STUB_SOPS_FAIL:-}" ]; then
                    cat >/dev/null
                    exit 1
                  fi
                  digest=$(sha256sum | cut -d' ' -f1)
                  printf '{"data":"%s","sops":{"age":[{"recipient":"age1fixture"}]}}\n' "$digest"
                  ;;
                -d)
                  case "$2" in
                    *bad.yaml) echo "stub sops: cannot decrypt $2" >&2; exit 1 ;;
                    *) echo "decrypted $2" ;;
                  esac
                  ;;
                exec-env)
                  set -a
                  # shellcheck source=/dev/null
                  . "$STUB_SOPS_ENV"
                  set +a
                  exec bash -c "$3"
                  ;;
                updatekeys) echo "$*" >>"$STUB_LOG" ;;
                *) echo "stub sops: unexpected $*" >&2; exit 64 ;;
              esac
            '';
          };
          stubBw = pkgs.writeShellApplication {
            name = "bw";
            runtimeInputs = [ pkgs.coreutils ];
            text = ''
              [ -n "''${BW_SESSION:-}" ] || exit 1
              [ "$1 $2" = "get item" ] || exit 64
              [ "$3" = "sops-fixture-user-ssh" ] || { echo "Not found." >&2; exit 1; }
              cat "$STUB_BW_ITEM"
            '';
          };
          stubGh = pkgs.writeShellApplication {
            name = "gh";
            runtimeInputs = [ pkgs.coreutils ];
            text = ''
              case "$1 $2" in
                "secret list") echo "gh secret list $3 $4" ;;
                "secret set")
                  digest=$(sha256sum | cut -d' ' -f1)
                  echo "set $3 repo=''${GH_REPO:-} token=''${GITHUB_TOKEN:+present} stdin=$digest" >>"$STUB_LOG"
                  ;;
                *) echo "stub gh: unexpected $*" >&2; exit 64 ;;
              esac
            '';
          };
          secrets = pkgs.callPackage ../../pkgs/by-name/vanixiets-secrets/package.nix {
            bitwarden-cli = stubBw;
            sops = stubSops;
            gh = stubGh;
          };
          script = builtins.readFile ../../pkgs/by-name/vanixiets-secrets/vanixiets-secrets.sh;
          mutant =
            name: from: to:
            let
              text = builtins.replaceStrings [ from ] [ to ] script;
            in
            lib.throwIf (text == script)
              "vanixiets-secrets mutant ${name}: its pattern no longer matches the script"
              (lib.getExe (secrets.withScript text));
          derivePipe = "    | ssh-to-age -private-key \\\n";
          leakArgv = mutant "argv" derivePipe "    | ssh-to-age -private-key | xargs printf '%s\\n' \\\n";
          leakDisk = mutant "disk" derivePipe "    | ssh-to-age -private-key | tee leaked \\\n";
          leakValues = mutant "values" "keys[]" "to_entries[] | .key + .value";
          leakBody =
            mutant "body" ''printf %s \"\$$name\" | gh secret set $name''
              ''gh secret set $name --body \"\$$name\"'';
        in
        pkgs.runCommand "vanixiets-secrets"
          {
            nativeBuildInputs = [
              pkgs.jq
              pkgs.openssh
              pkgs.ssh-to-age
              pkgs.strace
            ];
            meta.description = "vanixiets-secrets keeps the derived age key and secret values off argv and disk, with stub bw, sops and gh";
          }
          ''
            set -u
            fail() { echo "vanixiets-secrets: $*" >&2; exit 1; }
            good=${lib.getExe secrets}
            work=$TMPDIR/work
            mkdir -p "$work/fixture" "$work/expect" "$work/traces"
            export STUB_LOG=$work/stub.log STUB_BW_ITEM=$work/fixture/item.json STUB_SOPS_ENV=$work/fixture/shared.env

            ssh-keygen -q -t ed25519 -N "" -C fixture -f "$work/fixture/id"
            jq -n --rawfile priv "$work/fixture/id" --rawfile pub "$work/fixture/id.pub" \
              '{sshKey: {privateKey: $priv, publicKey: $pub}}' >"$STUB_BW_ITEM"
            ssh-to-age -private-key -i "$work/fixture/id" >"$work/expect/age-key"
            grep -q '^AGE-SECRET-KEY-' "$work/expect/age-key" || fail "fixture: ssh-to-age derived no age key"
            key_digest=$(sha256sum <"$work/expect/age-key" | cut -d' ' -f1)
            # The derived key and a body line of the SSH private key.
            { cat "$work/expect/age-key"; sed -n 2p "$work/fixture/id"; } | grep -v '^$' >"$work/expect/key-patterns"
            public=$(ssh-to-age -i "$work/fixture/id.pub")

            v_gh=$(echo gh | sha256sum | cut -c1-40)
            v_app=$(echo app | sha256sum | cut -c1-40)
            v_cachix=$(echo cachix | sha256sum | cut -c1-40)
            v_ff=$(echo ff | sha256sum | cut -c1-40)
            v_note=$(echo note | sha256sum | cut -c1-40)
            {
              printf 'GITHUB_TOKEN=%s\n' "$v_gh"
              printf 'GITHUB_APP_ID=%s\n' "$v_app"
              printf 'CACHIX_AUTH_TOKEN=%s\n' "$v_cachix"
              printf 'FAST_FORWARD_PAT=%s\n' "$v_ff"
              printf 'NOTE=GITHUB-%s\n' "$v_note"
            } >"$STUB_SOPS_ENV"
            printf '%s\n' "$v_gh" "$v_app" "$v_cachix" "$v_ff" "$v_note" >"$work/expect/value-patterns"

            fresh() {
              rm -rf "$work/repo" "$work/tmp" "$work/home" "$STUB_LOG"
              mkdir -p "$work/repo/secrets/bridge" "$work/tmp" "$work/home"
            }
            # traced <trace> <strace flags...> -- <program> <args...>, in the scratch repository.
            traced() {
              local trace=$1 flags=()
              shift
              while [ "$1" != -- ]; do flags+=("$1"); shift; done
              shift
              (cd "$work/repo" && HOME=$work/home TMPDIR=$work/tmp \
                strace -f "''${flags[@]}" -s 1048576 -e trace=execve -o "$trace" "$@")
            }
            # key_leaks <trace>: prints where the derived or SSH key appeared; status 0 when it did.
            key_leaks() {
              local where=""
              grep -qFf "$work/expect/key-patterns" "$1" && where="$where exec-argv-or-environment"
              grep -rqFf "$work/expect/key-patterns" "$work/repo" "$work/tmp" "$work/home" && where="$where file"
              [ -n "$where" ] && echo "$where"
            }

            # provision <program> <trace>: a provision-bridge-key run with BW_SESSION set.
            provision() {
              fresh
              BW_SESSION=fixture-session traced "$2" -v -- "$1" provision-bridge-key fixture >"$work/out" 2>&1
            }

            provision "$good" "$work/traces/good" || { cat "$work/out" >&2; fail "provision-bridge-key failed with stubs"; }
            grep -qF '["sops", "encrypt", "--filename-override", "secrets/bridge/fixture-age-key.enc", "--input-type", "binary", "--output-type", "binary", "/dev/stdin"]' "$work/traces/good" \
              || fail "provision-bridge-key: strace recorded no sops encrypt reading stdin"
            jq -e --arg d "$key_digest" '.data == $d and (.sops.age | length > 0)' "$work/repo/secrets/bridge/fixture-age-key.enc" >/dev/null \
              || fail "provision-bridge-key: sops did not receive the derived key on stdin, or the target is not its output"
            [ "$(tail -n 1 "$work/out")" = "$public" ] || fail "provision-bridge-key: last line is not the age public key"
            [ -z "$(ls -A "$work/tmp")" ] || fail "provision-bridge-key: left files in TMPDIR"
            if where=$(key_leaks "$work/traces/good"); then fail "provision-bridge-key: the key leaked to:$where"; fi

            fresh
            echo previous >"$work/repo/secrets/bridge/fixture-age-key.enc"
            if (cd "$work/repo" && HOME=$work/home TMPDIR=$work/tmp BW_SESSION=fixture-session STUB_SOPS_FAIL=1 \
              "$good" provision-bridge-key fixture >"$work/out" 2>&1); then
              fail "provision-bridge-key: exited 0 although sops failed"
            fi
            [ "$(cat "$work/repo/secrets/bridge/fixture-age-key.enc")" = previous ] || fail "provision-bridge-key: a failed sops changed the target"
            [ -z "$(ls -A "$work/tmp")" ] || fail "provision-bridge-key: a failed sops left files in TMPDIR"
            if grep -rq 'AGE-SECRET-KEY-' "$work/repo"; then fail "provision-bridge-key: a failed sops left an age key under the repository"; fi

            fresh
            if (cd "$work/repo" && HOME=$work/home TMPDIR=$work/tmp "$good" provision-bridge-key fixture >"$work/out" 2>&1); then
              fail "provision-bridge-key: exited 0 without BW_SESSION"
            fi

            for m in argv:${leakArgv} disk:${leakDisk}; do
              provision "''${m#*:}" "$work/traces/''${m%%:*}" || true
              key_leaks "$work/traces/''${m%%:*}" >/dev/null || fail "negative control: the ''${m%%:*} mutant's leak went undetected"
            done

            # check_ok <program>: check prints the GITHUB names only.
            check_ok() {
              fresh
              (cd "$work/repo" && "$1" check >"$work/out" 2>&1) || return 1
              printf '%s\n' 'GITHUB_APP_ID=***REDACTED***' 'GITHUB_TOKEN=***REDACTED***' | diff - "$work/out" >&2 || return 1
              ! grep -qFf "$work/expect/value-patterns" "$work/out"
            }
            check_ok "$good" || fail "check: did not print exactly the GITHUB names, or printed a value"
            if check_ok ${leakValues} 2>/dev/null; then fail "negative control: the values mutant of check went undetected"; fi

            # ghsecrets_ok <program> <trace>: values reach gh on stdin only.
            ghsecrets_ok() {
              fresh
              traced "$2" -- "$1" ghsecrets owner/fixture >"$work/out" 2>&1 || return 1
              printf '%s\n' 'gh secret list --repo owner/fixture' 'gh secret list --repo owner/fixture' | diff - "$work/out" >&2 || return 1
              {
                echo "set CACHIX_AUTH_TOKEN repo=owner/fixture token= stdin=$(printf %s "$v_cachix" | sha256sum | cut -d' ' -f1)"
                echo "set FAST_FORWARD_PAT repo=owner/fixture token= stdin=$(printf %s "$v_ff" | sha256sum | cut -d' ' -f1)"
              } | diff - "$STUB_LOG" >&2 || return 1
              ! grep -qFf "$work/expect/value-patterns" "$2"
            }
            ghsecrets_ok "$good" "$work/traces/ghsecrets" || fail "ghsecrets: a value missed gh's stdin, reached an argv, or kept GITHUB_TOKEN"
            if ghsecrets_ok ${leakBody} "$work/traces/body" 2>/dev/null; then fail "negative control: the body mutant of ghsecrets went undetected"; fi

            fresh
            for f in shared.yaml test.yaml bad.yaml .sops.yaml bridge/x-age-key.enc notes.txt; do
              echo fixture >"$work/repo/secrets/$f"
            done
            (cd "$work/repo" && "$good" show) >"$work/out"
            printf '%s\n' 'decrypted secrets/shared.yaml' 'decrypted secrets/test.yaml' | diff - "$work/out" || fail "show: wrong files decrypted"
            (cd "$work/repo" && "$good" validate) >"$work/out"
            printf '%s\n' 'Testing: secrets/bad.yaml' '  ⊘ Failed' 'Testing: secrets/shared.yaml' '  ● Valid' \
              'Testing: secrets/test.yaml' '  ● Valid' | diff - "$work/out" || fail "validate: wrong files or verdicts"
            (cd "$work/repo" && "$good" update-all-keys)
            sed 's#//*#/#g' "$STUB_LOG" | sort >"$work/out"
            printf 'updatekeys -y secrets/%s\n' bad.yaml bridge/x-age-key.enc shared.yaml test.yaml | diff - "$work/out" \
              || fail "update-all-keys: wrong files re-keyed"

            if "$good" >/dev/null 2>&1; then fail "no subcommand: exited 0"; fi
            touch "$out"
          '';
    };
}
