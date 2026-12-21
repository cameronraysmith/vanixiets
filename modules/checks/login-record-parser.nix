# Fails unless flake.lib.sshLoginRecord's operators, run in a sandboxed
# collector over recorded journal entries of sshd's `Accepted ` lines, write
# exactly `expected`; a file_log receiver whose first operator turns each
# JSON line into the body stands in for the journald receiver, which hands
# the operators the same map of journal fields. The mutant
# `fingerprintUncaptured` must yield `expected` without the fingerprint.
{ self, ... }:
{
  perSystem =
    {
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
      };
      checks = lib.optionalAttrs (system == "x86_64-linux") {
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
              want=${toString (builtins.length entries)}
              jq -S -c . ${expectedFile} > "$TMPDIR/expected"

              # run NAME CONFIG: the records the collector writes, one
              # sorted JSON object per line, in $TMPDIR/NAME.got.
              run() {
                d=$(mktemp -d)
                cp ${input} "$d/in.jsonl"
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
              touch "$out"
            '';
      };
    };
}
