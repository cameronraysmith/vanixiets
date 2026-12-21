# checks.x86_64-linux.darwin-machine-key-guard: the darwin machine-key guard
# (flake.lib.darwinMachineKeyGuard, run by the .#darwin app before activation)
# decides on a key file inside a directory the user cannot traverse, which is
# how clan's upload leaves /var/lib/sops-nix (root-only, 0700).
#
# The build user stands in for the unprivileged operator: the fixture directory
# is chmod 000, so the user cannot see the key file, and a stub `sudo` opens it
# for the duration of the command it runs, standing in for root. The stub logs
# its arguments, so the check also confirms a dry run uses `sudo -n` and a real
# run plain `sudo`. The guard's logic is platform-independent shell, so the
# check runs on x86_64-linux only, where nixbot builds.
{ config, lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks = {
        darwin-machine-key-guard.class = "small";
      };
      checks.darwin-machine-key-guard =
        pkgs.runCommand "darwin-machine-key-guard"
          {
            nativeBuildInputs = [
              (config.flake.lib.darwinMachineKeyGuard pkgs)
              pkgs.age
            ];
          }
          ''
            set -uo pipefail
            cd "$TMPDIR"
            fail() { echo "FAIL: $*"; exit 1; }

            mkdir -p root bin
            # A classical key for the cases on one identity; the guard
            # compares public keys as strings, whatever their kind.
            age-keygen -pq=false -o root/key.txt 2>/dev/null
            expected=$(age-keygen -y root/key.txt)
            other=$(age-keygen -pq=false 2>/dev/null | age-keygen -y)
            chmod 000 root
            export MACHINE_KEY_FILE=$TMPDIR/root/key.txt

            # Control: the fixture really hides the file from the user. The old
            # guard decided existence with this unprivileged test, so it reported
            # "missing" for a present, matching key; that is the mutant this
            # fixture must catch.
            if [ -e "$MACHINE_KEY_FILE" ]; then fail "fixture: the key file is visible to the user"; fi
            echo "mutant (unprivileged existence test) reports missing, as the old guard did"

            # Stub sudo: open the directory for the command, log the arguments.
            cat > bin/sudo <<EOF
            #!${pkgs.runtimeShell}
            echo "\$*" >> $TMPDIR/sudo.log
            [ -n "\''${SUDO_FAIL:-}" ] && exit 1
            [ "\$1" = -n ] && shift
            chmod 700 $TMPDIR/root
            "\$@"; rc=\$?
            chmod 000 $TMPDIR/root
            exit \$rc
            EOF
            chmod +x bin/sudo
            export PATH=$TMPDIR/bin:$PATH

            # 1. Present and matching in a root-only directory: pass.
            : > sudo.log
            machine-key-guard argentum "$expected" 2> out || fail "matching key in a root-only directory was refused: $(cat out)"
            grep -q '^true$' sudo.log || fail "real run did not use plain sudo"
            echo "case matching-root-only: passes"

            # 2. Dry run uses sudo -n.
            : > sudo.log
            machine-key-guard argentum "$expected" --dry 2> out || fail "dry run refused a matching key: $(cat out)"
            grep -q '^-n true$' sudo.log || fail "dry run did not use sudo -n"
            if grep -qx 'true' sudo.log; then fail "dry run used plain sudo"; fi
            echo "case dry-uses-sudo-n: passes"

            # 3. Different key: fails, naming both public keys.
            if machine-key-guard argentum "$other" 2> out; then fail "a different key was accepted"; fi
            grep -q "found:    $expected" out && grep -q "expected: $other" out || fail "mismatch message lacks the keys: $(cat out)"
            echo "case mismatch: fails as expected"

            # 4. Absent in a root-only directory: fails with "missing".
            chmod 700 root; mv root/key.txt root/key.bak; chmod 000 root
            if machine-key-guard argentum "$expected" 2> out; then fail "an absent key was accepted"; fi
            grep -q 'found:    missing' out || fail "absent key not reported missing: $(cat out)"
            grep -qF 'just host update-ask argentum' out && grep -qF 'with-root-key clan vars upload argentum --directory "$dir"' out \
              || fail "remedy not named: $(cat out)"
            if grep -qF 'fleet-deploy' out; then fail "the remedy names the fleet deployer, which uploads no key: $(cat out)"; fi
            if machine-key-guard stibnite "$expected" 2> out; then fail "an absent key was accepted"; fi
            grep -qF 'with-root-key clan vars upload stibnite --directory "$dir"' out || fail "stibnite's remedy not named: $(cat out)"
            chmod 700 root; mv root/key.bak root/key.txt; chmod 000 root
            echo "case missing: fails as expected"

            # 5. sudo cannot run: fails closed and says so.
            if SUDO_FAIL=1 machine-key-guard argentum "$expected" --dry 2> out; then fail "unchecked key was accepted"; fi
            grep -q 'found:    not checked' out || fail "sudo failure not reported: $(cat out)"
            echo "case sudo-unavailable: fails closed"

            # 6. A readable key file is read directly, without sudo.
            chmod 700 root
            : > sudo.log
            machine-key-guard argentum "$expected" 2> out || fail "readable matching key refused: $(cat out)"
            [ ! -s sudo.log ] || fail "sudo used for a readable file"
            echo "case readable: passes without sudo"

            # 7. Two identities, the post-quantum one first and expected: pass.
            age-keygen -pq -o pq.txt 2>/dev/null
            age-keygen -pq -o pq2.txt 2>/dev/null
            pq=$(age-keygen -y pq.txt)
            cp root/key.txt old.txt
            cat pq.txt old.txt > root/key.txt
            machine-key-guard argentum "$pq" 2> out || fail "a post-quantum key followed by the key it replaced was refused: $(cat out)"
            echo "case post-quantum-then-earlier: passes"

            # 8. The same file, with the earlier key expected: fails.
            if machine-key-guard argentum "$expected" 2> out; then fail "the second identity was accepted as the machine key"; fi
            grep -q "expected: $expected" out || fail "mismatch message lacks the expected key: $(cat out)"
            echo "case earlier-key-expected: fails as expected"

            # 9. The earlier key first: fails, whichever of the two is expected.
            cat old.txt pq.txt > root/key.txt
            if machine-key-guard argentum "$pq" 2> out; then fail "a post-quantum key in second place was accepted"; fi
            if machine-key-guard argentum "$expected" 2> out; then fail "a classical key followed by another identity was accepted"; fi
            echo "case earlier-key-first: fails as expected"

            # 10. A third identity: fails.
            cat pq.txt old.txt pq2.txt > root/key.txt
            if machine-key-guard argentum "$pq" 2> out; then fail "a key file of three identities was accepted"; fi
            echo "case three-identities: fails as expected"

            # 11. Another post-quantum key in first place: fails.
            cat pq2.txt old.txt > root/key.txt
            if machine-key-guard argentum "$pq" 2> out; then fail "another post-quantum key in first place was accepted"; fi
            echo "case other-post-quantum-first: fails as expected"

            # 12. The post-quantum key alone: pass.
            cp pq.txt root/key.txt
            machine-key-guard argentum "$pq" 2> out || fail "a post-quantum key alone was refused: $(cat out)"
            echo "case post-quantum-alone: passes"

            touch "$out"
          '';
    };
}
