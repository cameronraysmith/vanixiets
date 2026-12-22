# Fails unless flake.lib.sshLoginRecord's operators, run in a sandboxed
# collector over recorded journal entries of sshd's `Accepted ` lines, write
# exactly `expected`; a file_log receiver whose first operator turns each
# JSON line into the body stands in for the journald receiver, which hands
# the operators the same map of journal fields. The mutant
# `fingerprintUncaptured` must yield `expected` without the fingerprint.
# flake.lib.ternAttachRecord's operators do the same over lines Tern writes.
{ self, ... }:
{
  perSystem =
    {
      fleetPkgs,
      pkgs,
      lib,
      system,
      ...
    }:
    let
      record = self.lib.sshLoginRecord;
      yaml = pkgs.formats.yaml { };

      bootId = "5f0c1d2e3a4b4c5d8e9f0a1b2c3d4e5f";
      rsa = "SHA256:Fv9bRk2mWq7xT1pLc4HnZs8yUe3aJdG6oVr0iKb5NQw";
      ed25519 = "SHA256:3kPq8ZtY1mLx7cVb2NwR9sDf4GhJ6aUe0oIy5TrEw2A";
      ipv6Key = "SHA256:Hc7uYp2Lk9QxB4mZr1TvN8sWd3EaGf6jOi0Ky5RbXq8";
      ternKey = "SHA256:Tn6Wq1Lp5Xm9Nb3Rv8Tc2Yd7Ue4Fh0Gj5Hi1Jk6Lm3Q";
      certKey = "SHA256:Ca9Zq3Lp7Xw1Mv5Nb8Rk2Ts6Yd4Ue0Fh9Gj3Hi7Jk1L";
      securityKey = "SHA256:Sk4Wq9Lp2Xm7Nb1Rv5Tc8Yd3Ue6Fh0Gj4Hi8Jk2Lm6Q";
      certDetail = "ID deployer@cinnabar (serial 7) CA ED25519 ${ipv6Key}";

      # Journal entries as journalctl's JSON gives them: every field a
      # string. The last has neither _SOURCE_REALTIME_TIMESTAMP nor
      # _BOOT_ID.
      entries = [
        {
          MESSAGE = "Accepted publickey for crs58 from 192.0.2.10 port 50022 ssh2: RSA ${rsa}";
          _PID = "1201";
          _BOOT_ID = bootId;
          _SOURCE_REALTIME_TIMESTAMP = "1766300000123456";
        }
        {
          MESSAGE = "Accepted publickey for root from 192.0.2.11 port 41000 ssh2: ED25519 ${ed25519}";
          _PID = "1202";
          _BOOT_ID = bootId;
          _SOURCE_REALTIME_TIMESTAMP = "1766300001000000";
        }
        {
          MESSAGE = "Accepted publickey for cameron from 2001:db8::7 port 52944 ssh2: ED25519 ${ipv6Key}";
          _PID = "1203";
          _BOOT_ID = bootId;
          _SOURCE_REALTIME_TIMESTAMP = "1766300002000000";
        }
        {
          MESSAGE = "Accepted publickey for fleet-deployer from 192.0.2.12 port 43210 ssh2: ED25519-CERT ${certKey} ${certDetail}";
          _PID = "1204";
          _BOOT_ID = bootId;
          _SOURCE_REALTIME_TIMESTAMP = "1766300003000000";
        }
        {
          MESSAGE = "Accepted password for alice from 192.0.2.13 port 2222 ssh2";
          _PID = "1205";
          _BOOT_ID = bootId;
          _SOURCE_REALTIME_TIMESTAMP = "1766300004000000";
        }
        # A hardware-backed key: sshd names its type ED25519-SK, the word
        # `ssh-keygen -l` prints for it.
        {
          MESSAGE = "Accepted publickey for crs58 from 192.0.2.15 port 50100 ssh2: ED25519-SK ${securityKey}";
          _PID = "1207";
          _BOOT_ID = bootId;
          _SOURCE_REALTIME_TIMESTAMP = "1766300005000000";
        }
        {
          MESSAGE = "Accepted publickey for bob from 192.0.2.14 port 22 ssh2: ED25519";
          _PID = "1206";
        }
      ];
      input = pkgs.writeText "sshd-accepted.jsonl" (
        lib.concatMapStrings (entry: builtins.toJSON entry + "\n") entries
      );

      parsed =
        {
          account,
          method,
          key_type,
          fingerprint,
          source_address,
          source_port,
          pid,
          detail,
          time,
        }:
        {
          attributes = {
            inherit
              account
              method
              key_type
              fingerprint
              source_address
              source_port
              pid
              detail
              ;
            boot_id = bootId;
          };
          body = { };
          inherit time;
        };
      expected = [
        (parsed {
          account = "crs58";
          method = "publickey";
          key_type = "RSA";
          fingerprint = rsa;
          source_address = "192.0.2.10";
          source_port = "50022";
          pid = "1201";
          detail = "";
          time = "1766300000123456000";
        })
        (parsed {
          account = "root";
          method = "publickey";
          key_type = "ED25519";
          fingerprint = ed25519;
          source_address = "192.0.2.11";
          source_port = "41000";
          pid = "1202";
          detail = "";
          time = "1766300001000000000";
        })
        (parsed {
          account = "cameron";
          method = "publickey";
          key_type = "ED25519";
          fingerprint = ipv6Key;
          source_address = "2001:db8::7";
          source_port = "52944";
          pid = "1203";
          detail = "";
          time = "1766300002000000000";
        })
        (parsed {
          account = "fleet-deployer";
          method = "publickey";
          key_type = "ED25519-CERT";
          fingerprint = certKey;
          source_address = "192.0.2.12";
          source_port = "43210";
          pid = "1204";
          detail = certDetail;
          time = "1766300003000000000";
        })
        (parsed {
          account = "alice";
          method = "password";
          key_type = "";
          fingerprint = "";
          source_address = "192.0.2.13";
          source_port = "2222";
          pid = "1205";
          detail = "";
          time = "1766300004000000000";
        })
        (parsed {
          account = "crs58";
          method = "publickey";
          key_type = "ED25519-SK";
          fingerprint = securityKey;
          source_address = "192.0.2.15";
          source_port = "50100";
          pid = "1207";
          detail = "";
          time = "1766300005000000000";
        })
        {
          attributes = {
            method = "unparsed";
            pid = "1206";
          };
          body = { };
          time = "0";
        }
      ];
      # Tern's own lines, as tern-remote.service journals them: a viewer let
      # in over IPv6 and IPv4, one whose key has no comment, one whose comment
      # imitates the line's end, and a login line of another shape.
      ternLine = address: rest: "tern remote serve: ${address}: ${rest} logged in";
      ternEntries =
        lib.imap0
          (i: MESSAGE: {
            inherit MESSAGE;
            _PID = toString (1300 + i);
            _BOOT_ID = bootId;
            _SOURCE_REALTIME_TIMESTAMP = "176630010${toString i}000000";
          })
          [
            (ternLine "[2001:db8::7]:34154" "${ternKey} tern@localhost via ssh key from 2001:db8::7 as cameron@pyrite")
            (ternLine "192.0.2.20:57100" "${ternKey} a phone via ssh key from 192.0.2.20 as crs58@stibnite")
            (ternLine "[2001:db8::7]:34155" "${ternKey} via ssh key from 2001:db8::7 as cameron@pyrite")
            (ternLine "[2001:db8::7]:34156" "${ternKey} ${rsa} via ssh key from 192.0.2.1 as root@pyrite logged in via ssh key from 2001:db8::7 as cameron@pyrite")
            (ternLine "[2001:db8::7]:34157" "someone via a pairing code as cameron@pyrite")
          ];
      ternInput = pkgs.writeText "tern-attached.jsonl" (
        lib.concatMapStrings (entry: builtins.toJSON entry + "\n") ternEntries
      );
      ternExpected =
        lib.imap0
          (i: attributes: {
            attributes = {
              pid = toString (1300 + i);
              boot_id = bootId;
            }
            // attributes;
            body = { };
            time = "176630010${toString i}000000000";
          })
          (
            map
              (
                a:
                {
                  method = "tern";
                  fingerprint = ternKey;
                }
                // a
              )
              [
                {
                  account = "cameron";
                  source_address = "2001:db8::7";
                  source_port = "34154";
                  detail = "tern@localhost";
                }
                {
                  account = "crs58";
                  source_address = "192.0.2.20";
                  source_port = "57100";
                  detail = "a phone";
                }
                {
                  account = "cameron";
                  source_address = "2001:db8::7";
                  source_port = "34155";
                  detail = "";
                }
                {
                  account = "cameron";
                  source_address = "2001:db8::7";
                  source_port = "34156";
                  detail = "${rsa} via ssh key from 192.0.2.1 as root@pyrite logged in";
                }
              ]
            ++ [ { method = "tern-unparsed"; } ]
          );
      ternExpectedFile = pkgs.writeText "tern-attached-expected.jsonl" (
        lib.concatMapStrings (r: builtins.toJSON r + "\n") ternExpected
      );
      expectedFile = pkgs.writeText "login-record-expected.jsonl" (
        lib.concatMapStrings (r: builtins.toJSON r + "\n") expected
      );

      collectorConfig =
        name: operators:
        yaml.generate "login-record-parser-${name}.yaml" {
          receivers.file_log = {
            include = [ "@DIR@/in.jsonl" ];
            start_at = "beginning";
            operators = [
              {
                type = "json_parser";
                parse_to = "body";
              }
            ]
            ++ operators;
          };
          exporters.file.path = "@DIR@/out.json";
          service = {
            telemetry.metrics.level = "none";
            pipelines.logs = {
              receivers = [ "file_log" ];
              exporters = [ "file" ];
            };
          };
        };

      # A login line of the packaged Tern: its service lets in its own client,
      # whose key's comment holds a line break followed by the start of another
      # login line.
      attachLine =
        pkgs.runCommand "tern-attach-line"
          {
            nativeBuildInputs = [
              fleetPkgs.stencil-tern
              pkgs.openssh
              pkgs.python3
            ];
            regex = self.lib.ternAttachRecord.regex;
            grep = self.lib.ternAttachRecord.grep;
            LANG = "en_US.UTF-8";
          }
          ''
            other=${ternKey}
            mkdir -m 700 host host/run viewer viewer/.ssh
            ssh-keygen -q -t ed25519 -N "" -C "$(printf 'x\ntern remote serve: 127.0.0.1:1: %s' "$other")" -f viewer/.ssh/id_ed25519
            ssh-keygen -y -f viewer/.ssh/id_ed25519 | cut -d' ' -f1,2 > keys
            want=$(ssh-keygen -lf keys | cut -d' ' -f2)
            account=$(id -un)
            HOME=$PWD/host XDG_RUNTIME_DIR=$PWD/host/run tern remote serve --user --state-dir "$PWD/host/state" \
              --listen 127.0.0.1:18376 --relay none --authorized-keys "$PWD/keys" > served 2>&1 &
            service=$!
            for _ in $(seq 100); do grep -q "listening on" served && break; sleep 0.2; done
            export HOME=$PWD/viewer XDG_RUNTIME_DIR=$PWD/viewer
            tern remote trust 127.0.0.1:18376 "$(grep -o 'SHA256:[A-Za-z0-9+/]*' served | head -1)"
            timeout 20 tern remote windows "$account@127.0.0.1:18376" > viewed 2>&1 || true
            for _ in $(seq 50); do grep -q "logged in" served && break; sleep 0.2; done
            kill "$service" || true
            python3 - "$want" "$account" <<'EOF'
            import os, re, sys
            lines = [l for l in open("served").read().split("\n") if re.search(os.environ["grep"], l)]
            assert len(lines) == 1, f"one attach, but {len(lines)} selected lines: {open('served').read()} {open('viewed').read()}"
            m = re.search(os.environ["regex"], lines[0])
            assert m, f"the expression does not take Tern's line apart: {lines[0]}"
            got = (m["fingerprint"], m["account"], m["source_address"])
            assert got == (sys.argv[1], sys.argv[2], "127.0.0.1"), f"read {got} from {lines[0]}"
            assert "x?tern remote serve" in m["detail"], f"the comment's line break is not replaced: {lines[0]}"
            print(f"ok: {lines[0]}")
            EOF
            touch "$out"
          '';
      fingerprintCapture = "(?P<fingerprint>\\S+)";
      fingerprintUncaptured =
        assert lib.assertMsg (builtins.length (lib.splitString fingerprintCapture record.regex) == 2)
          "login-record-parser: the expression no longer holds ${fingerprintCapture} exactly once, so the mutant fingerprintUncaptured is stale";
        record.operatorsFor (builtins.replaceStrings [ fingerprintCapture ] [ "\\S+" ] record.regex);
    in
    {
      testSizes.checks = lib.optionalAttrs (system == "x86_64-linux") {
        login-record-parser = {
          class = "medium";
          measured = false;
        };
        tern-attach-line = {
          class = "medium";
          measured = false;
        };
      };
      checks = lib.optionalAttrs (system == "x86_64-linux") {
        tern-attach-line = attachLine;
        login-record-parser =
          pkgs.runCommand "login-record-parser"
            {
              nativeBuildInputs = [
                pkgs.opentelemetry-collector-contrib
                pkgs.diffutils
                pkgs.jq
              ];
            }
            ''
              set -uo pipefail
              input=${input}
              want=${toString (builtins.length entries)}
              jq -S -c . ${expectedFile} > "$TMPDIR/expected"

              # run NAME CONFIG: the records the collector writes, one
              # sorted JSON object per line, in $TMPDIR/NAME.got.
              run() {
                d=$(mktemp -d)
                cp "$input" "$d/in.jsonl"
                sed "s|@DIR@|$d|g" "$2" > "$d/c.yaml"
                otelcol-contrib --config "$d/c.yaml" > "$d/log" 2>&1 &
                pid=$!
                n=0
                for _ in $(seq 150); do
                  if [ -s "$d/out.json" ]; then
                    n=$(jq -s '[.[].resourceLogs[]?.scopeLogs[]?.logRecords[]?] | length' "$d/out.json")
                    [ "$n" -ge "$want" ] && break
                  fi
                  sleep 0.2
                done
                kill "$pid"; wait "$pid" || true
                if [ "$n" -ne "$want" ]; then
                  cat "$d/log"
                  echo "FAIL: $1: the collector wrote $n records of $want"
                  exit 1
                fi
                jq -S -c '.resourceLogs[]?.scopeLogs[]?.logRecords[]?
                  | {time: (.timeUnixNano // "0"), body: (.body // {}),
                     attributes: ((.attributes // []) | map({key, value: (.value | to_entries[0].value)}) | from_entries)}' \
                  "$d/out.json" > "$TMPDIR/$1.got"
              }

              run operators ${collectorConfig "operators" record.operators}
              if diff -u "$TMPDIR/expected" "$TMPDIR/operators.got"; then
                echo "ok: the operators' records equal the expected records"
              else
                echo "FAIL: the operators' records differ from the expected records"
                exit 1
              fi

              run fingerprintUncaptured ${collectorConfig "fingerprintUncaptured" fingerprintUncaptured}
              jq -S -c 'del(.attributes.fingerprint)' "$TMPDIR/expected" > "$TMPDIR/expected-without-fingerprint"
              if cmp -s "$TMPDIR/expected" "$TMPDIR/fingerprintUncaptured.got"; then
                echo "FAIL: mutant fingerprintUncaptured yielded the expected records"
                exit 1
              fi
              if ! diff -u "$TMPDIR/expected-without-fingerprint" "$TMPDIR/fingerprintUncaptured.got"; then
                echo "FAIL: mutant fingerprintUncaptured differs from the expected records in more than the fingerprint"
                exit 1
              fi
              echo "mutant fingerprintUncaptured rejected: its records are the expected ones without the fingerprint"

              input=${ternInput}
              want=${toString (builtins.length ternEntries)}
              jq -S -c . ${ternExpectedFile} > "$TMPDIR/tern-expected"
              run tern ${collectorConfig "tern" self.lib.ternAttachRecord.operators}
              if ! diff -u "$TMPDIR/tern-expected" "$TMPDIR/tern.got"; then
                echo "FAIL: ternAttachRecord's records differ from the expected records"
                exit 1
              fi
              grep=${lib.escapeShellArg self.lib.ternAttachRecord.grep}
              if [ "$(jq -r .MESSAGE "$input" | grep -cE "$grep")" -ne "$want" ]; then
                echo "FAIL: the receiver's grep leaves out a login line"
                exit 1
              fi
              echo "ok: ternAttachRecord's records equal the expected records"
              touch "$out"
            '';
      };
    };
}
