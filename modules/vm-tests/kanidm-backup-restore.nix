# On-demand restore test of Kanidm's half of
# flake.modules.nixos.postgresql-backup, with invented accounts; rerun it on
# every change to that module and on every new Kanidm release series.
# A restore is judged by kanidmd's line "Restore Success!", never by its exit
# status, which is 0 when the file does not exist. The prune keeps every
# snapshot here, since all of the test's runs fall on one day.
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
      inherit (self.nixosConfigurations.magnetite.config.services.kanidm) package;
      inherit (self.lib.postgresqlBackup)
        encryptedCopy
        location
        metricsDirectory
        recipientsFile
        versionFile
        ;
      signInRefusals = pkgs.callPackage ../../pkgs/by-name/sign-in-refusals/package.nix { };
      keys = self.lib.ownCopyTestKeys { inherit pkgs lib; };
      material =
        pkgs.runCommand "kanidm-backup-restore-material"
          {
            nativeBuildInputs = [
              pkgs.age
              keys.softRootKey
            ];
          }
          ''
            mkdir $out && cd $out
            ${keys.makeKeys}
          '';
      certs = import (pkgs.path + "/nixos/tests/common/acme/server/snakeoil-certs.nix");
      inherit (certs) domain;
      tls = pkgs.runCommand "kanidm-backup-restore-tls" { } ''
        mkdir $out
        cp ${certs.${domain}.cert} $out/chain.pem
        cp ${certs.${domain}.key} $out/key.pem
      '';
      idmAdminPassword = "invented-password-of-idm-admin";
      clientSecret = "invented-secret-of-the-demo-client";
      backups = "/var/lib/kanidm/backups";
      settings = {
        inherit domain;
        origin = "https://${domain}:8443";
        bindaddress = "127.0.0.1:8443";
        tls_chain = "${tls}/chain.pem";
        tls_key = "${tls}/key.pem";
      };
      scratchConfig = (pkgs.formats.toml { }).generate "scratch-server.toml" (
        settings
        // {
          version = "2";
          db_path = "@directory@/kanidm.db";
          adminbindpath = "@directory@/sock";
        }
      );
    in
    {
      testSizes.vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        kanidm-backup-restore = {
          class = "medium";
          reason = "one container; it waits for Kanidm's own backup schedule, two seconds here, and runs the backup job seven times";
        };
      };
      vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        kanidm-backup-restore = pkgs.testers.runNixOSTest {
          name = "kanidm-backup-restore";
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
            ];
            system.stateVersion = lib.trivial.release;
            networking.hosts."127.0.0.1" = [ domain ];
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
            services.kanidm = {
              inherit package;
              server.enable = true;
              server.settings = settings // {
                online_backup = {
                  versions = 1000;
                  schedule = "*/2 * * * * * *";
                };
              };
              provision = {
                enable = true;
                idmAdminPasswordFile = pkgs.writeText "idm-admin-password" idmAdminPassword;
                groups.demo_users = {
                  members = [ ];
                  overwriteMembers = false;
                };
                systems.oauth2.demo = {
                  displayName = "Demo";
                  originUrl = "https://demo.example.test/callback";
                  originLanding = "https://demo.example.test/";
                  basicSecretFile = pkgs.writeText "demo-client-secret" clientSecret;
                  scopeMaps.demo_users = [ "openid" ];
                };
              };
            };
            environment.systemPackages = [
              keys.softRootKey
              package
              pkgs.age
              pkgs.jq
            ];
            environment.variables = {
              KANIDM_URL = "https://${domain}:8443";
              KANIDM_CA_PATH = "${certs.ca.cert}";
              KANIDM_NAME = "idm_admin";
              KANIDM_PASSWORD = idmAdminPassword;
            };
          };
          testScript = ''
            import json

            BACKUPS = "${backups}"
            VERSION_FILE = "${versionFile "kanidm"}"
            ENCRYPTED = "${encryptedCopy "kanidm"}"
            KEYS = "${material}"
            DECRYPT = "age -d -i ${material}/root-1"
            BROKEN = {"failing": "${keys.broken.failing}", "empty": "${keys.broken.empty}"}
            NEWEST = f"$(ls {BACKUPS}/backup-*.json.gz | sort | tail -n 1)"
            RESTORED = "Restore Success!"


            def kanidm(arguments: str) -> str:
                return idp.succeed(f"kanidm {arguments} 2>&1")


            def run_job() -> tuple[bool, str, list[str]]:
                """Run the backup job; whether it succeeded, its snapshot and that snapshot's paths."""
                idp.succeed("systemctl reset-failed")
                status, _ = idp.execute("systemctl start restic-backups-postgresql.service")
                newest = json.loads(idp.succeed("restic-postgresql snapshots --json"))[-1]
                return status == 0, newest["id"], sorted(newest["paths"])


            ${keys.ageIs "kanidm"}


            def recorded_time(part: str) -> int:
                """When the part was last copied completely, as the host's alert reads it."""
                return int(idp.succeed(f"cat ${metricsDirectory}/{part}"))


            def restore_file(file: str, directory: str) -> None:
                """Restore one backup file into a database in an empty directory."""
                idp.succeed(f"mkdir -m 700 {directory}")
                idp.succeed(f"sed 's#@directory@#{directory}#' ${scratchConfig} > {directory}/server.toml")
                _, output = idp.execute(f"kanidmd database restore -c {directory}/server.toml '{file}' 2>&1")
                assert RESTORED in output, f"no line {RESTORED} for {file}: {output[-600:]}"


            def restore(snapshot: str, directory: str) -> None:
                """Restore the Kanidm copy of a snapshot, as the runbook does."""
                copy = f"{directory}-copy"
                idp.succeed(f"mkdir -m 700 {copy}")
                idp.execute(f"restic-postgresql dump {snapshot} {ENCRYPTED} | {DECRYPT} | tar -x -C {copy}")
                _, name = idp.execute(f"ls {copy}")
                restore_file(f"{copy}/{name.strip() or 'no-kanidm-copy'}", directory)


            def must_not_restore(file_or_snapshot: str, directory: str) -> None:
                """The restore must fail through kanidmd's missing line, and not otherwise."""
                step = restore_file if file_or_snapshot.startswith("/") else restore
                try:
                    step(file_or_snapshot, directory)
                except AssertionError as missing:
                    assert f"no line {RESTORED}" in str(missing), missing
                    print(f"planted fault found: {str(missing)[:200]}")
                    return
                raise Exception(f"{file_or_snapshot} restored, but it carries a planted fault")


            idp.wait_for_unit("kanidm.service")
            idp.wait_for_unit("postgresql.target")
            idp.wait_for_file("${metricsDirectory}/kanidm")

            with subtest("a person and a membership are added after an older backup"):
                idp.wait_until_succeeds(f"gzip -t {NEWEST}")
                kanidm("login")
                kanidm("person create ada_example 'Ada Example'")
                kanidm("group add-members demo_users ada_example")
                idp.succeed("touch /root/added")
                idp.wait_until_succeeds(f"test {NEWEST} -nt /root/added && gzip -t {NEWEST}")
                idp.succeed("systemctl stop kanidm.service")
                idp.succeed(f"cp -a {BACKUPS} /root/backups")

            with subtest("the job uploads PostgreSQL's copy, Kanidm's newest backup and its version"):
                seeded = recorded_time("kanidm")
                succeeded, good, paths = run_job()
                assert succeeded, idp.succeed("journalctl -u restic-backups-postgresql -u kanidm-backup-check")
                newest = idp.succeed(f"echo {NEWEST}").strip()
                assert paths == sorted(["${location}/globals.sql", VERSION_FILE, ENCRYPTED]), paths
                line = idp.succeed(f"cat {VERSION_FILE}").split()
                assert line == ["${package.version}", newest.rsplit("/", 1)[1]], line
                recorded = recorded_time("kanidm")
                assert recorded > seeded, "the successful run recorded no time"

            with subtest("nothing in the snapshot shows a name, and only the root and recovery keys open the copy"):
                name = newest.rsplit("/", 1)[1]
                idp.succeed(f"restic-postgresql restore {good} --target /root/all")
                files = idp.succeed("find /root/all ! -type d -printf '/%P\\n'").split()
                assert sorted(files) == paths, files
                # Kanidm compresses its backup, so the search looks inside each file.
                search = "xargs -0 -n 1 gzip -dcf | { grep -c ada_example || true; }"
                found = idp.succeed(f"find /root/all /var/lib/kanidm-backup -type f -print0 | {search}")
                assert int(found) == 0, f"the name stands in {found} lines"
                assert int(idp.succeed(f"printf '%s\\0' {newest} | {search}")) > 0, "the search finds no name at all"
                idp.succeed(f"{DECRYPT} /root/all{ENCRYPTED} | tar -xO | gzip -dc | grep -c ada_example")
                for key in ("root-1", "root-2", "recovery"):
                    held = idp.succeed(f"age -d -i {KEYS}/{key} /root/all{ENCRYPTED} | tar -t").split()
                    assert held == [name], f"{key}: {held}"
                refused = idp.fail(f"age -d -i {KEYS}/machine -o /root/opened /root/all{ENCRYPTED} 2>&1")
                assert "no identity matched any of the recipients" in refused, refused
                idp.succeed("rm -r /root/all")

            faults = {
                "missing": (f"rm {BACKUPS}/backup-*", "holds none"),
                "stale": (f"touch -d '25 hours ago' {BACKUPS}/backup-*", "s old"),
                "cut-short": (f"truncate -s 4096 {NEWEST}", "is incomplete"),
                "other-series": (
                    f"f={NEWEST}; gzip -dc $f | jq -c '.version = \"0.0\"' | gzip > /root/other && cat /root/other > $f",
                    "was written by Kanidm 0.0",
                ),
                "not-encrypted": (age_is("failing"), "could not be encrypted"),
                "encrypted-to-nothing": (age_is("empty"), "left no encrypted file"),
            }
            for fault, (plant, reason) in faults.items():
                with subtest(f"a {fault} backup is left out, fails the run and gives no restore"):
                    idp.succeed(f"rm -rf {BACKUPS} && cp -a /root/backups {BACKUPS}")
                    idp.succeed(plant)
                    postgresql = recorded_time("postgresql")
                    succeeded, snapshot, paths = run_job()
                    assert not succeeded, f"the run succeeded with a {fault} backup"
                    assert snapshot != good and paths == ["${location}/globals.sql"], paths
                    journal = idp.succeed("journalctl -u kanidm-backup-check -o cat")
                    assert reason in journal, f"kanidm-backup-check does not say {reason}: {journal}"
                    journal = idp.succeed("journalctl -u restic-backups-postgresql -o cat")
                    assert "PostgreSQL's copy is uploaded; Kanidm's is not in it" in journal, journal
                    assert recorded_time("kanidm") == recorded, f"a run with a {fault} backup recorded a copy of Kanidm"
                    assert recorded_time("postgresql") > postgresql, "PostgreSQL's copy recorded no time"
                    must_not_restore(snapshot, f"/root/{fault}")

            idp.succeed(f"rm -r {DROP_IN} && systemctl daemon-reload")

            with subtest("kanidmd itself refuses a file cut short"):
                idp.succeed("cp $(ls /root/backups/backup-* | sort | tail -n 1) /root/short.json.gz")
                idp.succeed("truncate -s 4096 /root/short.json.gz")
                must_not_restore("/root/short.json.gz", "/root/short")

            with subtest("the newest snapshot holding a Kanidm copy restores into an empty directory"):
                idp.succeed("rm -rf /var/lib/kanidm/kanidm.db* " + BACKUPS)
                restore(f"latest --path {VERSION_FILE}", "/root/scratch")

            with subtest("a server on the restored database holds what was added"):
                idp.succeed("systemd-run --unit scratch-kanidm $(command -v kanidmd) server -c /root/scratch/server.toml")
                idp.wait_until_succeeds("curl -sf --cacert $KANIDM_CA_PATH $KANIDM_URL/status")
                idp.succeed("rm -rf /root/.cache /root/.config")
                kanidm("login")
                person = kanidm("person get ada_example")
                assert "name: ada_example" in person, person
                members = kanidm("group list-members demo_users")
                assert "ada_example@${domain}" in members, members
                client = kanidm("system oauth2 get demo")
                assert "demo_users@${domain}" in client, client
                assert "${clientSecret}" in kanidm("system oauth2 show-basic-secret demo"), "the client's secret differs"
                idp.succeed("systemctl stop scratch-kanidm.service")

            with subtest("the runbook's commands restore the service in place"):
                idp.succeed(f"cp -a /root/backups {BACKUPS}")
                output = idp.succeed(
                    """
                    set -e
                    mkdir -m 700 /root/k
                    restic-postgresql dump --path /var/lib/kanidm-backup/version latest \
                      /var/lib/kanidm-backup/copy.tar.age | age -d -i ${material}/root-1 | tar -x -C /root/k
                    read -r kanidmd config < <(systemctl cat kanidm | sed -n 's/^ExecStart=\\([^ ]*\\) server -c \\(.*\\)$/\\1 \\2/p')
                    "$kanidmd" version
                    install -o kanidm -g kanidm -m 0600 /root/k/backup-*.json.gz /var/lib/kanidm/restore.json.gz
                    runuser -u kanidm -- "$kanidmd" database restore -c "$config" /var/lib/kanidm/restore.json.gz 2>&1 | grep -F 'Restore Success!'
                    systemctl start kanidm
                    """
                )
                assert "${package.version}" in output, output
                kanidm("login")
                assert "name: ada_example" in kanidm("person get ada_example"), "the person is not back"
                assert "ada_example@${domain}" in kanidm("group list-members demo_users"), "the membership is not back"

            with subtest("refused sign-ins are counted, and a program's own is none that worked"):
                since = idp.succeed("sleep 1; date +%s").strip()
                for _ in range(3):
                    idp.fail("KANIDM_PASSWORD=wrong kanidm login")
                count = f"${lib.getExe signInRefusals} /tmp/counts @{since} example=kanidm:kanidm.service"
                idp.succeed(count)
                assert idp.succeed("grep -v '^#' /tmp/counts").split()[1::2] == ["3", "0"]
                # Kanidm locks the account for a moment after a wrong password.
                idp.wait_until_succeeds("kanidm login", timeout=60)
                idp.succeed(count)
                assert idp.succeed("grep -v '^#' /tmp/counts").split()[3] == "0"
          '';
        };
      };
    };
}
