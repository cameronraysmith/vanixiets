# judge-objects DIR: whether Kubernetes accepts every object in the files below
# DIR. The judge is the API server of the cluster's own k3s, started without a
# node. CustomResourceDefinitions and Namespaces are really created, all else is
# a dry run: an unknown field, a wrong type, a selector that misses its template's
# labels, a mount of an undeclared volume and an unknown namespace fail. So does
# an object whose kind is defined only at run time: its definition must be among
# the files, or made by the Flux Operator. That program runs here, by the
# FluxInstance among the files, and makes all of Flux as it would in the cluster;
# each image it names must be in $IMAGES, and each condition of $INSTALLS must
# hold. It is pkgs.flux-web-ui and takes Flux's manifests from that package's
# source, $FLUX_DATA, where a cluster's operator has them in its image: the
# comparison of the two versions in modules/kubernetes/flux.nix ties them.
# Admission webhooks do not run, and no other controller acts on an object.

# Only these endings are read, so a file with another would go unjudged.
manifest=('(' -name '*.yaml' -o -name '*.yml' ')')
unjudged() { find -L "$1" ! -type d ! "${manifest[@]}"; }
mkdir work
cd work
export HOME=$PWD KUBECONFIG=$PWD/kubeconfig
[ -z "$(unjudged "$1")" ] || {
  echo "judge-objects: not a .yaml or .yml file, so not judged:"
  unjudged "$1"
  exit 1
}

# k3s writes to /etc/rancher, which a build may not: it gets an /etc of its own.
# shellcheck disable=SC2016
unshare --user --map-root-user --mount sh -c 'mount -t tmpfs tmpfs /etc && exec "$@"' sh \
  k3s server --data-dir "$PWD/k3s" --write-kubeconfig "$KUBECONFIG" \
  --bind-address 127.0.0.1 --advertise-address 127.0.0.1 --node-ip 127.0.0.1 \
  --disable-agent --egress-selector-mode disabled --flannel-backend none \
  --disable coredns,servicelb,traefik,local-storage,metrics-server \
  --disable-cloud-controller --disable-controller-manager --disable-helm-controller \
  --disable-kube-proxy --disable-network-policy --disable-scheduler > k3s.log 2>&1 &
k3s=$!
trap 'kill "$k3s" 2> /dev/null || true; wait "$k3s" || true' EXIT
for _ in {1..180}; do
  ! kubectl get --raw /readyz > /dev/null 2>&1 || break
  kill -0 "$k3s" 2> /dev/null || break
  sleep 1
done
kubectl get --raw /readyz > /dev/null || {
  tail -n 40 k3s.log
  exit 1
}

apply() { kubectl apply --server-side --validate=strict "$@" -f -; }

# Kubernetes accepts a Service that leads nowhere, so this rule is ours: every
# port of a Service with a selector is a declared port of each workload behind it.
# A workload that declares none passes when the Service gives a number, and is
# printed.
# shellcheck disable=SC2016
ports='
  [.[] | select(.spec.template.spec.containers?) | {
    namespace: (.metadata.namespace // "default"),
    labels: .spec.template.metadata.labels,
    ports: [.spec.template.spec | (.containers + (.initContainers // []))[] | .ports // [] | .[]]
  }] as $workloads
  | .[] | select(.kind == "Service" and .spec.selector)
  | (.metadata.namespace // "default") as $namespace
  | "Service \($namespace)/\(.metadata.name)" as $service
  | (.spec.selector | to_entries) as $selector
  | [$workloads[] | select(.namespace == $namespace)
      | select(.labels as $labels | $selector | all($labels[.key] == .value))] as $behind
  | if $behind == [] then "\($service): no workload has the labels it selects"
    else .spec.ports[] | (.targetPort // .port) as $port | $behind[]
      | select(any(.ports[]; .name == $port or .containerPort == $port) | not)
      | if .ports == [] and ($port | type) == "number"
        then "passed: \($service): port \($port), as the workload behind it declares none"
        else "\($service): port \($port) is not declared by a container behind it" end
    end'

# A second copy of an object in a unit makes Flux refuse the unit. The same name
# in another version of its API group is the same object.
# shellcheck disable=SC2016
twice='
  group_by([(.apiVersion | split("/")[:-1]), .kind, .metadata.namespace // "default", .metadata.name])
  | .[] | select(length > 1) | "\(.[0].kind) \(.[0].metadata.name) appears \(length) times"'

objects() {
  find -L "$1" ! -type d "${manifest[@]}" -print0 | sort -z | xargs -0 -r yq -o json -I 0 'select(. != null)'
}
objects "$1" > objects.json
[ -s objects.json ]
jq -c 'select(.kind == "Namespace" or .kind == "CustomResourceDefinition")' objects.json | apply > /dev/null
if kubectl get crd -o name | grep . > /dev/null; then
  kubectl wait --for=condition=Established crd --all --timeout=60s > /dev/null
fi

# unpinned: the images of the workloads on standard input that $IMAGES lacks, as
# the workload names them. One with a digest is never there: a preloaded image
# has only a tag.
unpinned() {
  # shellcheck disable=SC2016
  jq -rs --slurpfile pins "$IMAGES" '
    [$pins[0][] | "\(.imageName):\(.finalImageTag)"] as $pinned
    | .[] | select(.spec.template.spec.containers?) | .metadata.name as $name
    | .spec.template.spec | (.containers + (.initContainers // []))[].image
    | select(. as $image | $pinned | index($image) | not) | "\($name): \(.) is not in images.json"'
}
# Its probes and leader election belong to a pod, and it cannot wait for pods.
jq -c 'select(.kind == "FluxInstance") | .spec.wait = false' objects.json > instance.json
# It copies its data with their modes, and the store's are read-only.
cp -r --no-preserve=mode "$FLUX_DATA" data
flux-operator --storage-path data --enable-leader-election=false --web-server-port=0 \
  --metrics-addr=0 --health-addr=0 > operator.log 2>&1 &
operator=$!
apply < instance.json
kubectl wait --for=condition=Ready fluxinstance --all --all-namespaces --timeout=120s || {
  tail -n 40 operator.log
  exit 1
}
kill "$operator"
wait "$operator" || true
kubectl wait --for=condition=Established crd --all --timeout=60s > /dev/null
kubectl get deployments,services --namespace flux-system -o json | jq -c '.items[]' > installed.json
echo "the Flux Operator installs:"
jq -r 'select(.kind == "Deployment") | .spec.template.spec.containers[] | "\(.image) \(.args | join(" "))"' installed.json
[ -s installed.json ]
unpinned < installed.json | tee unpinned
[ ! -s unpinned ]
jq -r 'keys[]' "$INSTALLS" | while read -r wanted; do
  jq -es "$(jq -r --arg wanted "$wanted" '.[$wanted]' "$INSTALLS")" installed.json > /dev/null \
    || echo "the Flux Operator did not install: $wanted"
done | tee uninstalled
[ ! -s uninstalled ]

apply --dry-run=server < objects.json
jq -rs "$ports" objects.json installed.json | tee ports
! grep -qv '^passed: ' ports || exit 1
for unit in "$1"/git/*/ "$1"/k3s/; do
  objects "$unit" | jq -rs "$twice" | sed "s|^|$(basename "$unit"): |"
done | tee twice
[ ! -s twice ]

# The judge must refuse each of these, for the reason named, and take the
# workload and the Service that they are made from.
sound='{"apiVersion": "apps/v1", "kind": "Deployment", "metadata": {"name": "judged"}, "spec": {
  "selector": {"matchLabels": {"app": "judged"}}, "template": {"metadata": {"labels": {"app": "judged"}},
  "spec": {"containers": [{"name": "judged", "image": "judged", "ports": [{"name": "http", "containerPort": 80}]}]}}}}
{"apiVersion": "v1", "kind": "Service", "metadata": {"name": "judged"}, "spec": {
  "selector": {"app": "judged"}, "ports": [{"port": 8080, "targetPort": "http"}]}}'
apply --dry-run=server <<< "$sound" > /dev/null
[ -z "$(jq -rs "$ports" <<< "$sound")" ]
[ -z "$(jq -rs "$twice" <<< "$sound")" ]
refuses() {
  local said
  said=$(jq -s "$2" <<< "$sound" | jq -c '.[]' | apply --dry-run=server 2>&1) && said="accepted: $said"
  [[ $said == *"$1"* && $said != accepted:* ]] || {
    echo "judge-objects: '$2' must be refused with '$1': $said"
    exit 1
  }
}
refuses 'field not declared in schema' '.[0].spec.replica = 2'
refuses 'expected numeric' '.[0].spec.replicas = "two"'
refuses 'spec.selector: Required value' 'del(.[0].spec.selector)'
refuses 'does not match template' '.[0].spec.template.metadata.labels.app = "other"'
refuses 'Not found: "undeclared"' \
  '.[0].spec.template.spec.containers[0].volumeMounts = [{name: "undeclared", mountPath: "/x"}]'
refuses 'namespaces "undeclared" not found' '.[0].metadata.namespace = "undeclared"'
refuses 'no matches for kind' '.[0].kind = "Undeclared"'
misleads() {
  jq -s "$2" <<< "$sound" | jq -r "$ports" | grep -F "$1" > /dev/null || {
    echo "judge-objects: '$2' must be refused with '$1'"
    exit 1
  }
}
misleads 'port https is not declared' '.[1].spec.ports[0].targetPort = "https"'
misleads 'port 8080 is not declared' 'del(.[1].spec.ports[0].targetPort)'
misleads 'port http is not declared' 'del(.[0].spec.template.spec.containers[0].ports)'
misleads 'no workload has the labels' '.[1].spec.selector.app = "judge"'
for image in judged ghcr.io/fluxcd/source-controller:v0.0.0; do
  jq -s --arg image "$image" '.[0] | .spec.template.spec.containers[0].image = $image' <<< "$sound" \
    | unpinned | grep -F "$image is not in images.json" > /dev/null || {
    echo "judge-objects: the image $image must be refused"
    exit 1
  }
done
mkdir endings
touch endings/{a.yaml,b.yml,c.json}
[ "$(unjudged endings)" = endings/c.json ] || {
  echo "judge-objects: a file with another ending must be refused"
  exit 1
}
jq -s '. + [.[0] | .apiVersion = "apps/v2" | .metadata.namespace = "default"]' <<< "$sound" \
  | jq -r "$twice" | grep -xF 'Deployment judged appears 2 times' > /dev/null || {
  echo "judge-objects: an object that appears twice must be refused"
  exit 1
}
