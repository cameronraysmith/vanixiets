# vmTests.<system>.cluster-<name>: the cluster on three machines, taking
# everything after Flux from a Git branch. Stand-ins: ../../test-repository.nix;
# images are preloaded, as a build has no network. The keys are made in the guest
# at each run; the build's store holds only k3s's join token, a dummy.
# The first test puts k3s's own network in the place of Cilium; -cilium changes
# a network policy. The test -stream replaces a pod that holds event streams
# open: a client that names its last event misses none, one that does not loses some.
# "Another version" is the same program (greptimedb-renumbered), and its data are
# in a directory that every change discards: no test shows an upgrade of data.
{
  config,
  inputs,
  lib,
  withSystem,
  ...
}:
let
  inherit (config) flake;
  nixosLib = import (inputs.nixpkgs + "/nixos/lib") { };
  cluster = baseNameOf ../.;
  name = "cluster-${cluster}";
  inherit (flake.modules) kubernetes;
  parts = kubernetes."clusters/${cluster}";
  agents = 2;
  # The machines' system on each host that can run the tests: its own processor.
  guests = {
    x86_64-linux = "x86_64-linux";
    aarch64-darwin = "aarch64-linux";
  };
  # The driver numbers the nodes by name: agent1, agent2, server.
  serverAddress = "192.168.1.${toString (agents + 1)}";
  url = "http://${serverAddress}:8080";
  keys = "/var/lib/cluster-keys";

  without = class: part: [ { key = "vanixiets/${class}/${part}"; } ];
  # k3s's own network, in the place of Cilium.
  flannel = {
    disabledModules = without "nixos" "cluster-cilium";
    vanixiets.cluster.disabledModules = without "kubernetes" "cilium";
    networking.firewall = {
      allowedUDPPorts = [ 8472 ];
      trustedInterfaces = [
        "cni0"
        "flannel.1"
      ];
    };
    services.k3s.extraFlags = [ "--flannel-iface=eth1" ];
  };
in
{
  perSystem =
    {
      pkgs,
      system,
      ...
    }:
    {
      testSizes.vmTests =
        let
          entry = guestMemoryMiB: reason: {
            class = "large";
            inherit guestMemoryMiB reason;
            # Only x86_64-linux has runs.
            measured = system == "x86_64-linux";
          };
        in
        lib.optionalAttrs (guests ? ${system}) {
          ${name} =
            entry 5120 "three nodes start k3s, Flux and nixkube before the first case, and the last case waits out Flux's health check";
          "${name}-cilium" =
            entry 6144 "three nodes start k3s, Cilium, Flux and nixkube before the first case";
          "${name}-stream" =
            entry 6144 "three nodes start k3s, Cilium, Flux and nixkube before the first case";
        };

      testSizes.checks = lib.optionalAttrs (system == "x86_64-linux") {
        "vm-test-evaluates-${name}" = {
          class = "medium";
          measured = false;
        };
        "vm-test-evaluates-${name}-cilium" = {
          class = "medium";
          measured = false;
        };
        "vm-test-evaluates-${name}-stream" = {
          class = "medium";
          measured = false;
        };
      };
      vmTests = lib.optionalAttrs (guests ? ${system}) (
        let
          guestPkgs = withSystem guests.${system} ({ fleetPkgs, ... }: fleetPkgs);
          onMac = pkgs.stdenv.hostPlatform.isDarwin;
          nodeEnvironment = lib.head (
            builtins.match ".*${guests.${system}}[^/]*(/nix/store/[a-z0-9]{32}-nodeEnv).*" (
              lib.replaceStrings [ "\n" ] [ " " ] (builtins.readFile ../../../kubernetes/nixkube/nixkube.yaml)
            )
          );
          new = guestPkgs.greptimedb;
          old = guestPkgs.greptimedb-renumbered;
          absent = {
            type = "derivation";
            outPath = "/nix/store/00000000000000000000000000000000-greptimedb-9.9.9";
          };
          # The driver puts every store path the script refers to on every
          # node, so the script gets them without their string context.
          plain = path: builtins.unsafeDiscardStringContext "${path}";

          # The files of the unit `apps`, as the next commit has them.
          apps =
            modules:
            (flake.lib.evalCluster {
              pkgs = guestPkgs;
              modules = [ parts ] ++ modules;
            }).units.apps.files;
          running = package: (apps [ { greptimedb = { inherit package; }; } ])."greptimedb.yaml";
          asking =
            allowed:
            (apps [
              kubernetes.vm-test-asking
              { testAsking = { inherit allowed; }; }
            ])."policy.yaml";
          stream = {
            imports = [ kubernetes.vm-test-stream ];
            testStream.eventsUrl = "${url}/events";
          };

          # Asks for the version up to ten times a second, one line per request.
          asker = guestPkgs.writeShellScript "asker" ''
            while :; do
              echo "$(${guestPkgs.coreutils}/bin/date +%s.%N) $(${lib.getExe guestPkgs.curl} -s -m 2 -w ' %{errormsg}' "http://$1:4000/status")"
              ${guestPkgs.coreutils}/bin/sleep 0.1
            done >> /tmp/asked
          '';

          common =
            { config, ... }:
            {
              virtualisation = {
                cores = if onMac && config.services.k3s.role == "agent" then 1 else 2;
                diskSize = 10240;
              };
              services.k3s = {
                tokenFile = "${guestPkgs.writeText "k3s-token" "authorizes nothing outside this test"}";
                nodeIP = config.networking.primaryIPAddress;
              };
              vanixiets.cluster = {
                git = {
                  url = "${url}/git/fleet.git";
                  interval = "10s";
                };
                # The server puts in the key it makes.
                cache = {
                  inherit url;
                  publicKey = "@cachePublicKey@";
                };
                greptimedb.package = old;
              };
            };

          agent = {
            imports = [
              flake.modules.nixos."${name}-agent"
              common
            ];
            virtualisation = {
              memorySize = 1536;
              # A store that holds this node's own closure, not the build
              # host's whole store, so that a fetch is a fetch.
              useNixStoreImage = true;
              writableStore = true;
            };
            services.k3s.serverAddr = "https://${serverAddress}:6443";
          };

          server = {
            imports = [
              flake.modules.nixos.vm-test-cluster-repository
              flake.modules.nixos."${name}-server"
              common
            ];
            vanixiets.clusterTest = { inherit keys; };
            virtualisation = {
              memorySize = lib.mkDefault 2048;
              # On a Mac the host's store, shared with a guest, is too slow.
              useNixStoreImage = onMac;
              writableStore = true;
            };
            environment.systemPackages = [ guestPkgs.kyverno-chainsaw ];
            environment.etc =
              lib.genAttrs' [ "cilium" "flux" "greptimedb" "nixkube" ] (
                part: lib.nameValuePair "chainsaw/${part}" { source = ../../../kubernetes/tests + "/${part}"; }
              )
              // {
                "next/new.yaml".source = running new;
                "next/absent.yaml".source = running absent;
              };
          };

          # `network` is a module of every node, `part` one of the
          # cluster, and `cases` follow the cases every cluster passes.
          clusterTest =
            {
              name,
              network ? { },
              part ? { },
              serverModule ? { },
              cases,
            }:
            nixosLib.runTest {
              imports = [ flake.lib.clusterVisit ];
              hostPkgs = pkgs;
              node.pkgs = guestPkgs;
              inherit name;
              requiredFeatures = {
                kvm = !onMac;
                nixos-test = true;
              };
              qemu.forceAccel = true;

              # Nix on a Mac builds without a sandbox, so only this keeps the machines
              # off the internet there.
              defaults.virtualisation.restrictNetwork = true;
              nodes =
                lib.genAttrs (lib.genList (i: "agent${toString (i + 1)}") agents) (_: {
                  imports = [
                    agent
                    network
                  ];
                })
                // {
                  server = {
                    imports = [
                      server
                      network
                      serverModule
                      { vanixiets.cluster.imports = [ part ]; }
                    ];
                  };
                };

              testScript = ''
                import json
                import time
                from contextlib import contextmanager

                old, new, absent = "${plain old}", "${plain new}", "${absent}"
                old_version, new_version = "${old.version}", "${new.version}"
                agents = [m for m in machines if m.name != "server"]
                right = "reader:$(cat ${keys}/password)"
                began = time.time()

                @contextmanager
                def case(name):
                    start = time.time()
                    print(f"=== case {name}", flush=True)
                    with subtest(name):
                        try:
                            yield
                        except Exception:
                            diagnose()
                            raise
                    print(f"=== {time.time() - start:.1f} s, {time.time() - began:.1f} s since the start: {name}", flush=True)

                def show(title, machine, command):
                    print(f"----- {title}\n{machine.execute(command + ' 2>&1')[1]}", flush=True)

                def diagnose():
                    show("Flux", server, "kubectl get gitrepositories,kustomizations -A -o wide")
                    show("Flux's operator", server, "kubectl get fluxinstances -A; kubectl logs -n flux-system deploy/flux-operator --tail=40")
                    show("pods", server, "kubectl get nodes,pods -A -o wide")
                    show("events", server, "kubectl get events -A --sort-by=.lastTimestamp | tail -60")
                    show("program", server, "kubectl describe pods -l app=greptimedb; kubectl logs -l app=greptimedb --tail=30")
                    show("nixkube", server, "for p in $(kubectl get pods -n nixkube -o name); do echo \"## $p\"; kubectl logs -n nixkube $p --all-containers --prefix --tail=40; done")
                    show("kustomize-controller", server, "kubectl logs -n flux-system deploy/kustomize-controller --tail=30")
                    show("repository", server, "journalctl -u fleet-repository -o cat | tail -30")

                def ready(name, timeout):
                    """Flux reports the Kustomization ready at the branch's newest commit."""
                    server.wait_until_succeeds(
                        f"kubectl get -n flux-system kustomization {name} -o json | jq -e"
                        " --arg commit $(git -C /srv/git/fleet.git rev-parse main)"
                        " '(.status.lastAppliedRevision // \"\" | endswith($commit))"
                        " and any(.status.conditions[]; .type == \"Ready\" and .status == \"True\")'",
                        timeout=timeout,
                    )

                def commit(file, message):
                    server.succeed(
                        f"cd /root/fleet && cp /etc/next/{file} apps/greptimedb.yaml && git commit -qam '{message}' && git push -q origin HEAD:main"
                    )

                ${builtins.readFile ../../../kubernetes/tests/chainsaw.py}
                def service():
                    return server.succeed("kubectl get service greptimedb -o jsonpath='{.spec.clusterIP}'").strip()

                def version():
                    return json.loads(server.succeed(f"curl -sf -m 5 http://{service()}:4000/status"))["version"]

                def runs(store_path):
                    """The agent that runs the program from store_path, which it fetched from the cache."""
                    node = server.succeed("kubectl get pods -l app=greptimedb -o json | jq -er '.items | if length == 1 then .[0].spec.nodeName else error end'").strip()
                    runner = next(a for a in agents if a.name == node)
                    t.assertEqual(runner.succeed("readlink /proc/$(pgrep -o greptime)/exe").strip(), f"{store_path}/bin/greptime")
                    runner.fail(f"test -e {store_path}")
                    address = runner.succeed("ip -4 -o addr show dev eth1 | awk '{print $4}' | cut -d/ -f1").strip()
                    digest = store_path.removeprefix("/nix/store/").split("-")[0]
                    print(server.succeed(f"grep -F '{address} ' /var/log/nginx/access.log | grep '\"GET /nar/.*{digest}.* 200 '"), flush=True)
                    return node

                def sql_status(login):
                    """HTTP status of a query with a login, `user:password` as a shell word."""
                    query = "--data-urlencode 'sql=select version()'"
                    return server.succeed(
                        f"curl -s -o /tmp/answer -w '%{{http_code}}' -m 5 --user {login} {query} http://{service()}:4000/v1/sql"
                    ).strip()

                def service_rules(machine):
                    """How many of the node's packet filter rules are kube-proxy's for a Service."""
                    machine.succeed("iptables-save > /tmp/rules")
                    return int(machine.execute("grep -c KUBE-SVC /tmp/rules")[1])

                start_all()

                with case("Flux starts with the cluster and reads the branch"):
                    server.wait_for_unit("k3s", timeout=240)
                    ready("fleet", 300)
                    server.wait_until_succeeds("test $(kubectl get nodes --no-headers | grep -cw Ready) = ${toString (agents + 1)}", timeout=120)

                with case("neither agent holds the program"):
                    for a in agents:
                        for path in (old, new):
                            a.fail(f"test -e {path}")
                            a.fail(f"test -e /var/lib/nix-csi{path}")

                with case("Flux installs nixkube from the branch"):
                    ready("nixkube", 420)
                    # The manifest and the preloaded image belong together: the
                    # nodes run the environment one names, and no cache gave it.
                    for m in machines:
                        m.succeed("test -e /var/lib/nix-csi${nodeEnvironment}")
                    server.fail("grep '${lib.substring 11 32 nodeEnvironment}.* 200 ' /var/log/nginx/access.log")

                with case("an agent runs the program from a store path it fetched"):
                    ready("apps", 240)
                    assert_healthy("flux", "nixkube", "greptimedb")
                    t.assertNotEqual(old, new)
                    t.assertNotEqual(old_version, new_version)
                    t.assertEqual(version(), old_version)
                    first = runs(old)

              ''
              + cases;
            };
        in
        {
          ${name} = clusterTest {
            name = "${name}";
            network = flannel;
            cases = ''
              with case("the program reads a password that the branch holds only encrypted"):
                  t.assertEqual(sql_status(right), "200")
                  server.succeed("jq -e '.output[0].records.total_rows == 1' /tmp/answer")
                  t.assertEqual(sql_status("reader:another"), "401")
                  # Every object of the repository, not only the files of the newest commit.
                  server.succeed("git -C /srv/git/fleet.git cat-file --batch-all-objects --batch > /tmp/objects")
                  server.succeed("grep -aq 'users: ENC\\[AES256_GCM' /tmp/objects")
                  server.fail("grep -aqF \"$(cat ${keys}/password)\" /tmp/objects")
                  server.fail("grep -aqF \"$(printf 'reader=%s\\n' $(cat ${keys}/password) | base64 -w0)\" /tmp/objects")
                  server.fail("grep -aq AGE-SECRET-KEY /tmp/objects")

              # Shows that service_rules can find what the Cilium test must not have.
              with case("kube-proxy's rules are on every node"):
                  for m in machines:
                      t.assertGreater(service_rules(m), 0)

              with case("a commit moves the program to another version on the other agent"):
                  second = next(a for a in agents if a.name != first)
                  for path in (old, new):
                      second.fail(f"test -e /var/lib/nix-csi{path}")
                  server.succeed(f"systemd-run --unit=asker ${asker} {service()}")
                  server.wait_until_succeeds(f"grep -q '{old_version}' /tmp/asked", timeout=10)
                  commit("new.yaml", f"GreptimeDB {new_version}")
                  ready("apps", 240)
                  t.assertEqual(version(), new_version)
                  t.assertEqual(sql_status(right), "200")
                  server.wait_until_succeeds("test $(kubectl get pods -l app=greptimedb --no-headers | wc -l) = 1", timeout=60)
                  t.assertEqual(runs(new), second.name)

              with case("a path that no cache has is reported, and the running version goes on answering"):
                  commit("absent.yaml", "GreptimeDB from a path that no cache has")
                  server.wait_until_succeeds(
                      "kubectl get events -o json | jq -e 'any(.items[]; (.reason // \"\" | startswith(\"NixBuild\")) and (.message // \"\" | contains(\"${absent}\")))'",
                      timeout=180,
                  )
                  server.wait_until_succeeds(
                      "kubectl get -n flux-system kustomization apps -o json | jq -e --arg commit $(git -C /srv/git/fleet.git rev-parse main)"
                      " '(.status.lastAttemptedRevision // \"\" | endswith($commit))"
                      " and any(.status.conditions[]; .type == \"Ready\" and .reason == \"HealthCheckFailed\")'",
                      timeout=240,
                  )
                  show("what nixkube says", server, "kubectl get events -o json | jq -r '.items[] | select(.message // \"\" | contains(\"9.9.9\")) | [.type, .reason, .message] | @tsv'")
                  show("pods", server, "kubectl get pods -A -o wide")
                  # Chainsaw's tests notice, and name the unit.
                  ok, said = healthy("flux", timeout=5)
                  print(said, flush=True)
                  t.assertFalse(ok)
                  t.assertIn("Failed  tests 1\n", said)
                  t.assertIn('["apps"]', said)
                  # The cache was asked for the path and does not have it.
                  server.succeed("grep '\"GET /${
                    lib.substring 11 32 absent.outPath
                  }.narinfo HTTP/[0-9.]*\" 404 ' /var/log/nginx/access.log")
                  t.assertEqual(version(), new_version)

              with case("every request was answered, by the old version and then by the new"):
                  server.succeed("systemctl stop asker")
                  asked = [line.split(" ", 1) for line in server.succeed("cat /tmp/asked").splitlines()]
                  answers = [f'"version":"{v}"' for v in (old_version, new_version)]
                  counts = [sum(a in line[1] for line in asked) for a in answers]
                  failed = [line for line in asked if not any(a in line[1] for a in answers)]
                  print(f"answers: {counts[0]} from {old_version}, {counts[1]} from {new_version}, failed: {failed}", flush=True)
                  t.assertEqual(failed, [])
                  t.assertGreater(min(counts), 10)

              for m in machines:
                  show(f"images on {m.name}", m, "k3s crictl images")
                  show(f"memory and disk of {m.name}", m, "free -m; df -h /")
            '';
          };

          "${name}-cilium" = clusterTest {
            name = "${name}-cilium";
            part = kubernetes.vm-test-asking;
            serverModule = {
              virtualisation.memorySize = 3072;
              environment.etc = {
                "next/refuses.yaml".source = asking [ "steady" ];
                "next/allows.yaml".source = asking [
                  "steady"
                  "other"
                ];
              };
            };
            cases = ''
              def commit_policy(file, message):
                  server.succeed(
                      f"cd /root/fleet && cp /etc/next/{file} apps/policy.yaml && git add apps/policy.yaml && git commit -qm '{message}' && git push -q origin HEAD:main"
                  )

              def wait_answers(steady, other):
                  """The last four answers of both clients, at the same moment."""
                  last = "kubectl logs deploy/{} --tail=4 | cut -d' ' -f2 | uniq -c | xargs"
                  server.wait_until_succeeds(
                      f"test \"$({last.format('steady')})\" = '4 {steady}' && test \"$({last.format('other')})\" = '4 {other}'",
                      timeout=60,
                  )

              def policy_drops():
                  """Packets that Cilium on the program's node has dropped because a policy denied them."""
                  pod = server.succeed(f"kubectl get pods -n kube-system -l k8s-app=cilium --field-selector spec.nodeName={first} -o name").strip()
                  return int(server.succeed(
                      f"kubectl exec -n kube-system {pod} -c cilium-agent -- cilium-dbg bpf metrics list -o json"
                      " | jq '[.[] | select(.reason == \"Policy denied\" and .direction == \"ingress\") | .packets] | add // 0'"
                  ))

              with case("Cilium is the only network, without kube-proxy"):
                  assert_healthy("cilium")
                  for m in machines:
                      m.fail("ip link show flannel.1")
                      m.fail("ip link show kube-ipvs0")
                      m.succeed("ip link show cilium_host")
                      t.assertEqual(service_rules(m), 0)

              with case("without a policy both clients are answered"):
                  wait_answers("200", "200")

              with case("a commit adds a policy that refuses one of the clients"):
                  before = policy_drops()
                  commit_policy("refuses.yaml", "only steady may ask")
                  ready("apps", 120)
                  wait_answers("200", "exit-28")
                  after = policy_drops()
                  print(f"dropped by policy on {first}: {before} before, {after} after", flush=True)
                  t.assertGreater(after, before)

              with case("a commit changes the policy and the same pod is answered"):
                  pods = "kubectl get pods -l client=other -o json | jq -er '.items | if length == 1 then .[0].metadata.uid else error end'"
                  refused = server.succeed(pods)
                  commit_policy("allows.yaml", "other may ask too")
                  ready("apps", 120)
                  wait_answers("200", "200")
                  t.assertEqual(server.succeed(pods), refused)
                  steady = [line.split()[1] for line in server.succeed("kubectl logs deploy/steady").splitlines()]
                  t.assertEqual(set(steady[steady.index("200") :]), {"200"})
                  show("answers of the client that was refused, in order", server, "kubectl logs deploy/other | cut -d' ' -f2 | uniq -c")
                  show("answers of the other client, in order", server, "kubectl logs deploy/steady | cut -d' ' -f2 | uniq -c")

              show("pods", server, "kubectl get pods -A -o wide")
              for m in machines:
                  show(f"images on {m.name}", m, "k3s crictl images")
                  show(f"memory and disk of {m.name}", m, "free -m; df -h /")
            '';
          };

          "${name}-stream" = clusterTest {
            name = "${name}-stream";
            part = stream;
            serverModule = {
              virtualisation.memorySize = 3072;
              environment.etc."next/stream.yaml".source =
                (apps [
                  stream
                  { testStream.revision = "2"; }
                ])."stream.yaml";
              # The event log, which outlives the pods that serve it: five
              # lines a second, as an event store would hold them.
              services.nginx.virtualHosts.default.locations."= /events" = {
                alias = "/srv/events/log";
                extraConfig = "access_log off;";
              };
              systemd.services.events = {
                wantedBy = [ "multi-user.target" ];
                before = [ "k3s.service" ];
                script = ''
                  mkdir -p /srv/events
                  n=0
                  while :; do
                    n=$((n + 1))
                    echo "event $n" >> /srv/events/log
                    sleep 0.2
                  done
                '';
              };
            };
            cases = ''
              @contextmanager
              def showing_logs():
                  try:
                      yield
                  except Exception:
                      show("stream", server, "kubectl logs -l app=stream --prefix --tail=100")
                      for client in ("resuming", "forgetful"):
                          show(client, server, f"kubectl logs deploy/{client} --tail=300")
                      raise

              with case("an open event stream finds the new pod after a commit replaces the old one"), showing_logs():
                  def followed(client):
                      """What a client printed from its first event on: its events and its lost connections."""
                      lines = [json.loads(line) for line in server.succeed(f"kubectl logs deploy/{client}").splitlines()]
                      start = next(i for i, line in enumerate(lines) if "id" in line)
                      return [x for x in lines[start:] if "id" in x], [x for x in lines[start:] if "lost" in x]

                  clients = ("resuming", "forgetful")
                  serving = "kubectl get pods -l app=stream -o json | jq -er '.items | if length == 1 then .[0] | .metadata.name + \" \" + .spec.nodeName else error end'"
                  before, before_node = server.succeed(serving).split()
                  for client in clients:
                      server.wait_until_succeeds(f"kubectl logs deploy/{client} --tail=1 | grep '{before}' >/dev/null", timeout=30)
                  server.succeed(
                      "cd /root/fleet && cp /etc/next/stream.yaml apps/stream.yaml && git commit -qam 'another revision of the stream' && git push -q origin HEAD:main"
                  )
                  ready("apps", 180)
                  after, after_node = server.wait_until_succeeds(serving, timeout=60).split()
                  t.assertNotEqual(after, before)
                  t.assertNotEqual(after_node, before_node)
                  for client in clients:
                      server.wait_until_succeeds(f"test $(kubectl logs deploy/{client} | grep -c '{after}') -gt 20", timeout=60)

                  # The controller and the clients are on one node, so on one clock.
                  told = float(server.succeed(
                      "kubectl get events -o json | jq -er '[.items[] | select(.reason == \"SuccessfulDelete\""
                      f" and (.message | contains(\"{before}\"))) | .lastTimestamp | fromdate] | first // error'"
                  ))
                  missing: dict[str, list[int]] = {}
                  for client in clients:
                      events, lost = followed(client)
                      ids = [x["id"] for x in events]
                      missing[client] = sorted(set(range(ids[0], ids[-1] + 1)) - set(ids))
                      revisions = [x["revision"] for x in events]
                      old_times = [x["at"] for x in events if x["pod"] == before]
                      old_last = old_times[-1]
                      # The controller's time is in whole seconds.
                      longest = max(b - a for a, b in zip(old_times, old_times[1:]) if b > told)
                      new_first = min(x["at"] for x in events if x["pod"] == after)
                      print(f"{client}: events {ids[0]} to {ids[-1]}, missing {missing[client]}, lost connections {lost}", flush=True)
                      print(f"{client}: the old pod sent events until {old_last - told:.1f} s after it was told to stop, at most {longest:.1f} s apart, the new pod's first came {new_first - old_last:.1f} s later", flush=True)
                      t.assertEqual(ids, sorted(set(ids)))
                      t.assertEqual([x["event"] for x in events], [f"event {i}" for i in ids])
                      t.assertEqual({x["pod"] for x in events}, {before, after})
                      t.assertEqual(len(lost), 1)
                      # First the old revision, then the new, and never back.
                      t.assertEqual(revisions, sorted(revisions))
                      t.assertEqual(set(revisions), {"1", "2"})
                      t.assertGreater(old_last - told, 3)
                      t.assertLess(longest, 2)
                  t.assertEqual(missing["resuming"], [])
                  # Events did happen while no connection was open.
                  t.assertGreater(len(missing["forgetful"]), 0)

              show("pods", server, "kubectl get pods -A -o wide")
            '';
          };
        }
      );
    };
}
