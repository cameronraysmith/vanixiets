# vmTests.x86_64-linux.service-files-backup-restore: the files that Gitea,
# Synapse and Omnigent keep beside their databases are backed up by
# flake.modules.nixos.service-files-backup, lost, and restored with the
# commands of the runbook. One QEMU VM with forced KVM, because the job takes a
# ZFS snapshot. Rerun it on every change to that module.
#
# Gitea and Synapse run, with invented accounts. Omnigent's module is only
# declared and its artifacts are invented, since the server needs an identity
# provider. The services' directories stand on a dataset at /state instead of
# /var/lib, and the repositories are local ones.
#
# What it establishes:
#   - the job uploads the state of one instant: what changes after its snapshot
#     and before its upload is not in the copy;
#   - it leaves no snapshot behind, also when a process copied the host's mount
#     namespace while the job ran, as each sandboxed build does;
#   - no key can be read in the copy, and the encrypted ones open with throwaway
#     keys of the root and recovery keys' kinds and not with a machine's;
#   - a missing directory, a link in a key's place, an encryption that fails and a
#     snapshot that cannot be destroyed each fail the run and record no time.
#     The first three leave everything else uploaded. PostgreSQL's job succeeds
#     all the same;
#   - after the loss of everything, the restored repository, its LFS object,
#     the media file and the artifacts are the former ones, and Synapse signs
#     with the former key.
#
# What it does not establish: R2, the real secrets, the nightly timer, retention
# over many nights, or Omnigent reading its artifacts.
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
      inherit (self.lib.postgresqlBackup) encryptedCopy metricsDirectory recipientsFile;
      keys = self.lib.ownCopyTestKeys { inherit pkgs lib; };
      material =
        pkgs.runCommand "service-files-backup-material"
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
      dataset = "zroot/state";
      state = "/state";
    in
    {
      testSizes.vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        service-files-backup-restore = {
          class = "medium";
          measured = false;
          reason = "one VM with ZFS starts PostgreSQL, Gitea and Synapse, runs the backup job seven times and restores once";
        };
      };
      vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        service-files-backup-restore = pkgs.testers.runNixOSTest {
          name = "service-files-backup-restore";
          requiredFeatures = {
            kvm = true;
            nixos-test = true;
          };
          qemu.forceAccel = true;
          node.pkgs = lib.mkForce fleetPkgs;
          nodes.machine =
            { config, ... }:
            let
              zfs = config.boot.zfs.package;
              synapse = config.services.matrix-synapse;
              localRepository = {
                repository = lib.mkForce "/var/lib/restic-test";
                extraOptions = lib.mkForce [ ];
                passwordFile = "/etc/restic-test-password";
                environmentFile = null;
              };
            in
            {
              imports = [
                self.modules.nixos.node-exporter-textfile
                self.modules.nixos.postgresql-collation
                self.modules.nixos.postgresql-backup
                self.modules.nixos.service-files-backup
                self.modules.nixos.omnigent
              ];
              system.stateVersion = lib.trivial.release;
              virtualisation.memorySize = 3072;
              virtualisation.cores = 2;
              virtualisation.emptyDiskImages = [ 1024 ];
              boot.supportedFilesystems = [ "zfs" ];
              networking.hostId = "8425e349";

              # The dataset, made before its mount.
              systemd.services.test-pool = {
                wantedBy = [ "zfs-import.target" ];
                requiredBy = [ "state.mount" ];
                before = [
                  "zfs-import-zroot.service"
                  "zfs-import.target"
                  "state.mount"
                ];
                after = [
                  "systemd-modules-load.service"
                  "systemd-udev-settle.service"
                ];
                unitConfig.DefaultDependencies = false;
                path = [ zfs ];
                serviceConfig = {
                  Type = "oneshot";
                  RemainAfterExit = true;
                };
                script = ''
                  if ! zpool list zroot >/dev/null 2>&1; then
                    zpool create -f -o cachefile=none -O mountpoint=none -O canmount=off zroot /dev/vdb
                    zfs create -o canmount=noauto -o mountpoint=${state} ${dataset}
                  fi
                '';
              };
              virtualisation.fileSystems.${state} = {
                device = dataset;
                fsType = "zfs";
                options = [ "zfsutil" ];
              };
              # Synapse's module makes its directory with the account, before the
              # dataset is mounted over it.
              systemd.tmpfiles.rules = [
                "d ${state}/matrix-synapse 0700 matrix-synapse matrix-synapse -"
                "d ${state}/omnigent 0700 omnigent omnigent -"
              ];

              vanixiets.postgresqlBackup.enable = true;
              services = {
                postgresql.enable = true;
                prometheus.exporters.node.enable = true;
                restic.backups.postgresql = localRepository;
                gitea = {
                  enable = true;
                  stateDir = "${state}/gitea";
                  database.type = "postgres";
                  lfs.enable = true;
                  settings.server = {
                    HTTP_PORT = 3000;
                    ROOT_URL = "http://localhost:3000/";
                  };
                };
                matrix-synapse = {
                  enable = true;
                  dataDir = "${state}/matrix-synapse";
                  settings = {
                    server_name = "example.test";
                    database = {
                      name = "sqlite3";
                      args.database = "${state}/matrix-synapse/homeserver.db";
                    };
                    registration_shared_secret = "invented-shared-secret";
                  };
                };
                omnigent = {
                  enable = true;
                  package = pkgs.writeShellScriptBin "omnigent" "exit 1";
                  artifactDirectory = "${state}/omnigent/artifacts";
                  domain = "omnigent.example.test";
                  oidc.issuer = "https://accounts.example.test";
                  oidc.clientId = "omnigent";
                };
                # Omnigent's module brings it, for a server that does not run.
                nginx.enable = lib.mkForce false;
              };
              systemd.services.omnigent.enable = false;

              environment.etc = {
                "restic-test-password".text = "restic-test-password";
                ${recipientsFile}.source = lib.mkForce "/run/test-recipients";
              };
              environment.systemPackages = [
                config.services.gitea.package
                keys.softRootKey
                pkgs.age
                pkgs.curl
                pkgs.git
                pkgs.git-lfs
                pkgs.jq
                (pkgs.writeShellScriptBin "add-matrix-account" ''
                  exec ${lib.getExe' synapse.package "register_new_matrix_user"} \
                    -u ada -p invented-password --no-admin -k invented-shared-secret http://127.0.0.1:8008
                '')
              ];
            };

          testScript = ''
            import json
            import shlex

            JOB = "restic-backups-service-files"
            SNAPSHOT = "${dataset}@service-files"
            KEYS = "${material}"
            ENCRYPTED = "${encryptedCopy "service-files"}"
            ARTIFACT = "${state}/omnigent/artifacts/session/report.txt"
            SIGNING_KEY = "${state}/matrix-synapse/homeserver.signing.key"
            SECRET_KEY = "${state}/gitea/custom/conf/secret_key"
            TOKEN_KEY = "${state}/gitea/data/jwt/private.pem"
            QUIET = " ".join([
                "${state}/gitea/repositories",
                "${state}/gitea/data/lfs",
                "${state}/matrix-synapse/media_store",
                "${state}/omnigent/artifacts",
                SIGNING_KEY,
                SECRET_KEY,
            ])
            MATRIX = "http://127.0.0.1:8008/_matrix"
            GOOD_RECIPIENTS = "rm -f /run/test-recipients && cp ${material}/recipients /run/test-recipients"


            def files() -> str:
                """Owner, mode, path and checksum of every file that nothing changes meanwhile."""
                listing = machine.succeed(f"find {QUIET} -type f -printf '%u:%g %m %p\\n' | sort")
                return listing + machine.succeed(f"find {QUIET} -type f -print0 | sort -z | xargs -0 sha256sum")


            def recorded_time(part: str) -> int:
                return int(machine.succeed(f"cat ${metricsDirectory}/{part}"))


            def run_job() -> bool:
                machine.succeed("systemctl reset-failed")
                status, _ = machine.execute(f"systemctl start {JOB}.service")
                return status == 0


            def restored(directory: str) -> None:
                """Unpack the newest copy into a new directory."""
                newest = json.loads(machine.succeed("restic-service-files snapshots --json"))[-1]["id"]
                machine.succeed(f"mkdir -m 700 {directory}")
                machine.succeed(f"restic-service-files restore {newest} --target {directory}")


            def leftover() -> bool:
                return SNAPSHOT in machine.succeed("zfs list -H -t snapshot -o name")


            def ask(url: str, token: str, *options: str) -> str:
                return machine.succeed(shlex.join(["curl", "-sSf", "-H", f"Authorization: Bearer {token}", *options, url]))


            machine.wait_for_unit("multi-user.target")
            machine.wait_for_unit("matrix-synapse.service")
            machine.wait_for_open_port(3000)
            machine.wait_for_file("${metricsDirectory}/service-files")
            machine.succeed(GOOD_RECIPIENTS)

            with subtest("the three services keep files"):
                machine.succeed(
                    "cd ${state}/gitea && runuser -u gitea -- env GITEA_WORK_DIR=${state}/gitea "
                    "GITEA_CUSTOM=${state}/gitea/custom HOME=${state}/gitea gitea admin user create --username ada "
                    "--password invented-password --email ada@example.test --must-change-password=false"
                )
                machine.succeed(
                    "curl -sSf -H 'Content-Type: application/json' "
                    "-d '{\"name\":\"demo\"}' http://ada:invented-password@localhost:3000/api/v1/user/repos"
                )
                machine.succeed(
                    """
                    set -e
                    git init -q -b main /root/demo && cd /root/demo
                    git lfs install --local && git lfs track '*.bin'
                    head -c 100000 /dev/urandom > large.bin
                    git add -A
                    git -c user.name=ada -c user.email=ada@example.test commit -q -m first
                    git remote add origin http://ada:invented-password@localhost:3000/ada/demo.git
                    git push -q origin main
                    """
                )
                machine.succeed("find ${state}/gitea/data/lfs -type f | grep .")
                machine.succeed("add-matrix-account")
                login = {"type": "m.login.password", "identifier": {"type": "m.id.user", "user": "ada"}, "password": "invented-password"}
                token = json.loads(machine.succeed(shlex.join(["curl", "-sSf", "-d", json.dumps(login), f"{MATRIX}/client/v3/login"])))["access_token"]
                upload = ["-H", "Content-Type: application/octet-stream", "--data-binary", "@/root/demo/large.bin"]
                media = json.loads(ask(f"{MATRIX}/media/v3/upload", token, *upload))["content_uri"].removeprefix("mxc://")
                signs_with = json.loads(machine.succeed(f"curl -sSf {MATRIX}/key/v2/server"))["verify_keys"]
                assert signs_with, "Synapse names no signing key"
                machine.succeed(f"install -d -o omnigent -g omnigent -m 700 $(dirname {ARTIFACT})")
                machine.succeed(f"echo before > {ARTIFACT} && chown omnigent:omnigent {ARTIFACT}")
                before = files()

            with subtest("the copy holds one instant, and the snapshot goes although a namespace was copied meanwhile"):
                started = int(machine.succeed("date +%s"))
                # age waits for the recipients, after the snapshot and before the upload.
                machine.succeed("rm /run/test-recipients && mkfifo /run/test-recipients")
                machine.succeed(f"systemctl start --no-block {JOB}.service")
                machine.wait_until_succeeds("pgrep -f '[a]ge -R'")
                assert leftover(), "the job encrypts without a snapshot"
                machine.succeed("systemd-run --unit bystander -p PrivateMounts=yes sleep infinity")
                machine.succeed(f"echo after > {ARTIFACT}")
                machine.succeed("cat ${material}/recipients > /run/test-recipients")
                machine.wait_until_succeeds(f"systemctl show -P ActiveState {JOB} | grep -xE 'inactive|failed'")
                result = machine.succeed(f"systemctl show -P Result {JOB}").strip()
                assert result == "success", machine.succeed(f"journalctl -u {JOB} -o cat")
                machine.succeed("systemctl is-active bystander.service")
                assert not leftover(), "the job left its snapshot"
                machine.succeed(GOOD_RECIPIENTS)
                restored("/root/first")
                held = machine.succeed(f"cat /root/first{ARTIFACT}").strip()
                assert held == "before", f"the copy holds what was written after its snapshot: {held}"
                machine.succeed(f"echo before > {ARTIFACT}")
                recorded = recorded_time("service-files")
                assert recorded >= started, "the successful run recorded no time"

            with subtest("no key can be read in the copy, and only the root and recovery keys open them"):
                machine.succeed(f"awk '{{ print $3 }}' {SIGNING_KEY} > /root/secrets")
                machine.succeed(f"(cat {SECRET_KEY}; echo; sed -n 2p {TOKEN_KEY}) >> /root/secrets")
                assert machine.succeed("grep -c . /root/secrets").strip() == "3", "not three secrets to look for"
                for live in (SIGNING_KEY, SECRET_KEY, TOKEN_KEY):
                    machine.succeed(f"grep -F -f <(grep . /root/secrets) {live} >/dev/null")
                status, found = machine.execute("grep -rlaF -f <(grep . /root/secrets) /root/first")
                assert status == 1, f"a key stands in the copy: {found}"
                for key in ("root-1", "root-2", "recovery"):
                    names = machine.succeed(f"age -d -i {KEYS}/{key} /root/first{ENCRYPTED} | tar -t").split()
                    assert sorted(names) == sorted([SECRET_KEY[1:], SIGNING_KEY[1:]]), f"{key}: {names}"
                refused = machine.fail(f"age -d -i {KEYS}/machine -o /root/opened /root/first{ENCRYPTED} 2>&1")
                assert "no identity matched any of the recipients" in refused, refused

            faults = {
                "missing": (
                    "mv ${state}/omnigent/artifacts /root/aside",
                    "mv /root/aside ${state}/omnigent/artifacts",
                    "${state}/omnigent/artifacts is missing",
                    [ENCRYPTED, "${state}/gitea/repositories"],
                    ARTIFACT,
                ),
                "link": (
                    f"mv {SIGNING_KEY} /root/aside && ln -s /root/aside {SIGNING_KEY}",
                    f"rm {SIGNING_KEY} && mv /root/aside {SIGNING_KEY}",
                    f"{SIGNING_KEY} is missing or empty, or a link",
                    [ENCRYPTED, ARTIFACT],
                    SIGNING_KEY,
                ),
                "not-encrypted": (
                    "echo nobody > /run/test-recipients",
                    GOOD_RECIPIENTS,
                    "the keys could not be encrypted",
                    [ARTIFACT, "${state}/gitea/repositories"],
                    ENCRYPTED,
                ),
            }
            for fault, (plant, mend, reason, kept, absent) in faults.items():
                with subtest(f"{fault}: the run uploads the rest, fails and records no time"):
                    machine.succeed(plant)
                    succeeded = run_job()
                    machine.succeed(mend)
                    assert not succeeded, f"the run succeeded with the fault {fault}"
                    journal = machine.succeed(f"journalctl -u {JOB} -o cat")
                    assert reason in journal, journal
                    assert recorded_time("service-files") == recorded, "the failed run recorded a time"
                    assert not leftover(), "the failed run left its snapshot"
                    restored(f"/root/{fault}")
                    for path in kept:
                        machine.succeed(f"test -e /root/{fault}{path}")
                    machine.succeed(f"test ! -e /root/{fault}{absent} && test ! -L /root/{fault}{absent}")

            with subtest("a snapshot that cannot be destroyed fails the next run, and a leftover one does not"):
                machine.succeed(f"zfs snapshot {SNAPSHOT} && zfs hold test {SNAPSHOT}")
                assert not run_job(), "the run succeeded on a former snapshot"
                assert recorded_time("service-files") == recorded, "the failed run recorded a time"
                machine.succeed(f"systemctl start restic-backups-postgresql.service && zfs release test {SNAPSHOT}")
                assert leftover(), "nothing is left over to begin with"
                assert run_job(), machine.succeed(f"journalctl -u {JOB} -o cat")
                assert not leftover(), "the job left its snapshot"
                assert recorded_time("service-files") > recorded, "the successful run recorded no time"
                assert files() == before, "the files differ from those before the faults"

            with subtest("everything is lost, and the runbook's commands bring it back"):
                machine.succeed(
                    "systemctl stop gitea matrix-synapse && rm -rf ${state}/gitea/repositories ${state}/gitea/data "
                    f"${state}/gitea/custom ${state}/matrix-synapse/media_store {SIGNING_KEY} ${state}/omnigent/artifacts"
                )
                # A rebuilt host has started its services, so new keys are in the way.
                machine.succeed("systemd-tmpfiles --create --prefix=${state}")
                machine.succeed("systemctl start gitea matrix-synapse")
                strange = json.loads(machine.succeed(f"curl -sSf {MATRIX}/key/v2/server"))["verify_keys"]
                assert strange != signs_with, "the lost key is still there"
                machine.succeed(
                    f"""
                    set -e
                    systemctl stop gitea matrix-synapse
                    mkdir -m 700 /root/f /root/f-before
                    restic-service-files restore latest --target /root/f
                    restic-service-files dump latest {ENCRYPTED} | age -d -i {KEYS}/root-1 | tar -x -C /root/f
                    for path in gitea/repositories gitea/data gitea/custom/conf/secret_key \
                        matrix-synapse/media_store matrix-synapse/homeserver.signing.key omnigent/artifacts; do
                      [ -e /root/f${state}/$path ] || {{ echo "$path was not fetched"; continue; }}
                      service=''${{path%%/*}}
                      mkdir -p /root/f-before/''${{path%/*}}
                      if [ -e ${state}/$path ]; then mv ${state}/$path /root/f-before/$path; fi
                      mv /root/f${state}/$path ${state}/$path
                      chown -R $service:$service ${state}/$path
                    done
                    find ${state}/gitea/repositories -name '*.lock' -print -delete
                    systemctl start gitea matrix-synapse
                    """
                )
                assert files() == before, "the restored files differ from the lost ones"

            with subtest("Gitea and Synapse serve what was lost"):
                machine.wait_for_open_port(3000)
                machine.succeed("git clone -q http://ada:invented-password@localhost:3000/ada/demo.git /root/clone")
                machine.succeed("cd /root/clone && git lfs install --local && git lfs pull && cmp large.bin /root/demo/large.bin")
                ask(f"{MATRIX}/client/v1/media/download/{media}", token, "-o", "/root/media")
                machine.succeed("cmp /root/media /root/demo/large.bin")
                back = json.loads(machine.succeed(f"curl -sSf {MATRIX}/key/v2/server"))["verify_keys"]
                assert back == signs_with, f"Synapse signs with {list(back)}, not with {list(signs_with)}"
          '';
        };
      };
    };
}
