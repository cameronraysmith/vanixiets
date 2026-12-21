# vmTests.x86_64-linux.fleet-deployer: the fleet deployer's request path end
# to end in two QEMU VMs.
#
# `deployer` imports flake.modules.nixos.fleet-deployer with its fleet
# defaults replaced: a local bare repository stands in for the forge, a
# file:// binary cache for niks3, a recording ntfy-send for ntfy, and three
# stubs for what needs the real flake and clan: resolveCommand reads the
# closure a test commit names, varsCheckCommand fails when a commit carries
# `vars-broken`, and deployCommand switches the target to that closure over
# SSH. `target` imports the deploy record and the rollback watcher; its
# specialisations are the configurations deployed: `next`, `broken` (a
# failing unit) and `isolated` (a firewall dropping the deployer's SSH).
#
# Requests arrive through sshd's forced command with nixpkgs' snake-oil key.
# Cases: a merged commit (0), an unmerged commit and a host outside the
# requester's reach refused before any connection to the target (3), an
# uncached closure and a failed vars check refused (3), a held host lock
# (4), a stopped sshd (5, within 15 s, no host lock taken), two concurrent
# requests serialised, a failed unit (7, kept), a deploy that cuts SSH
# rolled back by the target itself and read back on its previous closure
# (8), one notice per request, high
# priority for 3, 7 and 8, the key check failing on a widened key file, the
# deployer's classical and post-quantum age identities, a secret encrypted
# to either one alone decrypted by the deploy step with the key file the
# request hands it, the key check over the registry's recipient against
# each set of identities on disk, a deploy of the deployer itself, reached
# over loopback, whose switch restarts sshd and replaces the request
# command while the request runs, and every login of the deployer on a
# target, which authorizes both of its generated keys, made with the RSA
# key.
#
# It establishes nothing about clan, the forge, niks3, ntfy or darwin, which
# the change's verification observes on the fleet.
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
      nodePkgs = fleetPkgs;
      keys = import (pkgs.path + "/nixos/tests/ssh-keys.nix") pkgs;
      # Every stand-in needs what clan and nix need from their environment: a
      # writable HOME and XDG_RUNTIME_DIR (clan's cache) and TMPDIR, and
      # records what it got, so the test sees the environment the request
      # command gives them.
      stub =
        name: text:
        lib.getExe (
          pkgs.writeShellApplication {
            inherit name;
            runtimeInputs = [
              pkgs.coreutils
              pkgs.openssh
              pkgs.jq
              pkgs.sops
            ];
            text = ''
              [ -n "''${HOME:-}" ] && [ -w "$HOME" ] || { echo "${name}: HOME unusable" >&2; exit 90; }
              mkdir -p "''${XDG_RUNTIME_DIR:?}/clan-cache" || { echo "${name}: XDG_RUNTIME_DIR unusable" >&2; exit 91; }
              [ -w "''${TMPDIR:-/tmp}" ] || { echo "${name}: TMPDIR unusable" >&2; exit 92; }
              printf 'HOME=%s\nXDG_RUNTIME_DIR=%s\nTMPDIR=%s\n' "$HOME" "$XDG_RUNTIME_DIR" "''${TMPDIR:-}" >/var/lib/fleet-deployer/stub-env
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
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.vmTests.fleet-deployer = {
        class = "medium";
        reason = "two VM boots, nine deploys each activating a specialisation, and a rollback that waits out the target's confirmation window";
      };
      vmTests.fleet-deployer = pkgs.testers.runNixOSTest (
        { nodes, ... }:
        let
          base = nodes.target.system.build.toplevel;
          # The resolved store path, which activation records as $systemConfig.
          spec = name: "${nodes.target.specialisation.${name}.configuration.system.build.toplevel}";
          switched = "${nodes.deployer.specialisation.switched.configuration.system.build.toplevel}";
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
                    forge = "/srv/forge.git";
                    stateDir = "/var/lib/fleet-deployer";
                    runDir = "/run/fleet-deployer";
                    # Short waits for the cases that wait them out. lockWait
                    # outlasts a whole deploy holding the host lock, so the
                    # serialisation case's queued request is not busy. The
                    # watcher rolls back no sooner than confirmWindow after
                    # the relink; a deploy that cuts SSH has its probe fail
                    # at most 10 s after the cut (last poll 4 s, settle 1 s,
                    # probeTimeout 5 s), and the cut follows the relink by
                    # the firewall reload, so confirmWindow exceeds that
                    # interval plus 10 s and the probe fails while SSH is cut.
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
                    deployCommand = stub "deploy" ''
                      ${worktreeOf}
                      # A commit carrying `sops-secret` is decrypted the way
                      # clan decrypts a machine key, with the request's
                      # SOPS_AGE_KEY_FILE; a failure fails the deploy.
                      rm -f /var/lib/fleet-deployer/decrypted
                      if [ -e "$tree/sops-secret" ]; then
                        sops --config /dev/null decrypt --input-type json --output-type binary "$tree/sops-secret" >/var/lib/fleet-deployer/decrypted
                      fi
                      log=/var/lib/fleet-deployer/deploy.log
                      echo "start $(date +%s.%N) $4" >>"$log"
                      if [ -e "$tree/no-switch" ]; then
                        # An activation that writes its deploy record and exits 0
                        # without relinking /run/current-system: a half switch.
                        # shellcheck disable=SC2029
                        ssh "$3" half-activate "$4"
                      else
                        unit="test-switch-$RANDOM"
                        # The switch runs in a unit of its own, since it may
                        # cut this connection; the step ends when the unit
                        # has ended or the target stops answering. The
                        # deployer polls its own switch locally, since the
                        # switch restarts its sshd.
                        ssh "$3" systemd-run --collect "--unit=$unit" "$4/bin/switch-to-configuration" switch
                        if [ "$2" = deployer ]; then
                          while /run/current-system/sw/bin/systemctl is-active --quiet "$unit"; do sleep 0.2; done
                        else
                          while timeout 4 ssh -o ConnectTimeout=2 "$3" systemctl is-active --quiet "$unit"; do
                            sleep 0.2
                          done
                        fi
                      fi
                      # A commit carrying `hold` keeps its deploy, and so the
                      # host lock, long enough for a second request to queue.
                      if [ -e "$tree/hold" ]; then sleep 3; fi
                      echo "end $(date +%s.%N) $4" >>"$log"
                    '';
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
                  pkgs.sops
                  nodePkgs.fleet-deploy-watch
                ];
                nix.settings.experimental-features = [ "nix-command" ];
              };
            };

          nodes.target =
            { nodes, pkgs, ... }:
            {
              imports = [ self.modules.nixos.deploy-record ];
              services.openssh.enable = true;
              environment.systemPackages = [
                pkgs.fleet-deploy-watch
                # Writes the deploy record an activation would and leaves
                # /run/current-system where it is.
                (pkgs.writeShellScriptBin "half-activate" ''
                  ${lib.getExe pkgs.deploy-record-append} "$(printf '{"host":"target","kind":"activation","closure":"%s","previous_closure":"%s"}' \
                    "$1" "$(readlink -f /run/current-system)")"
                '')
              ];
              nix.settings.experimental-features = [ "nix-command" ];
              specialisation = {
                next.configuration.environment.etc."deployed".text = "next";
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
            import json, shlex, time

            start_all()
            target.wait_for_unit("sshd.service")
            deployer.wait_for_unit("multi-user.target")
            deployer.wait_for_unit("fleet-deployer-keys.service")
            deployer.succeed("systemctl start fleet-deployer-keycheck.service")
            # The deployer offers the RSA key; the targets authorize it and the
            # Ed25519 key beside it, as every target does while both are declared.
            deployer.succeed("test \"$(stat -c '%a %U' /var/lib/fleet-deployer/keys/id_rsa)\" = '400 fleet-deployer'")
            deployer.succeed("ssh-keygen -l -f /var/lib/fleet-deployer/keys/id_rsa.pub | grep -q '^4096 .* (RSA)$'")
            offered = deployer.succeed("ssh-keygen -l -E sha256 -f /var/lib/fleet-deployer/keys/id_rsa.pub").split()[1]

            pubs = [deployer.succeed(f"cat /var/lib/fleet-deployer/keys/{f}.pub").strip() for f in ("id_rsa", "id_ed25519")]
            deployer_ip = "${nodes.deployer.networking.primaryIPAddress},${nodes.deployer.networking.primaryIPv6Address}"
            target.succeed("mkdir -p /root/.ssh && chmod 700 /root/.ssh")
            for pub in pubs:
                line = 'from="%s",restrict %s' % (deployer_ip, pub)
                target.succeed(f"echo {shlex.quote(line)} >> /root/.ssh/authorized_keys")

            deployer.succeed("install -m 600 ${keys.snakeOilPrivateKey} /root/requester")
            deployer.succeed("mkdir -p /var/lib/test-cache")

            # The forge: main carries `next`; a branch carries `broken` unmerged.
            def commit(name, files, branch="main"):
                script = f"cd /srv/work && git checkout -q -B {branch} && rm -f closure host vars-broken no-switch hold sops-secret"
                for path, text in files.items():
                    script += f" && printf %s {shlex.quote(text)} > {path}"
                script += f" && git add -A && git commit -q -m {name} && git push -q -f origin {branch}"
                deployer.succeed(script)
                return deployer.succeed("git -C /srv/work rev-parse HEAD").strip()

            deployer.succeed(
                "git init -q --bare /srv/forge.git"
                " && git init -q /srv/work && cd /srv/work && git config user.email t@t && git config user.name t"
                " && git remote add origin /srv/forge.git"
            )
            # The stand-in cache holds a marker per built closure.
            for closure in ("${spec "next"}", "${spec "broken"}", "${spec "isolated"}", "${switched}"):
                deployer.succeed(f"touch /var/lib/test-cache/$(basename {closure})")

            def request(command, expect):
                status, out = deployer.execute(
                    f"ssh -i /root/requester -o StrictHostKeyChecking=no fleet-deployer@localhost {shlex.quote(command)}"
                )
                print(out)
                assert status == expect, (command, status, expect)
                return out

            def records():
                text = deployer.succeed("cat /var/lib/fleet-deployer/requests.jsonl")
                return [json.loads(line) for line in text.splitlines()]

            def current():
                return target.succeed("readlink -f /run/current-system").strip()

            def accepted():
                return int(target.succeed("journalctl -u sshd --no-pager | grep -c 'Accepted publickey' || true").strip())

            def root_logins(machine):
                """The fingerprint of the key each root login on `machine` was accepted with."""
                return machine.succeed(
                    "journalctl -u sshd --no-pager | grep 'Accepted publickey for root ' | grep -o 'SHA256:[^ ]*' || true"
                ).split()

            with subtest("a merged commit is deployed and confirmed"):
                c1 = commit("next", {"closure": "${spec "next"}"})
                request("deploy target", 0)
                assert current() == "${spec "next"}"
                last = json.loads(target.succeed("tail -n1 /var/log/deploy-record.jsonl"))
                assert last["closure"] == "${spec "next"}", last
                assert records()[-1]["outcome"] == "deployed" and records()[-1]["commit"] == c1

            age_dir = "/var/lib/fleet-deployer/keys"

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

            with subtest("the deploy step decrypts a secret encrypted to either age identity alone"):
                for name, recipient in (("post-quantum", pq_recipient), ("classical", classical_recipient)):
                    value = f"only-{name}"
                    deployer.succeed(f"printf %s {value} > /tmp/plain")
                    secret = deployer.succeed(
                        f"sops --config /dev/null encrypt --age {recipient} --input-type binary --output-type json /tmp/plain"
                    )
                    assert [r["recipient"] for r in json.loads(secret)["sops"]["age"]] == [recipient]
                    commit(f"secret-{name}", {"closure": "${spec "next"}", "sops-secret": secret})
                    request("deploy target", 0)
                    got = deployer.succeed("cat /var/lib/fleet-deployer/decrypted")
                    print(f"secret encrypted only to the {name} identity decrypted to {got!r}")
                    assert got == value, (name, got)

            with subtest("a deploy of the running closure ends its watcher once confirmed"):
                # The link never changes, so only the confirmation ends the
                # watcher; it must not wait out activationWait.
                commit("again", {"closure": "${spec "next"}", "again": "1"})
                request("deploy target", 0)
                target.wait_until_succeeds(
                    "! systemctl list-units --no-legend --state=active,activating 'fleet-deploy-watch-*' | grep -q .",
                    timeout=10,
                )
                target.succeed("journalctl --no-pager -t fleet-deploy-watch | grep -q 'confirmed; the system did not change'")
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

            with subtest("two concurrent requests are serialised"):
                commit("hold", {"closure": "${spec "next"}", "hold": "x"})
                deployer.succeed("rm -f /var/lib/fleet-deployer/deploy.log")
                # The second request starts a second after the first, so it
                # arrives while the first holds the host lock.
                deployer.succeed(
                    "for i in 1 2; do (date +%s.%N > /tmp/req$i.began; ssh -i /root/requester -o StrictHostKeyChecking=no fleet-deployer@localhost 'deploy target' > /tmp/req$i 2>&1; echo $? > /tmp/req$i.status) & sleep 1; done; wait"
                )
                deployer.wait_until_succeeds("test -e /tmp/req1.status && test -e /tmp/req2.status", timeout=120)
                assert deployer.succeed("cat /tmp/req1.status /tmp/req2.status").split() == ["0", "0"]
                steps = [entry.split() for entry in deployer.succeed("cat /var/lib/fleet-deployer/deploy.log").splitlines()]
                assert [step[0] for step in steps] == ["start", "end", "start", "end"], steps
                second_began = float(deployer.succeed("cat /tmp/req2.began").strip())
                assert second_began < float(steps[1][1]), ("the second request began after the first deploy ended", second_began, steps)
                assert float(steps[2][1]) >= float(steps[1][1]), steps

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
                commit("half-switch", {"closure": "${spec "broken"}", "no-switch": "x"})
                out = request("deploy target", 7)
                assert f"the running system is {running}, not the deployed ${spec "broken"}" in out, out
                last = json.loads(target.succeed("tail -n1 /var/log/deploy-record.jsonl"))
                assert last["closure"] == "${spec "broken"}", last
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
                    "! systemctl list-units --no-legend --state=active,activating 'fleet-deploy-watch-*' | grep -q .",
                    timeout=30,
                )
                assert current() == "${spec "broken"}", "an unhealthy deploy was rolled back"

            with subtest("a deploy that cuts SSH is rolled back by the target"):
                commit("isolated", {"closure": "${spec "isolated"}"})
                out = request("deploy target", 8)
                assert "returned to ${spec "broken"}" in out, out
                target.wait_until_succeeds("test \"$(readlink -f /run/current-system)\" = ${spec "broken"}", timeout=60)
                last = json.loads(target.succeed("tail -n1 /var/log/deploy-record.jsonl"))
                assert last["closure"] == "${spec "broken"}" and last["previous_closure"] == "${spec "isolated"}", last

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
                        f"journalctl --no-pager -o cat _SYSTEMD_INVOCATION_ID={invocation} | grep -qF 'has flake.lib.fleetDeployer.keys.age'",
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
