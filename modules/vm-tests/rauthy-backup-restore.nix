# On-demand restore test of what flake.modules.nixos.postgresql-backup carries
# for Rauthy, with invented accounts on two servers of one host; rerun it on
# every change to that module and on every new Rauthy version.
#
# Nobody signs in: vmTests.x86_64-linux.rauthy shows that after a restore. A
# server is the former one when the administrator's one-time link, which names
# the account, is the same and an app's token from before is still valid.
#
# The same job carries ironstar's copy and the folder of tables beside it. Files
# made here stand in for them, so ironstar itself, its copying and its restore are
# not tried.
{ self, ... }:
{
  perSystem =
    {
      pkgs,
      lib,
      system,
      fleetPkgs,
      ...
    }:
    let
      inherit (self.lib.postgresqlBackup)
        encryptedCopy
        location
        metricsDirectory
        recipientsFile
        versionFile
        ;
      domainOf = name: "${name}.example.org";
      names = [
        "example"
        "other"
      ];
      keys = self.lib.ownCopyTestKeys { inherit pkgs lib; };

      material =
        pkgs.runCommand "rauthy-backup-restore-material"
          {
            nativeBuildInputs = [
              pkgs.age
              keys.softRootKey
              pkgs.openssl
            ];
          }
          ''
            mkdir $out && cd $out
            openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -subj /CN=example.org \
              -addext subjectAltName=${lib.concatMapStringsSep "," (name: "DNS:${domainOf name}") names} \
              -keyout tls.key -out tls.crt
            openssl rand -base64 32 | tr -d '\n' > encryption-1
            for secret in cluster client-app; do openssl rand -hex 32 | tr -d '\n' > $secret; done
            ${keys.makeKeys}
          '';
      instanceAt = name: port: {
        inherit port;
        domain = domainOf name;
        administrator = "planted-name@example.org";
        # The nightly copy, each minute.
        settings.cluster.backup_cron = "0 * * * * * *";
        clients.app = {
          redirect_uris = [ "https://app.example.org/callback" ];
          post_logout_redirect_uris = [ "https://app.example.org/bye" ];
          backchannel_logout_uri = false;
          # A token for the app itself needs no person.
          flows_enabled = [
            "authorization_code"
            "client_credentials"
          ];
        };
      };
      # What the job reads of ironstar's service, and a unit that makes copies.
      ironstar = {
        options.vanixiets.ironstar = lib.mkOption { type = lib.types.raw; };
        config = {
          vanixiets.ironstar.example = rec {
            package.version = "1.2.3";
            madeUpData = false;
            backupDirectory = "/var/lib/ironstar-example/backups";
            backupPaths = [
              backupDirectory
              "${backupDirectory}/tables"
            ];
          };
          # The job leaves it out, so nothing of it needs to exist.
          vanixiets.ironstar.stage.madeUpData = true;
          systemd.services.ironstar-example-copy = {
            path = [ pkgs.sqlite ];
            script = ''
              cd /var/lib/ironstar-example
              sleep "$(cat wait)"
              sqlite3 made "CREATE TABLE said (words); INSERT INTO said VALUES ('planted-name')"
              mv made "backups/ironstar_$(date +%s).db"
              touch backups/tables
            '';
            serviceConfig.Type = "oneshot";
          };
        };
      };
    in
    {
      testSizes.vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        rauthy-backup-restore = {
          class = "medium";
          reason = "one container; it waits up to a minute for Rauthy's own copy and runs the backup job eight times";
          measured = false;
        };
      };
      vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        rauthy-backup-restore = pkgs.testers.runNixOSTest {
          name = "rauthy-backup-restore";
          requiredFeatures = {
            nixos-test = true;
            uid-range = true;
          };
          node.pkgs = lib.mkForce fleetPkgs;
          containers.idp = {
            imports = [
              self.modules.nixos.node-exporter-textfile
              self.modules.nixos.postgresql-collation
              self.modules.nixos.postgresql-backup
              self.modules.nixos.rauthy
              ironstar
            ];
            system.stateVersion = lib.trivial.release;
            networking.hosts."127.0.0.1" = map domainOf names;
            services.postgresql.enable = true;
            services.prometheus.exporters.node.enable = true;
            vanixiets.postgresqlBackup.enable = true;
            environment.etc = {
              "restic-test-password".text = "restic-test-password";
              ${recipientsFile}.source = lib.mkForce "${material}/recipients";
            };
            services.restic.backups.postgresql = {
              repository = lib.mkForce "/var/lib/restic-test";
              extraOptions = lib.mkForce [ ];
              passwordFile = "/etc/restic-test-password";
              environmentFile = null;
              pruneOpts = lib.mkForce [ "--keep-last 100" ];
            };
            vanixiets.rauthy = {
              example = instanceAt "example" 8180;
              other = instanceAt "other" 8190;
            };
            services.nginx.virtualHosts = lib.genAttrs (map domainOf names) (_: {
              enableACME = false;
              sslCertificate = "${material}/tls.crt";
              sslCertificateKey = "${material}/tls.key";
            });
            # A container has no secrets of the fleet.
            systemd.services = lib.genAttrs (map (name: "rauthy-${name}") names) (_: {
              serviceConfig.LoadCredential = lib.mkOverride 90 (
                map (key: "${key}:${material}/${key}") [
                  "encryption-1"
                  "cluster"
                  "client-app"
                ]
              );
            });
            environment.systemPackages = [
              pkgs.age
              keys.softRootKey
              pkgs.curl
              pkgs.sqlite
              pkgs.util-linux
            ];
          };
          testScript = ''
            import json
            import re
            import time

            STATE = "/var/lib/rauthy-example"
            BACKUPS = f"{STATE}/state_machine/backups"
            VERSION_FILE = "${versionFile "rauthy-example"}"
            ENCRYPTED = "${encryptedCopy "rauthy-example"}"
            IRONSTAR = "/var/lib/ironstar-example"
            OTHER = [
                "${versionFile "rauthy-other"}",
                "${encryptedCopy "rauthy-other"}",
                "${versionFile "ironstar-example"}",
                "${encryptedCopy "ironstar-example"}",
            ]
            KEYS = "${material}"
            DECRYPT = "age -d -i ${material}/root-1"
            BROKEN = {"failing": "${keys.broken.failing}", "empty": "${keys.broken.empty}"}
            GLOBALS = "${location}/globals.sql"
            DELETED = "2026-01-02T03:04:05Z abcdefabcdefabcdefabcdef owner"


            def link() -> str:
                """The administrator's one-time link, which the command prints at a terminal only."""
                typed = "(sleep 1; echo planted-name@example.org; sleep 1)"
                shown = idp.succeed(f"{typed} | script -qec 'rauthy-example link' /dev/null")
                found = re.search(r"https://\S+/reset/\S+", shown)
                assert found, shown
                return found.group(0)


            def as_app(path: str, form: str) -> dict[str, object]:
                """What the server answers the app, whose secret the form names as SECRET."""
                secret = idp.succeed("cat ${material}/client-app")
                form = form.replace("SECRET", secret)
                return json.loads(
                    idp.succeed(f"curl -sSfk -u app:{secret} https://example.example.org/auth/v1/{path} -d '{form}'")  # gitleaks:allow
                )


            def valid(token: object) -> object:
                return as_app("oidc/introspect", f"token={token}")["active"]


            def newest(directory: str) -> str:
                return idp.succeed(f"ls {directory}/backup_node_1_*.sqlite | sort | tail -n 1").strip()


            def run_job() -> tuple[bool, str, list[str]]:
                """Run the backup job; whether it succeeded, its snapshot and that snapshot's paths."""
                idp.succeed("systemctl reset-failed")
                status, _ = idp.execute("systemctl start restic-backups-postgresql.service")
                snapshot = json.loads(idp.succeed("restic-postgresql snapshots --json"))[-1]
                return status == 0, snapshot["id"], sorted(snapshot["paths"])


            def contents(snapshot: str, copy: str = ENCRYPTED) -> list[str]:
                """The files in one encrypted copy of the snapshot."""
                return idp.succeed(f"restic-postgresql dump {snapshot} {copy} | {DECRYPT} | tar -t").split()


            def times() -> dict[str, int]:
                """When each part was last copied completely, as the host's alert reads it."""
                published = idp.succeed("cat /run/node-exporter-textfile/postgresql-backup.prom")
                return {part: int(at) for part, at in re.findall(r'part="([^"]+)"} (\d+)$', published, re.M)}


            for unit in ("rauthy-example.service", "rauthy-other.service", "postgresql.target"):
                idp.wait_for_unit(unit)
            idp.wait_for_file("${metricsDirectory}/rauthy-other")

            with subtest("both servers write a copy and the list of deletions"):
                first = link()
                token = as_app("oidc/token", "grant_type=client_credentials&client_id=app&client_secret=SECRET")["access_token"]
                assert valid(token)
                now = int(idp.succeed("date +%s"))
                for directory in (BACKUPS, "/var/lib/rauthy-other/state_machine/backups"):
                    for _ in range(200):
                        _, listing = idp.execute(f"ls {directory}")
                        if any(int(made) > now for made in re.findall(r"^backup_node_1_(\d+)\.sqlite$", listing, re.M)):
                            break
                        time.sleep(0.5)
                    else:
                        raise Exception(f"no copy was made in {directory}: {listing}")
                idp.succeed(f"echo '{DELETED}' > {BACKUPS}/deletions.txt")
                idp.succeed(f"chown rauthy-example: {BACKUPS}/deletions.txt")
                idp.succeed("systemctl start rauthy-example-deletions.service rauthy-other-deletions.service")
                idp.succeed("systemctl stop rauthy-example.service rauthy-other.service")
                idp.succeed(f"cp -a {BACKUPS} /root/backups")

            with subtest("ironstar has a copy, and a table older than a day"):
                tables = f"{IRONSTAR}/backups/tables"
                idp.succeed(
                    f"mkdir -p {tables}/old.lance/data",
                    f"echo row > {tables}/old.lance/data/1 && touch -d '9 days ago' {tables}/old.lance/data/1",
                    f"echo 0 > {IRONSTAR}/wait",
                    "systemctl start ironstar-example-copy",
                )

            with subtest("the job uploads PostgreSQL's copy, both servers' newest and their versions"):
                seeded = times()
                succeeded, good, paths = run_job()
                assert succeeded, idp.succeed("journalctl -u restic-backups-postgresql -u 'rauthy-*-backup-check'")
                copy = newest(BACKUPS)
                assert paths == sorted([GLOBALS, VERSION_FILE, ENCRYPTED, *OTHER]), paths
                name = copy.rsplit("/", 1)[1]
                assert contents(good) == [name, "deletions.txt"], contents(good)
                line = idp.succeed(f"cat {VERSION_FILE}").split()
                assert line == ["${fleetPkgs.rauthy.version}", copy.rsplit("/", 1)[1]], line
                recorded = times()
                assert recorded.keys() == {"postgresql", "rauthy-example", "rauthy-other", "ironstar-example"}, recorded
                assert all(recorded[part] > seeded[part] for part in recorded), f"{seeded}, then {recorded}"

            with subtest("the job waits for a copy of ironstar's that is being made, and takes the tables with it"):
                idp.succeed(f"echo 15 > {IRONSTAR}/wait", "systemctl start --no-block ironstar-example-copy")
                idp.wait_until_succeeds("[ $(systemctl show ironstar-example-copy -P ActiveState) = activating ]")
                succeeded, snapshot, _ = run_job()
                assert succeeded
                made = idp.succeed(f"ls -d {IRONSTAR}/backups/*.db | sort | tail -n 1").strip().rsplit("/", 1)[1]
                assert len(idp.succeed(f"ls -d {IRONSTAR}/backups/*.db").split()) == 2
                held = contents(snapshot, "${encryptedCopy "ironstar-example"}")
                assert held == [made, "tables/", "tables/old.lance/", "tables/old.lance/data/", "tables/old.lance/data/1"], held

            with subtest("with old tables the database is uploaded all the same, and the run fails for ironstar alone"):
                idp.succeed(f"touch -d '25 hours ago' {tables}")
                before = times()
                succeeded, snapshot, _ = run_job()
                assert not succeeded and made in contents(snapshot, "${encryptedCopy "ironstar-example"}")
                after = times()
                assert {part for part in after if after[part] == before[part]} == {"ironstar-example"}, f"{before}, {after}"
                idp.succeed(f"touch {tables}")

            with subtest("nothing in the snapshot shows a name, and no plain copy is left on the host"):
                idp.succeed(f"restic-postgresql restore {good} --target /root/all")
                files = idp.succeed("find /root/all ! -type d -printf '/%P\\n'").split()
                assert sorted(files) == paths, files
                places = "/root/all /var/lib/*-backup /tmp"
                idp.fail(f"grep -r planted-name {places}")
                # The search finds the name where it stands in the clear.
                idp.succeed(f"grep -q planted-name {copy}")
                idp.succeed(f"{DECRYPT} /root/all{ENCRYPTED} | grep -c planted-name")
                idp.succeed("rm -r /root/all")

            with subtest("the copy opens with each root key and the recovery key, and with no machine's key"):
                encrypted = f"restic-postgresql dump {good} {ENCRYPTED} | age -d -i {KEYS}/"
                for key in ("root-1", "root-2", "recovery"):
                    listed_files = idp.succeed(f"{encrypted}{key} | tar -t").split()
                    assert listed_files == [name, "deletions.txt"], f"{key}: {listed_files}"
                refused = idp.fail(f"{encrypted}machine 2>&1 > /root/opened")
                assert "no identity matched any of the recipients" in refused, refused
                idp.succeed("test ! -s /root/opened")

            # The version is stored behind eight bytes of length.
            newer = "UPDATE config SET data = x'0600000000000000302E39392E30' WHERE id = 'db_version'"
            listed = f"{BACKUPS}/deletions.txt"
            left_out = "PostgreSQL's copy is uploaded; Rauthy example's is not in it"
            incomplete = "but Rauthy example's is not complete"


            def job_with(fault: str, plant: str, reason: str, words: str, uploaded: list[str]) -> None:
                """Run the job with a planted fault: the check's reason, the job's words, what of this server is uploaded."""
                with subtest(f"with the copy {fault}, everything else is uploaded and the run fails and names it"):
                    idp.succeed(f"rm -rf {BACKUPS} && cp -a /root/backups {BACKUPS}")
                    idp.succeed(plant)
                    before = times()
                    since = idp.succeed("sleep 1; date '+%F %T'").strip()
                    succeeded, snapshot, paths = run_job()
                    assert not succeeded, f"the run succeeded with the copy {fault}"
                    assert snapshot != good and paths == sorted([GLOBALS, *OTHER, *uploaded]), paths
                    journal = idp.succeed(f"journalctl -u rauthy-example-backup-check -o cat --since '{since}'")
                    assert reason in journal, f"rauthy-example-backup-check does not say {reason}: {journal}"
                    journal = idp.succeed(f"journalctl -u restic-backups-postgresql -o cat --since '{since}'")
                    assert words in journal and "Rauthy other's" not in journal, journal
                    if uploaded:
                        assert name in contents(snapshot), contents(snapshot)
                    after = times()
                    assert after["rauthy-example"] == before["rauthy-example"], f"{before}, then {after}"
                    assert after["rauthy-other"] > before["rauthy-other"], f"{before}, then {after}"
                    assert after["postgresql"] > before["postgresql"], f"{before}, then {after}"


            ${keys.ageIs "rauthy-example"}


            old = "touch -d '25 hours ago'"
            job_with("without its list", f"rm {listed}", "deletions.txt is missing", incomplete, [VERSION_FILE, ENCRYPTED])
            job_with("with an old list", f"{old} {listed}", "s old", incomplete, [VERSION_FILE, ENCRYPTED])

            with subtest("the next run with everything in order succeeds"):
                idp.succeed(f"rm -rf {BACKUPS} && cp -a /root/backups {BACKUPS}")
                before = times()
                succeeded, snapshot, paths = run_job()
                assert succeeded and times()["rauthy-example"] > before["rauthy-example"]

            job_with("missing", f"rm {BACKUPS}/backup_node_1_*", "holds none", left_out, [])
            job_with("stale", f"{old} {BACKUPS}/backup_node_1_*", "s old", left_out, [])
            job_with("cut short", f"truncate -s 40960 {copy}", "is incomplete", left_out, [])
            job_with("from a newer Rauthy", f'sqlite3 {copy} "{newer}"', "was written by Rauthy 0.99.0", left_out, [])

            job_with("not encrypted", age_is("failing"), "could not be encrypted", left_out, [])
            job_with("encrypted to an empty file", age_is("empty"), "left no encrypted file", left_out, [])
            idp.succeed(f"rm -r {DROP_IN} && systemctl daemon-reload")

            with subtest("a server on an empty disk is another one"):
                idp.succeed(f"rm -rf {STATE} /var/lib/rauthy-example-backup /root/backups")
                idp.succeed(f"systemd-tmpfiles --create --prefix={STATE}")
                idp.succeed("systemctl start rauthy-example.service")
                assert link() != first and not valid(token), "the server still has its former accounts"

            with subtest("the runbook's commands bring the former server back from the newest snapshot that holds it"):
                output = idp.succeed(
                    """
                    set -e
                    mkdir -m 700 /root/r
                    restic-postgresql dump --path /var/lib/rauthy-example-backup/version latest \
                      /var/lib/rauthy-example-backup/copy.tar.age | age -d -i ${material}/root-1 | tar -x -C /root/r
                    rauthy-example restore /root/r/backup_node_1_*.sqlite 2>&1
                    """
                )
                print(output)
                assert link() == first, "the administrator has another account"
                assert valid(token), "a token from before the loss is not valid"
                assert DELETED.split()[1] in idp.succeed("rauthy-example deletions"), "the list of deletions is not back"

            with subtest("a copy without its list, or with an older one, is restored only on request"):
                idp.succeed("rm /root/r/deletions.txt")
                restore = "restore %s /root/r/backup_node_1_*.sqlite 2>&1"
                refused = idp.fail("rauthy-example " + restore % "")
                assert "deletions.txt is missing" in refused and "Nothing was changed" in refused, refused
                # The list says itself when it was written; this file is new.
                idp.succeed("echo '# written 1000000000' > /root/r/deletions.txt")
                refused = idp.fail("rauthy-example " + restore % "")
                assert "is older than the copy" in refused, refused
                idp.succeed("rauthy-example " + restore % "--without-deletions")
                assert link() == first, "the administrator has another account"
          '';
        };
      };
    };
}
