# vmTests.x86_64-linux.fleet-deployer: the fleet deployer's request path end
# to end in two QEMU VMs.
#
# `deployer` imports flake.modules.nixos.fleet-deployer with its fleet
# defaults replaced. A local bare repository stands in for the forge, a
# file:// binary cache for niks3 and a recording ntfy-send for ntfy. Three
# stubs stand in for what needs the real flake and clan: resolveCommand reads
# the closure a test commit names, varsCheckCommand fails when a commit
# carries `vars-broken`, and cacheCheckCommand reads the stand-in cache. The
# deploy step is the request command's own, with no stand-in: it compares the
# target's machine key with the commit's sops/machines/<machine>/key.json,
# then switches over SSH and, once the target is confirmed and healthy, makes
# the system the one it starts from.
#
# `target` imports the deploy record, the rollback watcher and sops-nix with a
# throwaway machine key. Its specialisations are the configurations deployed:
#   - `next` (a unit that reads a sops secret);
#   - `slow` (an activation that takes 3 s before its deploy record);
#   - `half` (an activation that writes its deploy record and exits before
#     relinking /run/current-system);
#   - `broken` (a failing unit);
#   - `isolated` (a firewall dropping the deployer's SSH).
#
# Requests arrive through sshd's forced command with nixpkgs' snake-oil key.
# Cases, a number in brackets being the request's exit status:
#   - a merged commit deployed by a deployer holding no age identity, leaving
#     the target's machine key byte for byte and its modification time as they
#     were, with the secret-reading unit running (0);
#   - a target whose key file holds none of the keys the commit names refused
#     and not activated (3);
#   - an unmerged commit and a host outside the requester's reach refused
#     before any connection to the target (3);
#   - an uncached closure and a failed vars check refused (3);
#   - a held host lock (4);
#   - a stopped sshd (5, within 15 s, no host lock taken);
#   - a target restarted between the arming and the activation (6, not
#     activated);
#   - two concurrent requests serialised;
#   - a half activation (7);
#   - a failed unit (7, kept, not the start-up system);
#   - a deploy that cuts SSH rolled back by the target itself and read back on
#     its previous closure, which is not its start-up system either (8);
#   - the system profile and GRUB's default after the deploys, the restart, the
#     failed unit and the rollback;
#   - one notice per request, high priority for 3, 7 and 8;
#   - the key check failing on a widened key file, and in a switch when a key
#     does not match, which fails the switch;
#   - the keys unit making the deployer's classical and post-quantum age
#     identities;
#   - the key check over the registry's recipient against each set of
#     identities on disk;
#   - a deploy of the deployer itself, reached over loopback, whose switch
#     restarts sshd and replaces the request command while the request runs;
#   - every login of the deployer on a target, which authorizes both of its
#     generated keys, made with the RSA key.
#
# It establishes nothing about clan, the forge, niks3, ntfy or darwin, which
# the change's verification observes on the fleet.
{ self, inputs, ... }:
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
      nodePkgs = fleetPkgs;
      keys = import (pkgs.path + "/nixos/tests/ssh-keys.nix") pkgs;
      # Every stand-in needs what clan and nix need from their environment: a
      # writable HOME, XDG_RUNTIME_DIR (clan's cache) and TMPDIR. It also
      # records what it got, so the test sees the environment the request
      # command gives the stand-ins, including that no sops identity is
      # handed over.
      stub =
        name: text:
        lib.getExe (
          pkgs.writeShellApplication {
            inherit name;
            runtimeInputs = [
              pkgs.coreutils
              pkgs.jq
            ];
            text = ''
              [ -n "''${HOME:-}" ] && [ -w "$HOME" ] || { echo "${name}: HOME unusable" >&2; exit 90; }
              mkdir -p "''${XDG_RUNTIME_DIR:?}/clan-cache" || { echo "${name}: XDG_RUNTIME_DIR unusable" >&2; exit 91; }
              [ -w "''${TMPDIR:-/tmp}" ] || { echo "${name}: TMPDIR unusable" >&2; exit 92; }
              printf 'HOME=%s\nXDG_RUNTIME_DIR=%s\nTMPDIR=%s\nSOPS_AGE_KEY_FILE=%s\n' "$HOME" "$XDG_RUNTIME_DIR" "''${TMPDIR:-}" "''${SOPS_AGE_KEY_FILE:-unset}" >/var/lib/fleet-deployer/stub-env
              ${text}
            '';
          }
        );
      recordingNtfySend = pkgs.writeShellApplication {
        name = "ntfy-send";
        text = ''
          printf '%s\t%s\t%s\n' "$1" "''${2:-}" "''${*:3}" >>/var/lib/fleet-deploy-notify/posts
        '';
      };
      # $1 must be `git+file://<worktree>?rev=<commit>`; sets $tree.
      worktreeOf = ''
        case "$1" in
          git+file://*\?rev=*) ;;
          *) echo "not a git flake reference pinned to a commit: $1" >&2; exit 93 ;;
        esac
        tree=''${1#git+file://}
        tree=''${tree%%\?*}
      '';
      # A throwaway machine key and a second one, the key.json files naming
      # each, and a secret encrypted to the first.
      machineKeys =
        pkgs.runCommand "fleet-deployer-test-machine-keys"
          {
            nativeBuildInputs = [
              nodePkgs.age
              nodePkgs.sops
            ];
          }
          ''
            export HOME=$TMPDIR
            mkdir $out
            for name in key other; do
              age-keygen -o $out/$name.txt 2>/dev/null
              printf '[{"publickey":"%s","type":"age"}]' "$(age-keygen -y $out/$name.txt)" >$out/$name.json
            done
            printf 'fixture: secret-value\n' >plain.yaml
            sops --config /dev/null encrypt --age "$(age-keygen -y $out/key.txt)" plain.yaml >$out/secret.yaml
          '';
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.vmTests.fleet-deployer = {
        class = "medium";
        reason = "two VM boots and a restart, eleven deploys each activating a specialisation, and a rollback that waits out the target's confirmation window";
      };
      vmTests.fleet-deployer = pkgs.testers.runNixOSTest (
        { nodes, ... }:
        let
          base = nodes.target.system.build.toplevel;
          # The resolved store path, which activation records as $systemConfig.
          spec = name: "${nodes.target.specialisation.${name}.configuration.system.build.toplevel}";
          switched = "${nodes.deployer.specialisation.switched.configuration.system.build.toplevel}";
          # The deployer's configuration with an SSH that stops before the
          # activating command until the test lets it go on.
          pausedConfig = pkgs.writeText "fleet-deploy-paused.json" (
            builtins.toJSON (
              nodes.deployer.services.fleet-deployer.requestConfig
              // {
                agePackage = "${nodePkgs.age}";
                sshCommand = pkgs.writeShellScript "paused-ssh" ''
                  case $2 in
                    *"switch-to-configuration test"*)
                      touch /tmp/paused/arrived
                      until [ -e /tmp/paused/go ]; do sleep 0.2; done
                      ;;
                  esac
                  exec ssh -i /var/lib/fleet-deployer/keys/id_rsa -o IdentitiesOnly=yes -o BatchMode=yes \
                    -o ConnectTimeout=5 "$1" "$2"
                '';
              }
            )
          );
        in
        {
          name = "fleet-deployer";
          requiredFeatures = {
            kvm = true;
            nixos-test = true;
          };
          qemu.forceAccel = true;
          node.pkgs = lib.mkForce nodePkgs;
          nodes.deployer =
            { nodes, ... }:
            {
              imports = [
                self.modules.nixos.fleet-deployer
                self.modules.nixos.deploy-record
              ];
              config = {
                services.openssh.enable = true;
                # Deploying the deployer itself: a generation whose request
                # command (its config) and sshd differ, switched to while the
                # request that deploys it runs.
                specialisation.switched.configuration = {
                  services.fleet-deployer.requestConfig.generation = "switched";
                  services.openssh.settings.LoginGraceTime = 119;
                };
                services.fleet-deployer = {
                  ntfySend = recordingNtfySend;
                  notifyTokenFile = "/dev/null";
                  # The VM generates its own keys, which are not the committed ones.
                  keys = null;
                  requesterLines = [
                    ''restrict,command="/run/current-system/sw/bin/fleet-deploy-request op" ${keys.snakeOilPublicKey}''
                  ];
                  requestConfig = {
                    targets = {
                      target = {
                        class = "nixos";
                        deployUser = "root";
                        targetHost = "root@target";
                      };
                      other = {
                        class = "nixos";
                        deployUser = "root";
                        targetHost = "root@other";
                      };
                      deployer = {
                        class = "nixos";
                        deployUser = "root";
                        targetHost = "root@deployer";
                      };
                    };
                    machines = [
                      "target"
                      "deployer"
                    ];
                    requesters.op = [
                      "target"
                      "deployer"
                    ];
                    cacheStore = "file:///var/lib/test-cache";
                    requireRelease = false;
                    source = {
                      address = "/srv/forge.git";
                      directory = ".";
                      environment = { };
                    };
                    stateDir = "/var/lib/fleet-deployer";
                    runDir = "/run/fleet-deployer";
                    # Short waits for the cases that wait them out. lockWait
                    # outlasts a whole deploy holding the host lock, so the
                    # serialisation case's queued request is not busy. The
                    # watcher rolls back no sooner than confirmWindow after
                    # the switch ended, which is after the relink. A deploy that cuts SSH has its probe fail
                    # at most 10 s after the cut (last poll 4 s, settle 1 s,
                    # probeTimeout 5 s), and the cut follows the relink by
                    # the firewall reload. confirmWindow therefore exceeds
                    # the time from the relink to the cut plus 10 s, and the
                    # probe fails while SSH is cut.
                    lockWait = 15;
                    slots = 2;
                    probeTimeout = 5;
                    settle = 1;
                    confirmWindow = 20;
                    activationWait = 120;
                    rollbackGrace = 60;
                    cominWait = 30;
                    # The stand-ins receive the flake reference the real steps use;
                    # each refuses anything but a git reference pinned to a commit
                    # and reads the commit's files from the worktree it names.
                    resolveCommand = stub "resolve" ''
                      ${worktreeOf}
                      host=root@target
                      if [ -e "$tree/host" ]; then host=$(cat "$tree/host"); fi
                      jq -n --arg c "$(cat "$tree/closure")" --arg h "$host" '{closure: $c, targetHost: $h}'
                    '';
                    varsCheckCommand = stub "vars-check" ''
                      ${worktreeOf}
                      test ! -e "$tree/vars-broken"
                    '';
                    cacheCheckCommand = stub "cache-check" ''test -e "/var/lib/test-cache/$(basename "$1")"'';
                  };
                };
                programs.ssh.extraConfig = "StrictHostKeyChecking no";
                # The test forge is owned by root and fetched by fleet-deployer.
                programs.git = {
                  enable = true;
                  config.safe.directory = "*";
                };
                environment.systemPackages = [
                  pkgs.git
                  pkgs.nix
                  pkgs.age
                  nodePkgs.fleet-deploy-watch
                ];
                nix.settings.experimental-features = [ "nix-command" ];
              };
            };

          nodes.target =
            { nodes, pkgs, ... }:
            {
              imports = [
                self.modules.nixos.deploy-record
                inputs.sops-nix.nixosModules.sops
              ];
              services.openssh.enable = true;
              # The age the deploy step substitutes on a target, already in
              # this store: the deployer's own.
              environment.systemPackages = [
                pkgs.fleet-deploy-watch
                pkgs.age
              ];
              nix.settings.experimental-features = [ "nix-command" ];
              # The machine key the test installs, as clan's upload does.
              sops.age.keyFile = "/var/lib/sops-nix/key.txt";
              sops.age.sshKeyPaths = [ ];
              sops.gnupg.sshKeyPaths = [ ];
              # The secret file is a build output; validating it would read
              # it during evaluation.
              sops.validateSopsFiles = false;
              specialisation = {
                next.configuration =
                  { config, ... }:
                  {
                    environment.etc."deployed".text = "next";
                    sops.secrets.fixture.sopsFile = "${machineKeys}/secret.yaml";
                    systemd.services.reads-secret = {
                      wantedBy = [ "multi-user.target" ];
                      serviceConfig = {
                        Type = "oneshot";
                        RemainAfterExit = true;
                      };
                      script = ''test "$(cat ${config.sops.secrets.fixture.path})" = secret-value'';
                    };
                  };
                # The record comes after the sleep, so a second request
                # appending its hold before the first's activation line shows
                # two deploys at once.
                slow.configuration.system.activationScripts = {
                  slow.text = "sleep 3";
                  deploy-record.deps = [ "slow" ];
                };
                # An activation that writes its deploy record and exits 0
                # without relinking /run/current-system: a half switch.
                half.configuration.system.activationScripts.zz-half = {
                  deps = [ "deploy-record" ];
                  text = "exit 0";
                };
                broken.configuration.systemd.services.broken = {
                  wantedBy = [ "multi-user.target" ];
                  serviceConfig.Type = "oneshot";
                  script = "exit 1";
                };
                # In nixos-fw, which every firewall reload flushes, so the
                # rollback to `broken` restores SSH and the deployer can read
                # the target back on its previous closure.
                isolated.configuration.networking.firewall.extraCommands = ''
                  iptables -I nixos-fw -s ${nodes.deployer.networking.primaryIPAddress} -p tcp --dport 22 -j DROP
                  ip6tables -I nixos-fw -s ${nodes.deployer.networking.primaryIPv6Address} -p tcp --dport 22 -j DROP
                '';
              };
            };

          testScript = ''
            import calendar, json, os, re, shlex, time

            start_all()
            target.wait_for_unit("sshd.service")
            deployer.wait_for_unit("multi-user.target")
            deployer.wait_for_unit("fleet-deployer-keys.service")
            deployer.succeed("systemctl start fleet-deployer-keycheck.service")
            # The deployer offers the RSA key; the targets authorize it and the
            # Ed25519 key beside it, as every target does while both are declared.
            deployer.succeed("test \"$(stat -c '%a %U' /var/lib/fleet-deployer/keys/id_rsa)\" = '400 fleet-deployer'")
            deployer.succeed("ssh-keygen -l -f /var/lib/fleet-deployer/keys/id_rsa.pub | grep '^4096 .* (RSA)$' >/dev/null")
            offered = deployer.succeed("ssh-keygen -l -E sha256 -f /var/lib/fleet-deployer/keys/id_rsa.pub").split()[1]

            pubs = [deployer.succeed(f"cat /var/lib/fleet-deployer/keys/{f}.pub").strip() for f in ("id_rsa", "id_ed25519")]
            deployer_ip = "${nodes.deployer.networking.primaryIPAddress},${nodes.deployer.networking.primaryIPv6Address}"
            target.succeed("mkdir -p /root/.ssh && chmod 700 /root/.ssh")
            for pub in pubs:
                line = 'from="%s",restrict %s' % (deployer_ip, pub)
                target.succeed(f"echo {shlex.quote(line)} >> /root/.ssh/authorized_keys")

            deployer.succeed("install -m 600 ${keys.snakeOilPrivateKey} /root/requester")
            deployer.succeed("mkdir -p /var/lib/test-cache")
            # Each host's machine key, installed as clan's upload leaves it.
            for machine in (target, deployer):
                machine.succeed("install -d -m 700 /var/lib/sops-nix && install -m 600 ${machineKeys}/key.txt /var/lib/sops-nix/key.txt")
            # Each host's system profile, which an installed host has.
            target.succeed("nix-env -p /nix/var/nix/profiles/system --set ${base}")
            deployer.succeed("nix-env -p /nix/var/nix/profiles/system --set ${nodes.deployer.system.build.toplevel}")

            # The forge: main carries `next`; a branch carries `broken` unmerged.
            # Every commit names the installed key for both machines unless
            # its files say otherwise.
            def commit(name, files, branch="main"):
                script = (
                    f"cd /srv/work && git checkout -q -B {branch} && rm -rf closure host vars-broken sops"
                    " && mkdir -p sops/machines/target sops/machines/deployer"
                    " && cp ${machineKeys}/key.json sops/machines/target/ && cp ${machineKeys}/key.json sops/machines/deployer/"
                )
                for path, text in files.items():
                    script += f" && printf %s {shlex.quote(text)} > {path}"
                script += f" && git add -A && git commit -q --allow-empty -m {name} && git push -q -f origin {branch}"
                deployer.succeed(script, timeout=30)
                return deployer.succeed("git -C /srv/work rev-parse HEAD", timeout=30).strip()

            deployer.succeed(
                "git init -q --bare /srv/forge.git"
                " && git init -q /srv/work && cd /srv/work && git config user.email t@t && git config user.name t"
                " && git remote add origin /srv/forge.git"
            )
            # The stand-in cache holds a marker per built closure.
            for closure in ("${spec "next"}", "${spec "slow"}", "${spec "half"}", "${spec "broken"}", "${spec "isolated"}", "${switched}"):
                deployer.succeed(f"touch /var/lib/test-cache/$(basename {closure})")

            def request(command, expect):
                status, out = deployer.execute(
                    f"ssh -i /root/requester -o StrictHostKeyChecking=no fleet-deployer@localhost {shlex.quote(command)}"
                )
                print(out)
                assert status == expect, (command, status, expect)
                return out

            def records():
                text = deployer.succeed("cat /var/lib/fleet-deployer/requests.jsonl", timeout=30)
                return [json.loads(line) for line in text.splitlines()]

            def current():
                return target.succeed("readlink -f /run/current-system", timeout=30).strip()

            def starts_from(machine=target):
                """The system `machine` starts from: its system profile, which
                GRUB's default entry names too."""
                profile = machine.succeed("readlink -f /nix/var/nix/profiles/system", timeout=30).strip()
                menu = machine.succeed("cat /boot/grub/grub.cfg", timeout=30)
                first = re.search(r"^menuentry .*?\binit=(\S+)/init\b", menu, re.DOTALL | re.MULTILINE)
                assert first and re.search(r"^\s*set default=0$", menu, re.MULTILINE), menu
                assert first.group(1) == profile, (first.group(1), profile)
                return profile

            def machine_key():
                """The target's key file: its digest, modification time, inode and mode."""
                return target.succeed(
                    "sha256sum /var/lib/sops-nix/key.txt && stat -c '%y %i %a' /var/lib/sops-nix/key.txt"
                )

            def activations():
                return int(target.succeed("grep -c '\"kind\":\"activation\"' /var/log/deploy-record.jsonl || true").strip())

            def accepted():
                return int(target.succeed("journalctl -u sshd --no-pager | grep -c 'Accepted publickey' || true").strip())

            def root_logins(machine):
                """The fingerprint of the key each root login on `machine` was accepted with."""
                return machine.succeed(
                    "journalctl -u sshd --no-pager | grep 'Accepted publickey for root ' | grep -o 'SHA256:[^ ]*' || true"
                ).split()

            age_dir = "/var/lib/fleet-deployer/keys"

            with subtest("a deployer holding no age identity deploys and leaves the target's machine key as it was"):
                deployer.succeed(f"mkdir -p /root/held-age && mv {age_dir}/age* /root/held-age/")
                deployer.fail(f"ls {age_dir}/age*")
                key_before = machine_key()
                c1 = commit("next", {"closure": "${spec "next"}"})
                request("deploy target", 0)
                assert current() == "${spec "next"}"
                last = json.loads(target.succeed("tail -n1 /var/log/deploy-record.jsonl"))
                assert last["closure"] == "${spec "next"}", last
                assert records()[-1]["outcome"] == "deployed" and records()[-1]["commit"] == c1
                assert starts_from() == "${spec "next"}"
                # sops-nix installed the secret with the key already on the
                # target, and the unit reading it runs on the new system.
                target.succeed("systemctl is-active reads-secret.service")
                key_after = machine_key()
                print(f"machine key before: {key_before!r}, after: {key_after!r}")
                assert key_after == key_before, (key_before, key_after)
                got = dict(entry.split("=", 1) for entry in deployer.succeed("cat /var/lib/fleet-deployer/stub-env").splitlines())
                assert got["SOPS_AGE_KEY_FILE"] == "unset", got
                deployer.succeed(f"mv /root/held-age/age* {age_dir}/")

            with subtest("a target whose key file holds none of the keys the commit names is not activated"):
                running, key_before, before = current(), machine_key(), activations()
                other = deployer.succeed("cat ${machineKeys}/other.json")
                commit("other-key", {"closure": "${spec "broken"}", "sops/machines/target/key.json": other})
                out = request("deploy target", 3)
                assert ", but sops/machines/target/key.json lists" in out, out
                refused = records()[-1]
                assert refused["outcome"] == "refused", refused
                assert current() == running
                assert activations() == before, "the target was activated"
                assert machine_key() == key_before
                # An earlier deploy's watcher may still be ending; the refused
                # request armed none of its own and started no switch.
                target.fail(f"journalctl --no-pager | grep -e 'fleet-deploy-watch {refused['id']}' -e 'fleet-deploy-switch-{refused['id']}' >/dev/null")

            with subtest("the keys unit makes a classical and a post-quantum age identity"):
                for f in ("age.key", "age-pq.key", "age-pq.pub", "age-keys.txt"):
                    deployer.succeed(f"test \"$(stat -c '%a %U' {age_dir}/{f})\" = '400 fleet-deployer'")
                pq_recipient = deployer.succeed(f"cat {age_dir}/age-pq.pub").strip()
                classical_recipient = deployer.succeed(f"age-keygen -y {age_dir}/age.key").strip()
                assert pq_recipient.startswith("age1pq1"), pq_recipient
                assert pq_recipient == deployer.succeed(f"age-keygen -y {age_dir}/age-pq.key").strip()
                assert classical_recipient.startswith("age1") and not classical_recipient.startswith("age1pq1"), classical_recipient
                held = deployer.succeed(f"age-keygen -y {age_dir}/age-keys.txt").split()
                print(f"age-keys.txt holds: {[r[:16] for r in held]}")
                assert held == [pq_recipient, classical_recipient], held

            with subtest("a deploy of the running closure ends its watcher once confirmed"):
                # The link never changes, so only the confirmation ends the
                # watcher; it must not wait out activationWait.
                commit("again", {"closure": "${spec "next"}", "again": "1"})
                request("deploy target", 0)
                target.wait_until_succeeds(
                    "! systemctl list-units --no-legend --state=active,activating 'fleet-deploy-watch-*' | grep . >/dev/null",
                    timeout=10,
                )
                target.succeed("journalctl --no-pager -t fleet-deploy-watch | grep 'confirmed; the system did not change' >/dev/null")
                assert current() == "${spec "next"}"

            with subtest("a request in a hostile inherited environment still deploys"):
                # sshd or runuser may hand the account root's runtime directory, no HOME
                # and an unwritable TMPDIR; the request command must not use them.
                deployer.succeed("mkdir -p /run/user/0 /root/tmp && chmod 0700 /run/user/0 /root/tmp")
                status, out = deployer.execute(
                    "SSH_ORIGINAL_COMMAND='deploy target' XDG_RUNTIME_DIR=/run/user/0 TMPDIR=/root/tmp"
                    " runuser -m -u fleet-deployer -- env -u HOME /run/current-system/sw/bin/fleet-deploy-request op"
                )
                print(out)
                assert status == 0, (status, out)
                got = dict(entry.split("=", 1) for entry in deployer.succeed("cat /var/lib/fleet-deployer/stub-env").splitlines())
                assert got["HOME"] == "/var/lib/fleet-deployer", got
                assert got["XDG_RUNTIME_DIR"].startswith("/var/lib/fleet-deployer/"), got
                assert got["TMPDIR"].startswith("/var/lib/fleet-deployer/"), got
                deployer.succeed("test $(stat -c %a \"$(sed -n 's/^XDG_RUNTIME_DIR=//p' /var/lib/fleet-deployer/stub-env)\") = 700")

            with subtest("an unmerged commit and an unreachable host are refused without contacting the target"):
                before = accepted()
                c_feature = commit("feature", {"closure": "${spec "broken"}"}, branch="feature")
                deployer.succeed("cd /srv/work && git checkout -q main")
                request(f"deploy target {c_feature}", 3)
                request("deploy other", 3)
                request("deploy stibnite", 3)
                request("shell", 3)
                assert accepted() == before, "the target was contacted"

            with subtest("an uncached closure and a failed vars check are refused"):
                commit("base", {"closure": "${base}"})
                request("deploy target", 3)
                assert "not in" in records()[-1]["reason"]
                commit("vars", {"closure": "${spec "next"}", "vars-broken": "x"})
                request("deploy target", 3)
                assert "vars check" in records()[-1]["reason"]

            with subtest("a held host lock ends the request as busy"):
                commit("next-again", {"closure": "${spec "next"}"})
                lock = "/run/fleet-deployer/lock/target"
                deployer.succeed(f"systemd-run --unit=lock-holder -p User=fleet-deployer /run/current-system/sw/bin/flock {lock} /run/current-system/sw/bin/sleep infinity")
                deployer.wait_until_succeeds(f"test -e {lock} && ! flock -n {lock} true", timeout=10)
                request("deploy target", 4)
                deployer.succeed("systemctl stop lock-holder.service")
                deployer.wait_until_succeeds(f"flock -n {lock} true", timeout=10)

            with subtest("a target restarted between the arming and the activation is not activated"):
                commit("restarted", {"closure": "${spec "slow"}"})
                assert current() == starts_from() == "${spec "next"}"
                deployer.succeed("install -d -o fleet-deployer /tmp/paused", timeout=30)
                # The redirection must cover the whole background job: succeed
                # returns only once nothing holds its stdout. The driver sets
                # -e, which would end the job at the request's status.
                deployer.succeed(
                    "(set +e; SSH_ORIGINAL_COMMAND='deploy target' FLEET_DEPLOY_CONFIG=${pausedConfig}"
                    " runuser -m -u fleet-deployer -- ${nodePkgs.fleet-deploy-request}/bin/fleet-deploy-request op"
                    " > /tmp/paused.out 2>&1; echo $? > /tmp/paused.status) >/dev/null 2>&1 &",
                    timeout=30,
                )
                deployer.wait_for_file("/tmp/paused/arrived", timeout=60)
                target.succeed("systemctl list-units --no-legend --state=active 'fleet-deploy-watch-*' | grep . >/dev/null", timeout=30)
                # A power cut, and a start of the system GRUB starts by
                # default: QEMU loads the kernel itself, and the initrd
                # follows the last init= it is given.
                system = starts_from()
                target.succeed("sync", timeout=30)
                target.crash()
                os.environ["QEMU_KERNEL_PARAMS"] = f"init={system}/init"
                target.start()
                target.wait_for_unit("multi-user.target", timeout=90)
                target.wait_for_unit("sshd.service", timeout=30)
                deployer.succeed("touch /tmp/paused/go", timeout=30)
                deployer.wait_for_file("/tmp/paused.status", timeout=60)
                out = deployer.succeed("cat /tmp/paused.out", timeout=30)
                print(out)
                assert deployer.succeed("cat /tmp/paused.status", timeout=30).strip() == "6", out
                failed = records()[-1]
                assert f"fleet-deploy-watch-{failed['id']} no longer runs on root@target" in failed["reason"], failed
                target.succeed(f"grep -q '\"release\":\"{failed['hold']}\"' /var/log/deploy-record.jsonl", timeout=30)
                target.fail(f"journalctl --no-pager | grep 'fleet-deploy-switch-{failed['id']}' >/dev/null", timeout=30)
                target.fail("grep '\"kind\":\"activation\"' /var/log/deploy-record.jsonl | grep '\"closure\":\"${spec "slow"}\"' >/dev/null", timeout=30)
                assert current() == starts_from() == "${spec "next"}"

            with subtest("two concurrent requests are serialised"):
                commit("slow", {"closure": "${spec "slow"}"})
                mark = int(target.succeed("wc -l < /var/log/deploy-record.jsonl").strip())
                # The second request starts a second after the first, so it
                # arrives while the first holds the host lock and activates
                # for at least 3 s before its deploy record.
                deployer.succeed(
                    "for i in 1 2; do (date +%s.%N > /tmp/req$i.began; ssh -i /root/requester -o StrictHostKeyChecking=no fleet-deployer@localhost 'deploy target' > /tmp/req$i 2>&1; echo $? > /tmp/req$i.status) & sleep 1; done; wait"
                )
                deployer.wait_until_succeeds("test -e /tmp/req1.status && test -e /tmp/req2.status", timeout=120)
                assert deployer.succeed("cat /tmp/req1.status /tmp/req2.status").split() == ["0", "0"]
                lines = [json.loads(line) for line in target.succeed(f"tail -n +{mark + 1} /var/log/deploy-record.jsonl").splitlines()]
                steps = [line["kind"] for line in lines if line["kind"] in ("hold", "activation")]
                assert steps == ["hold", "activation", "hold", "activation"], lines
                first = next(r for r in records() if r["hold"] == lines[0]["hold"])
                first_finished = calendar.timegm(time.strptime(first["finished"], "%Y-%m-%dT%H:%M:%SZ"))
                second_began = float(deployer.succeed("cat /tmp/req2.began").strip())
                assert second_began < first_finished, ("the second request began after the first ended", second_began, first)
                assert starts_from() == "${spec "slow"}"

            with subtest("a stopped sshd ends the request as unreachable within 15 s"):
                target.succeed("systemctl stop sshd.service sshd.socket || systemctl stop sshd.service")
                deployer.succeed("rm -f /run/fleet-deployer/lock/target")
                started = time.monotonic()
                request("deploy target", 5)
                assert time.monotonic() - started < 15
                deployer.fail("test -e /run/fleet-deployer/lock/target")
                target.succeed("systemctl start sshd.service")
                target.wait_for_unit("sshd.service")

            with subtest("an activation that leaves the running system unchanged is unhealthy"):
                running = current()
                commit("half-switch", {"closure": "${spec "half"}"})
                out = request("deploy target", 7)
                assert f"the running system is {running}, not the deployed ${spec "half"}" in out, out
                last = json.loads(target.succeed("tail -n1 /var/log/deploy-record.jsonl"))
                assert last["closure"] == "${spec "half"}", last
                assert current() == running
                assert records()[-1]["outcome"] == "unhealthy", records()[-1]

            with subtest("a failed unit is reported and kept"):
                commit("broken", {"closure": "${spec "broken"}"})
                out = request("deploy target", 7)
                assert "failed unit broken.service" in out
                # The deployer confirms before it judges health, so the
                # watcher ends confirmed; unconfirmed, it would end only after
                # returning the target to its previous closure.
                target.wait_until_succeeds(
                    "! systemctl list-units --no-legend --state=active,activating 'fleet-deploy-watch-*' | grep . >/dev/null",
                    timeout=30,
                )
                assert current() == "${spec "broken"}", "an unhealthy deploy was rolled back"
                assert "a restart returns root@target to ${spec "slow"}" in out, out
                assert starts_from() == "${spec "slow"}"

            with subtest("a deploy that cuts SSH is rolled back by the target"):
                commit("isolated", {"closure": "${spec "isolated"}"})
                out = request("deploy target", 8)
                assert "returned to ${spec "broken"}" in out, out
                target.wait_until_succeeds("test \"$(readlink -f /run/current-system)\" = ${spec "broken"}", timeout=60)
                last = json.loads(target.succeed("tail -n1 /var/log/deploy-record.jsonl"))
                assert last["closure"] == "${spec "broken"}" and last["previous_closure"] == "${spec "isolated"}", last
                assert "the deployer did not make it the start-up system" in out, out
                # The watcher returns each to what it was: the target ran
                # `broken` and started from `slow`.
                assert starts_from() == "${spec "slow"}"

            with subtest("every request is announced once, refusals and failures at high priority"):
                n = len(records())
                deployer.wait_until_succeeds(f"test $(wc -l < /var/lib/fleet-deploy-notify/posts) -eq {n}", timeout=30)
                posts = deployer.succeed("cat /var/lib/fleet-deploy-notify/posts").splitlines()
                for record, post in zip(records(), posts):
                    message, topic, extra = post.split("\t")
                    assert topic == "fleet-deploy", post
                    assert message.startswith(record["outcome"] + ":"), (record, post)
                    assert ("Priority: high" in extra) == (record["outcome"] in ("refused", "unhealthy", "rolled-back", "unconfirmed")), (record, post)
                deployer.succeed("test $(stat -c %a /var/lib/fleet-deployer/requests.jsonl) = 600")

            with subtest("the key check fails on a widened key file"):
                deployer.succeed("chmod 0440 /var/lib/fleet-deployer/keys/age.key")
                deployer.fail("systemctl start fleet-deployer-keycheck.service")
                deployer.succeed("chmod 0400 /var/lib/fleet-deployer/keys/age.key")
                deployer.succeed("systemctl start fleet-deployer-keycheck.service")

            with subtest("the key check passes exactly when an identity on disk has the registry's recipient"):
                # Each disk state: its age files, with age-keys.txt as the keys
                # unit assembles it from the identity files present.
                deployer.succeed(
                    f"mkdir -p /root/age && cd /root/age && mkdir both classical-only post-quantum-only wrong none"
                    f" && cp {age_dir}/age.key {age_dir}/age-pq.key {age_dir}/age-pq.pub {age_dir}/age-keys.txt both/"
                    f" && cp both/age.key classical-only/ && cp both/age.key classical-only/age-keys.txt"
                    f" && cp both/age-pq.key both/age-pq.pub post-quantum-only/ && cp both/age-pq.key post-quantum-only/age-keys.txt"
                    f" && age-keygen -pq=false -o wrong/age.key 2>/dev/null && age-keygen -pq -o wrong/age-pq.key 2>/dev/null"
                    f" && age-keygen -y wrong/age-pq.key > wrong/age-pq.pub && cat wrong/age-pq.key wrong/age.key > wrong/age-keys.txt"
                )
                dropin = "/run/systemd/system/fleet-deployer-keycheck.service.d"

                def keycheck(registry, disk):
                    deployer.succeed(
                        f"rm -f {age_dir}/age* && cp /root/age/{disk}/. {age_dir}/ -r"
                        f" && find {age_dir} -name 'age*' -exec chown fleet-deployer:fleet-deployer {{}} + -exec chmod 0400 {{}} +"
                        f" && mkdir -p {dropin}"
                        f" && printf '[Service]\\nEnvironment=FLEET_DEPLOYER_AGE_RECIPIENT=%s\\n' {registry} > {dropin}/registry.conf"
                        " && systemctl daemon-reload && systemctl reset-failed fleet-deployer-keycheck.service"
                    )
                    status, _ = deployer.execute("systemctl start fleet-deployer-keycheck.service")
                    if status == 0:
                        return True
                    # A failure counts only when it is the check's own, naming
                    # keys.age; a start limit or a crash is not one.
                    invocation = deployer.succeed("systemctl show -p InvocationID --value fleet-deployer-keycheck.service").strip()
                    deployer.wait_until_succeeds(
                        f"journalctl --no-pager -o cat _SYSTEMD_INVOCATION_ID={invocation} | grep -F 'has the recipient flake.lib.fleetDeployer.keys.age' >/dev/null",
                        timeout=10,
                    )
                    return False

                expected = {
                    ("classical", "classical-only"): True,
                    ("classical", "both"): True,
                    ("classical", "post-quantum-only"): False,
                    ("classical", "wrong"): False,
                    ("classical", "none"): False,
                    ("post-quantum", "classical-only"): False,
                    ("post-quantum", "both"): True,
                    ("post-quantum", "post-quantum-only"): True,
                    ("post-quantum", "wrong"): False,
                    ("post-quantum", "none"): False,
                }
                registry = {"classical": classical_recipient, "post-quantum": pq_recipient}
                for (named, disk), passes in expected.items():
                    got = keycheck(registry[named], disk)
                    print(f"key check, registry names {named}, disk holds {disk}: {'passes' if got else 'fails'}")
                    assert got == passes, (named, disk, got)
                deployer.succeed(
                    f"rm -f {age_dir}/age* {dropin}/registry.conf && cp /root/age/both/. {age_dir}/ -r"
                    f" && chown fleet-deployer:fleet-deployer {age_dir}/age* && chmod 0400 {age_dir}/age*"
                    " && systemctl daemon-reload && systemctl reset-failed fleet-deployer-keycheck.service"
                    " && systemctl start fleet-deployer-keycheck.service"
                )

            with subtest("the key check fails when started without its recipient variable"):
                deployer.succeed(
                    f"mkdir -p {dropin} && printf '[Service]\\nUnsetEnvironment=FLEET_DEPLOYER_AGE_RECIPIENT\\n' > {dropin}/unset.conf"
                    " && systemctl daemon-reload && systemctl reset-failed fleet-deployer-keycheck.service"
                )
                deployer.fail("systemctl start fleet-deployer-keycheck.service")
                invocation = deployer.succeed("systemctl show -p InvocationID --value fleet-deployer-keycheck.service").strip()
                said = deployer.wait_until_succeeds(
                    f"journalctl --no-pager -o cat _SYSTEMD_INVOCATION_ID={invocation} | grep -F 'FLEET_DEPLOYER_AGE_RECIPIENT is unset'",
                    timeout=10,
                )
                print(f"key check without its recipient variable: fails: {said.strip()}")
                deployer.succeed(
                    f"rm {dropin}/unset.conf && systemctl daemon-reload && systemctl reset-failed fleet-deployer-keycheck.service"
                    " && systemctl start fleet-deployer-keycheck.service"
                )

            with subtest("a switch runs the key check, and fails on a key that does not match"):
                switch = "/run/current-system/bin/switch-to-configuration test 2>&1"
                before = deployer.succeed("systemctl show -p InvocationID --value fleet-deployer-keycheck.service").strip()
                status, said = deployer.execute(switch)
                assert status == 0, (status, said)
                matching = deployer.succeed("systemctl show -p InvocationID --value fleet-deployer-keycheck.service").strip()
                assert matching != before, "the switch did not run the key check"
                deployer.succeed(
                    f"mkdir -p {dropin} && printf '[Service]\\nEnvironment=FLEET_DEPLOYER_AGE_RECIPIENT=%s\\n'"
                    f" $(age-keygen -y /root/age/wrong/age.key) > {dropin}/registry.conf"
                )
                status, said = deployer.execute(switch)
                print(f"switch with a key that does not match: status {status}: {said}")
                # 4 is the status for a unit that failed in the switch.
                assert status == 4 and "fleet-deployer-keycheck.service" in said, (status, said)
                deployer.succeed(
                    f"rm {dropin}/registry.conf && systemctl daemon-reload && systemctl reset-failed fleet-deployer-keycheck.service"
                    " && systemctl start fleet-deployer-keycheck.service"
                )

            with subtest("a request that switches the deployer's own system survives the switch"):
                # The deployer reaches its own host by name over loopback.
                for pub in pubs:
                    own = 'from="127.0.0.1,::1,%s",restrict %s' % (deployer_ip, pub)
                    deployer.succeed(f"mkdir -p /root/.ssh && chmod 700 /root/.ssh && echo {shlex.quote(own)} >> /root/.ssh/authorized_keys")
                sshd_before = deployer.succeed("systemctl show -p MainPID --value sshd.service").strip()
                request_before = deployer.succeed("readlink -f /run/current-system/sw/bin/fleet-deploy-request").strip()
                commit("switched", {"closure": "${switched}", "host": "root@deployer"})
                out = request("deploy deployer", 0)
                assert "deployed: deployer runs ${switched}" in out, out
                assert deployer.succeed("readlink -f /run/current-system").strip() == "${switched}"
                assert deployer.succeed("systemctl show -p MainPID --value sshd.service").strip() != sshd_before, "sshd was not restarted"
                assert deployer.succeed("readlink -f /run/current-system/sw/bin/fleet-deploy-request").strip() != request_before, "the request command did not change"
                last = json.loads(deployer.succeed("tail -n1 /var/log/deploy-record.jsonl"))
                assert last["closure"] == "${switched}", last
                assert starts_from(deployer) == "${switched}"
                assert records()[-1]["outcome"] == "deployed" and records()[-1]["machine"] == "deployer", records()[-1]

            with subtest("the deployer logs in with the RSA key alone"):
                logins = root_logins(target) + root_logins(deployer)
                print(f"root logins by key: {logins}; offered {offered}")
                assert logins and set(logins) == {offered}, (logins, offered)
          '';
        }
      );
    };
}
