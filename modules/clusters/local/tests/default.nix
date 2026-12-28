# vmTests.<system>.cluster-<name>: the cluster on a server and one agent, taking
# everything after its network and Flux from a Git branch. The test runs the
# parts' Chainsaw tests against the cluster, and sends HTTPS requests for
# GreptimeDB's page and Flux's from a third machine that is no node. It also
# updates GreptimeDB, which is greptimedb-renumbered first.
# Stand-ins: those of ../../test-repository.nix, and authority.nix.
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
  name = "cluster-${baseNameOf ../.}";
  # The machines' system on each host that can run the test: its own processor.
  guests = {
    x86_64-linux = "x86_64-linux";
    aarch64-darwin = "aarch64-linux";
  };
  # The driver numbers the machines by name: agent, outside, server.
  serverAddress = "192.168.1.3";
  url = "http://${serverAddress}:8080";
  domain = "${serverAddress}.sslip.io";
  visitDomain = "127.0.0.1.sslip.io";
  keys = "/var/lib/cluster-keys";
  parts = [
    "flux"
    "cilium"
    "nixkube"
    "greptimedb"
    "cert-manager"
    "step-ca"
    "secrets"
    "acme-issuer"
    "gateway"
    "certificates"
    "route"
    "flux-page"
  ];
in
{
  perSystem =
    { pkgs, system, ... }:
    {
      testSizes.vmTests = lib.optionalAttrs (guests ? ${system}) {
        ${name} = {
          class = "large";
          reason = "two nodes start k3s, Cilium and every unit of the cluster before the first request";
          guestMemoryMiB = 5120;
        };
      };
      testSizes.checks = lib.optionalAttrs (system == "x86_64-linux") {
        "vm-test-evaluates-${name}" = {
          class = "medium";
          measured = false;
        };
      };

      vmTests = lib.optionalAttrs (guests ? ${system}) (
        let
          guestPkgs = withSystem guests.${system} ({ fleetPkgs, ... }: fleetPkgs);
          onMac = pkgs.stdenv.hostPlatform.isDarwin;
          new = guestPkgs.greptimedb;
          old = guestPkgs.greptimedb-renumbered;
          updated =
            (flake.lib.evalCluster {
              pkgs = guestPkgs;
              modules = [
                flake.modules.kubernetes."clusters/${baseNameOf ../.}"
                { greptimedb.package = new; }
              ];
            }).units.apps.files."greptimedb.yaml";

          node =
            { config, ... }:
            {
              virtualisation = {
                cores = 2;
                diskSize = 12288;
                writableStore = true;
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
                gateway = { inherit domain; };
                greptimedb.package = old;
              };
            };
        in
        {
          ${name} = nixosLib.runTest {
            imports = [ flake.lib.clusterVisit ];
            # `just cluster up` serves the names on the loopback address of the
            # computer that runs the machines, where its browser finds them.
            interactive.nodes.server = {
              virtualisation.forwardPorts = [
                {
                  host = {
                    address = "127.0.0.1";
                    port = 8443;
                  };
                  guest.port = 8443;
                }
              ];
              # A connection from outside the nodes' network does not reach the
              # gateway reliably through port 443 of the server; one that the
              # server itself makes does.
              networking.firewall.allowedTCPPorts = [ 8443 ];
              systemd.sockets.pages = {
                wantedBy = [ "sockets.target" ];
                listenStreams = [ "8443" ];
              };
              systemd.services.pages.serviceConfig.ExecStart =
                "${guestPkgs.systemd}/lib/systemd/systemd-socket-proxyd ${serverAddress}:443";
              vanixiets.cluster =
                { writeObjects, ... }:
                {
                  gateway.domain = lib.mkForce visitDomain;
                  # Inside the cluster, step-ca checks the names at the gateway.
                  bootstrap.coredns-custom = lib.mkForce (
                    writeObjects "coredns-custom.yaml" [
                      {
                        apiVersion = "v1";
                        kind = "ConfigMap";
                        metadata = {
                          name = "coredns-custom";
                          namespace = "kube-system";
                        };
                        data."sslip.server" = ''
                          ${visitDomain}:53 {
                              template IN A ${visitDomain} {
                                  answer "{{ .Name }} 60 IN A ${serverAddress}"
                              }
                          }
                        '';
                      }
                    ]
                  );
                };
            };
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
            nodes = {
              agent = {
                imports = [
                  flake.modules.nixos."${name}-agent"
                  node
                ];
                virtualisation = {
                  memorySize = 2176;
                  # This node's own closure, so that a fetch is a fetch.
                  useNixStoreImage = true;
                };
                services.k3s.serverAddr = "https://${serverAddress}:6443";
              };
              outside = {
                virtualisation.memorySize = 384;
                networking.hosts.${serverAddress} = [
                  "flux.${domain}"
                  "greptimedb.${domain}"
                  "test.${domain}"
                ];
                environment.systemPackages = [ guestPkgs.curl ];
              };
              server =
                { config, ... }:
                {
                  imports = [
                    flake.modules.nixos.vm-test-cluster-repository
                    flake.modules.nixos."${name}-server"
                    node
                    flake.modules.nixos.vm-test-cluster-authority
                  ];
                  vanixiets.clusterTest = { inherit keys; };
                  virtualisation = {
                    memorySize = 2560;
                    # On a Mac the host's store, shared with a guest, is too slow.
                    useNixStoreImage = onMac;
                  };
                  environment.systemPackages = [ guestPkgs.kyverno-chainsaw ];
                  environment.etc =
                    lib.genAttrs' parts (
                      part: lib.nameValuePair "chainsaw/${part}" { source = ../../../kubernetes/tests + "/${part}"; }
                    )
                    // {
                      "next/greptimedb.yaml".source = updated;
                    };
                };
            };

            testScript = ''
              import time
              from contextlib import contextmanager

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
                  show("Services", server, "kubectl get services -A -o wide")
                  show("events", server, "kubectl get events -A --sort-by=.lastTimestamp | grep -v Normal | tail -40")
                  show("gateway", server, "kubectl get gatewayclasses,gateways,httproutes -A -o yaml | grep -v managedFields | tail -250")
                  show("certificates", server, "kubectl get clusterissuers,certificates,orders,challenges -A -o wide; kubectl describe clusterissuers,challenges -A | tail -80")
                  for owner in ("cert-manager/deploy/cert-manager", "step-ca/statefulset/step-ca-step-certificates", "kube-system/deploy/cilium-operator", "kube-system/ds/cilium-envoy", "kube-system/deploy/coredns"):
                      namespace, workload = owner.split("/", 1)
                      show(workload, server, f"kubectl logs -n {namespace} {workload} --tail=40")
                  show("load balancer", server, "kubectl logs -n kube-system -l svccontroller.k3s.cattle.io/svcname --all-containers --prefix --tail=20")
                  show("repository", server, "journalctl -u fleet-repository -o cat | tail -40")
                  for m in machines:
                      show(f"memory and disk of {m.name}", m, "free -m; df -h /")

              def ready(name, timeout):
                  """Flux reports the Kustomization ready at the branch's newest commit."""
                  server.wait_until_succeeds(
                      f"kubectl get -n flux-system kustomization {name} -o json | jq -e"
                      " --arg commit $(git -C /srv/git/fleet.git rev-parse main)"
                      " '(.status.lastAppliedRevision // \"\" | endswith($commit))"
                      " and any(.status.conditions[]; .type == \"Ready\" and .status == \"True\")'",
                      timeout=timeout,
                  )

              ${builtins.readFile ../../../kubernetes/tests/chainsaw.py}
              start_all()

              with case("Flux starts with the cluster and reads the branch"):
                  server.wait_for_unit("k3s", timeout=240)
                  ready("fleet", 300)
                  server.wait_until_succeeds("test $(kubectl get nodes --no-headers | grep -cw Ready) = 2", timeout=120)

              for unit in ("cert-manager", "step-ca", "issuer", "gateway", "nixkube", "apps", "route", "flux-page"):
                  with case(f"Flux has applied the unit {unit}"):
                      ready(unit, 420)

              with case("Cilium's operator found the Gateway API's definitions at its first start"):
                  operator = "kubectl get pods -n kube-system -l io.cilium/app=operator -o json"
                  defined = server.succeed(
                      "kubectl get crd gatewayclasses.gateway.networking.k8s.io gateways.gateway.networking.k8s.io"
                      " httproutes.gateway.networking.k8s.io -o json | jq -er '[.items[].metadata.creationTimestamp] | max'"
                  ).strip()
                  started = server.succeed(
                      f"{operator} | jq -er '.items[0].status.containerStatuses[0].state.running.startedAt'"
                  ).strip()
                  print(f"the definitions came at {defined}, the operator at {started}", flush=True)
                  t.assertLess(defined, started)
                  t.assertEqual(server.succeed(f"{operator} | jq '[.items[].status.containerStatuses[].restartCount] | add'").strip(), "0")
                  server.succeed("kubectl wait gatewayclass cilium --for=condition=Accepted --timeout=10s")

              with case("every name has a certificate, which no unit waits for"):
                  server.wait_until_succeeds(
                      "test $(kubectl get certificates -n gateway-system --no-headers | wc -l) = 3"
                      " && kubectl wait certificates --all -n gateway-system --for=condition=Ready --timeout=5s",
                      timeout=180,
                  )

              with case("every part passes its Chainsaw tests"):
                  assert_healthy(${lib.concatMapStringsSep ", " (part: "\"${part}\"") parts})

              with case("a machine outside the cluster gets the page over HTTPS, checked against the root certificate"):
                  outside.fail("systemctl cat k3s.service")
                  root = server.succeed("cat ${keys}/root.crt")
                  outside.succeed(f"cat > /tmp/root.crt << 'EOF'\n{root}EOF\n")
                  page = "https://greptimedb.${domain}/dashboard/"
                  print(outside.succeed(f"curl -sSf -v -m 10 --cacert /tmp/root.crt -o /tmp/page {page} 2>&1 | grep -E 'subject|issuer|expire|HTTP/|verif'"), flush=True)
                  outside.succeed("grep -qi '<html' /tmp/page")
                  # 60: the certificate cannot be checked without the root.
                  status, _ = outside.execute(f"curl -s -m 10 -o /dev/null {page}")
                  t.assertEqual(status, 60)

              with case("Flux's page shows the units to a machine outside, and no Secret"):
                  import json
                  import re

                  flux = "https://flux.${domain}"

                  def ask(path, options=""):
                      return outside.succeed(f"curl -sSf -m 10 --cacert /tmp/root.crt {options} '{flux}{path}'")

                  shown = json.loads(ask("/api/v1/resources?kind=Kustomization"))["resources"]
                  states = {unit["name"]: unit["status"] for unit in shown}
                  print(states, flush=True)
                  t.assertEqual(states.get("gateway"), "Ready")
                  report = json.loads(ask("/api/v1/report"))["spec"]
                  t.assertIn("kustomize-controller", [part["name"] for part in report["components"]])

                  # The script holds the address to which it would send its version,
                  # and does so in the mode `production` only.
                  script = ask(re.findall(r"/assets/[^\"]+\.js", ask("/"))[0])
                  t.assertIn("MODE:`standalone`", script)
                  t.assertNotIn("MODE:`production`", script)

                  body = "-H 'Content-Type: application/json' -d '{}'"
                  for kind, namespace, name in (
                      ("Secret", "default", "greptimedb-users"),
                      ("ConfigMap", "kube-system", "coredns"),
                  ):
                      server.succeed(f"kubectl get {kind} -n {namespace} {name}")
                      wanted = {"apiVersion": "v1", "kind": kind, "namespace": namespace, "name": name}
                      answer = json.loads(ask("/api/v1/inventory/objects", body.format(json.dumps({"objects": [wanted]}))))["objects"][0]
                      t.assertEqual(answer.get("error"), "Forbidden")
                      t.assertNotIn("object", answer)
                  # Without a sign-in the page offers no log and no action: 405.
                  suspend = {"apiVersion": "kustomize.toolkit.fluxcd.io/v1", "kind": "Kustomization", "namespace": "flux-system", "name": "apps", "action": "suspend"}
                  for path, options in (
                      ("/api/v1/workload/logs?namespace=kube-system&name=coredns", ""),
                      ("/api/v1/resource/action", body.format(json.dumps(suspend))),
                  ):
                      status = outside.succeed(f"curl -s -m 10 --cacert /tmp/root.crt -o /dev/null -w '%{{http_code}}' {options} '{flux}{path}'")
                      t.assertEqual(status, "405")
                  may = "kubectl auth can-i -A --as system:serviceaccount:default:flux-page"
                  server.succeed(f"{may} list kustomizations.kustomize.toolkit.fluxcd.io")
                  for refused in (
                      "patch kustomizations.kustomize.toolkit.fluxcd.io",
                      "get secrets",
                      "get configmaps",
                      "get pods --subresource=log",
                      "create pods --subresource=exec",
                  ):
                      server.fail(f"{may} {refused}")
                  show("memory of Flux's page", server, "kubectl get pods -l app=flux-page -o wide")
                  for m in (agent, server):
                      show(f"on {m.name}", m, "pgrep -f '^/nix/store/.*/flux-operator' | while read p; do grep -E 'VmHWM|VmRSS|RssAnon' /proc/$p/status; done")
                  show("log of Flux's page", server, "kubectl logs deploy/flux-page | cut -c1-400 | tail -40")

              with case("the operator puts Flux back as the FluxInstance describes it, and the FluxInstance cannot be deleted"):
                  controller = "kubectl get deploy -n flux-system kustomize-controller -o jsonpath='{.spec.template.spec.containers[0].args}'"
                  instance = "fluxinstance -n flux-system flux"
                  t.assertIn("--requeue-dependency=5s", server.succeed(controller))
                  server.succeed(
                      "kubectl patch deploy -n flux-system kustomize-controller --type=json"
                      """ -p '[{"op": "remove", "path": "/spec/template/spec/containers/0/args"}]'"""
                  )
                  t.assertNotIn("--requeue-dependency=5s", server.succeed(controller))
                  server.succeed(f"kubectl annotate --overwrite {instance} reconcile.fluxcd.io/requestedAt=again")
                  server.wait_until_succeeds(
                      f"kubectl get {instance} -o json | jq -e '.status.lastHandledReconcileAt == \"again\""
                      " and any(.status.conditions[]; .type == \"Ready\" and .status == \"True\")'",
                      timeout=120,
                  )
                  t.assertIn("--requeue-dependency=5s", server.succeed(controller))
                  said = server.fail(f"kubectl delete {instance} --wait=false 2>&1")
                  t.assertIn("deleting the FluxInstance removes Flux", said)
                  t.assertEqual(server.succeed(f"kubectl get {instance} -o jsonpath='{{.metadata.deletionTimestamp}}'"), "")
                  show("Flux's operator", server, "kubectl get fluxinstances -A; kubectl logs -n flux-system deploy/flux-operator | cut -c1-600")
                  for m in (agent, server):
                      show(f"on {m.name}", m, "pgrep -f '^/flux-operator' | while read p; do grep -E 'VmHWM|VmRSS|RssAnon' /proc/$p/status; done")

              with case("a commit updates the program on the one agent"):
                  version = "curl -sf -m 5 http://$(kubectl get service greptimedb -o jsonpath='{.spec.clusterIP}'):4000/status | jq -r .version"
                  t.assertEqual(server.succeed(version).strip(), "${old.version}")
                  server.succeed(
                      "cd /root/fleet && cp /etc/next/greptimedb.yaml apps/ && git commit -qam 'GreptimeDB ${new.version}' && git push -q origin HEAD:main"
                  )
                  ready("apps", 240)
                  t.assertEqual(server.succeed(version).strip(), "${new.version}")
                  outside.succeed(f"curl -sSf -m 10 --cacert /tmp/root.crt -o /dev/null {page}")

              show("pods", server, "kubectl get pods -A -o wide")
              show("containers that restarted", server, "kubectl get pods -A -o json | jq -r '.items[] | select(any(.status.containerStatuses[]?; .restartCount > 0)) | .metadata.name'")
              for m in machines:
                  show(f"memory and disk of {m.name}", m, "free -m; df -h /")
            '';
          };
        }
      );
    };
}
