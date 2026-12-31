# vmTests.x86_64-linux.nixbot-restart: nixbot, restarted while it works, brings
# every build to a verdict without a new push. Three branches of the merge
# queue are pushed before the restart. The first one's derivation runs, the
# second one waits for the evaluation lock, which the test holds, and the third
# one waits for its turn to be evaluated. The restart kills the first one's
# builder. The time limit of fleet-converge-gate's `nixbot-busy`
# (flake.lib.fleetConvergence.nixbotBusyEnds) rests on this.
#
# It then restarts nixbot after a merge to the default branch has been built,
# while nixbot still asks the flake for its steps, once in the build's first
# run and once in the run that an earlier restart began. No metric shows a step
# at that moment, so fleet-converge-gate can accept a release then. Each
# merge's step must run afterwards, exactly once.
#
# nixbot is the pinned one with flake.lib.nixbotPatches, and its evaluator is
# iets behind the host evaluation lock, both as magnetite's; the machine is
# upstream's own for its tests (checks/github-node.nix of the input), with a
# stand-in for GitHub. It shows nothing of a build on another machine, or of a
# restart of the store's daemon or the database under a build.
{
  config,
  inputs,
  lib,
  ...
}:
let
  flakeLib = config.flake.lib;
  inherit (config.flake.modules.nixos) nix-eval-lock;
in
{
  perSystem =
    {
      pkgs,
      system,
      fleetPkgs,
      ...
    }:
    let
      # One derivation, named by the commit's file `name`, which ends once the
      # test lets it, and one step, which leaves a line with that name in the log
      # of the stand-in for GitHub.
      step = ''
        ${pkgs.curl}/bin/curl -fsS http://127.0.0.1:8970/repos/acme/test-flake/check-runs --data "{\"name\": \"step $1\"}"
      '';
      flakeText = nodePkgs: ''
        {
          outputs = _: let
            name = if builtins.pathExists ./name then builtins.readFile ./name else "master";
          in {
            herculesCI.onPush.default.outputs.effects.step = derivation {
              name = "step";
              system = "${system}";
              builder = "${nodePkgs.runtimeShell}";
              args = [ "${nodePkgs.writeShellScript "step" step}" name ];
              outputs = [ "out" ];
              isEffect = true;
            };
            checks.${system}.held = derivation {
              inherit name;
              system = "${system}";
              builder = "${nodePkgs.runtimeShell}";
              args = [ "-c" "echo $$ >/var/lib/held/$name.$$; until [ -e /var/lib/held/go ]; do ${nodePkgs.coreutils}/bin/sleep 1; done; echo built >$out" ];
            };
          };
        }
      '';
    in
    {
      testSizes.vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        nixbot-restart = {
          class = "large";
          measured = false;
          reason = "one machine evaluates five builds and restarts nixbot four times";
        };
      };
      vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        nixbot-restart = pkgs.testers.runNixOSTest {
          name = "nixbot-restart";
          node.pkgs = lib.mkForce fleetPkgs;
          # Upstream's machine takes nixbot's own flake by this name.
          node.specialArgs.self = inputs.nixbot;
          nodes.machine =
            {
              config,
              options,
              lib,
              ...
            }:
            {
              imports = [
                (import "${inputs.nixbot}/checks/github-node.nix" { inherit flakeText; })
                nix-eval-lock
              ];
              virtualisation.memorySize = 3072;
              virtualisation.cores = 2;
              # iets reserves a stack of 4 GiB, which it hardly uses. The kernel's
              # default, which magnetite keeps, grants that only with more memory.
              boot.kernel.sysctl."vm.overcommit_memory" = 1;
              # A core file of iets fills the disk.
              systemd.coredump.settings.Coredump.Storage = "none";
              # The derivation reads the test's files and names programs it does
              # not declare.
              nix.settings.sandbox = false;
              # A start writes a file of its own, because Nix may take another
              # build user for the next one.
              systemd.tmpfiles.rules = [
                "d /var/lib/held 1777 root root -"
                "f /var/lib/held/discover 0644 root root -"
              ];
              # nixbot asks a flake for its steps with `nix eval`, which waits
              # here for the test's file.
              systemd.services.nixbot.path = lib.mkBefore [
                (pkgs.writeShellScriptBin "nix" ''
                  case " $* " in
                    *" eval --json --expr "*) until [ -e /var/lib/held/discover ]; do ${pkgs.coreutils}/bin/sleep 1; done ;;
                  esac
                  exec ${options.services.nixbot.packages.nix-eval-jobs.default.nix}/bin/nix "$@"
                '')
              ];
              services.nixEvalLock.enable = true;
              services.nixbot = {
                buildSystems = [ system ];
                packages = {
                  nix-eval-jobs = config.services.nixEvalLock.wrap (
                    flakeLib.mkNixEvalJobsIets pkgs inputs.iets.packages.${system}.default
                      options.services.nixbot.packages.nix-eval-jobs.default
                  );
                  nixbot = options.services.nixbot.packages.nixbot.default.overridePythonAttrs (old: {
                    patches = (old.patches or [ ]) ++ flakeLib.nixbotPatches;
                  });
                };
              };
            };
          testScript = ''
            import hashlib
            import hmac
            import json
            import shlex
            from collections.abc import Callable

            BRANCHES = ["gitea-mq/batch/first", "gitea-mq/batch/second", "gitea-mq/batch/third"]


            def push(branch: str, name: str) -> str:
                """A commit of its own on BRANCH, and GitHub's word of it."""
                machine.succeed(
                    "cd /tmp/test-flake && git checkout -q -B " + branch + " master"
                    f" && printf %s {name} >name && git add name && git -c user.name=t -c user.email=t@t commit -qm {name}"
                    f" && git push -q /var/lib/test-repo {branch} && chmod -R a+rX /var/lib/test-repo"
                )
                commit = machine.succeed("git -C /tmp/test-flake rev-parse HEAD").strip()
                body = json.dumps({
                    "ref": f"refs/heads/{branch}",
                    "after": commit,
                    "repository": {"id": 1, "default_branch": "master"},
                    "head_commit": {"message": name},
                }).encode()
                signature = hmac.new(b"test-webhook-secret", body, hashlib.sha256).hexdigest()
                machine.succeed(
                    "curl --fail -s -X POST http://127.0.0.1:8010/webhooks/github -H 'Content-Type: application/json'"
                    f" -H 'X-GitHub-Event: push' -H 'X-GitHub-Delivery: {name}' -H 'X-Hub-Signature-256: sha256={signature}'"
                    f" -d {shlex.quote(body.decode())}"
                )
                return commit


            def query(text: str) -> str:
                return machine.succeed(f"runuser -u nixbot -- psql -h /run/postgresql -d nixbot -AtXc {shlex.quote(text)}").strip()


            def statuses() -> dict[str, str]:
                """Each branch's builds, oldest first, by their status."""
                rows = query("SELECT branch || ' ' || string_agg(status, ',' ORDER BY id) FROM builds GROUP BY branch").splitlines()
                found = dict(row.split(" ") for row in rows)
                return {branch: found.get(branch, "none") for branch in BRANCHES}


            def wait_until(reached: Callable[[], bool], timeout: int) -> None:
                """Wait for REACHED, and stop at once when a build has failed."""

                def attempt(last: bool) -> bool:
                    failed = query(
                        "SELECT b.branch, b.error, a.attr, a.error FROM builds b LEFT JOIN build_attributes a"
                        " ON a.build_id = b.id AND a.status LIKE '%fail%' WHERE b.status = 'failed'"
                    )
                    assert failed == "", f"a build failed: {failed}"
                    if last:
                        machine.log(f"the builds are {statuses()}")
                    return reached()

                retry(attempt, timeout_seconds=timeout)


            def wait_for(wanted: list[str], timeout: int) -> None:
                wait_until(lambda: list(statuses().values()) == wanted, timeout)


            def builders(name: str) -> list[str]:
                """The processes of the derivation NAME, one for each start."""
                return machine.succeed(f"cat /var/lib/held/{name}.* 2>/dev/null || true").split()


            def finish_work() -> None:
                """Wait until nixbot has nothing left to do."""

                def idle() -> bool:
                    left = query("SELECT kind, dedup_key, status FROM work_queue WHERE status IN ('pending', 'running')")
                    if left:
                        machine.log(f"nixbot still has {left}")
                    return left == ""

                wait_until(idle, 300)


            machine.wait_for_unit("nixbot.service")
            machine.wait_until_succeeds("curl --fail -s http://127.0.0.1:8010/api/repos | grep test-flake", timeout=120)

            with subtest("one build runs, one is evaluated and one is pending"):
                push(BRANCHES[0], "first")
                wait_for(["building", "none", "none"], 300)
                wait_until(lambda: builders("first") != [], 120)
                machine.succeed("systemd-run --unit hold-evaluations --collect $(type -P flock) /etc/nix/eval.lock $(type -P sleep) infinity")
                machine.wait_until_fails("flock -n /etc/nix/eval.lock true", timeout=30)
                push(BRANCHES[1], "second")
                wait_for(["building", "evaluating", "none"], 120)
                push(BRANCHES[2], "third")
                wait_for(["building", "evaluating", "pending"], 120)

            with subtest("the restart cuts them off"):
                [pid] = builders("first")
                machine.succeed(f"kill -0 {pid}")
                machine.succeed("systemctl restart nixbot.service")
                machine.wait_until_fails(f"kill -0 {pid}", timeout=30)

            with subtest("nixbot begins the first one again"):
                wait_until(lambda: len(builders("first")) > 1, 300)

            with subtest("all three end with a verdict"):
                machine.succeed("systemctl stop hold-evaluations.service", "touch /var/lib/held/go")
                wait_for(["succeeded"] * 3, 600)
                reports = [json.loads(line) for line in machine.succeed("cat /var/lib/fake-github/check_runs.jsonl").splitlines()]
                verdicts = [r for r in reports if r.get("name") == "nixbot/nix-build" and r.get("status") == "completed"]
                assert verdicts and all(r["conclusion"] == "success" for r in verdicts), reports

            for name, cut_build in [("merge", False), ("merge-cut-twice", True)]:
                with subtest(f"a restart while nixbot asks for the steps of {name}: its step runs once"):
                    finish_work()
                    machine.succeed("rm /var/lib/held/discover")
                    if cut_build:
                        machine.succeed("rm /var/lib/held/go")
                    commit = push("master", name)
                    if cut_build:
                        wait_until(lambda: builders(name) != [], 120)
                        machine.succeed("systemctl restart nixbot.service", "touch /var/lib/held/go")
                    wait_until(lambda: machine.execute("pgrep -u nixbot -f '[e]val --json --expr'")[0] == 0, 300)
                    build = f"SELECT id FROM builds WHERE commit_sha = '{commit}'"
                    status = query(f"SELECT status FROM builds WHERE id = ({build})")
                    steps = query(f"SELECT count(*) FROM effect_runs WHERE build_id = ({build}) AND kind = 'push'")
                    assert (status, steps) == ("succeeded", "0"), (status, steps)
                    machine.succeed("systemctl restart nixbot.service", "touch /var/lib/held/discover")
                    finish_work()
                    posted = [json.loads(line) for line in machine.succeed("cat /var/lib/fake-github/check_runs.jsonl").splitlines()]
                    ran = [entry for entry in posted if entry.get("name") == f"step {name}"]
                    assert len(ran) == 1, f"the step of {name} ran {len(ran)} times"
          '';
        };
      };
    };
}
