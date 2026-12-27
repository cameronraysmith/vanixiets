# Behavioural check: the packaged omnigraph still serves magnetite's cluster
# root, and the storage-format floor recorded beside the root is the binary's.
#
# A cluster graph keeps the storage format it was created with: a normal open
# never migrates it, and `omnigraph upgrade` refuses cluster graphs (omnigraph
# 0.16.0 crates/omnigraph-cli/src/upgrade.rs). A release whose readable range
# no longer includes that format therefore cannot serve the root at all. The
# range is printed offline by `omnigraph version --json` as
# `internal_schema.serves` ([lowest, highest]; docs/user/install.md), so the
# check runs the packaged binary and compares the range with two settings:
#   - services.omnigraph.cluster.createdAtFormat, the format magnetite's root
#     was created at;
#   - services.omnigraph.cluster.servesFloor, the floor the configuration
#     records so that evaluation (which cannot run the binary) can warn while
#     the root sits on the floor.
#
# Outcomes, first match wins:
#
#   createdAtFormat outside serves  fail: the root must be recreated
#   servesFloor != serves[0]        fail: update the recorded floor
#   createdBy writes another format fail: the two records disagree
#   the server refuses the root     fail: the root must be recreated
#   otherwise                       pass
#
# The fourth outcome covers the cluster ledger, whose version no command
# compares with what the server accepts: omnigraph 0.18 reads format 17 but
# serves no cluster 0.17 or earlier created. So the release that created the
# root (services.omnigraph.cluster.createdBy) makes a small one here, and the
# packaged omnigraph-server has to serve it, read it and write to it.
#
# An omnigraph update is the change that moves `serves`, so the pull request
# carrying it is where this fails.
{ self, lib, ... }:
let
  # The omnigraph release that created the root, from the same release assets
  # as the packaged one.
  creatorOf =
    pkgs: omnigraph: createdBy:
    omnigraph.overrideAttrs {
      inherit (createdBy) version;
      src = pkgs.fetchurl {
        inherit
          ((omnigraph.pinPlan createdBy.version)
            .artifacts.binaries.platformBinaries.${pkgs.stdenv.hostPlatform.system}
          )
          url
          ;
        inherit (createdBy) hash;
      };
    };

  # Its own schema rather than magnetite's configuration: a cookbook written
  # for a newer release would fail the older one's apply.
  clusterConfig =
    pkgs:
    pkgs.linkFarm "omnigraph-format-window-cluster" {
      "cluster.yaml" = pkgs.writeText "cluster.yaml" ''
        version: 1
        metadata:
          name: format-window
        state:
          backend: cluster
          lock: true
        graphs:
          notes:
            schema: notes.pg
        policies:
          notes:
            file: notes.policy.yaml
            applies_to: [notes]
      '';
      "notes.pg" = pkgs.writeText "notes.pg" ''
        node Note {
            slug: String @key
            text: String
        }
        edge Follows: Note -> Note
      '';
      "notes.policy.yaml" = pkgs.writeText "notes.policy.yaml" ''
        version: 1
        groups:
          operators: [admin]
        rules:
          - id: operators
            allow:
              actors: { group: operators }
              actions: [read, change, schema_apply]
      '';
    };

  formatWindow =
    pkgs:
    {
      omnigraph,
      storageUri,
      createdAtFormat,
      servesFloor,
      createdBy,
    }:
    pkgs.runCommand "omnigraph-format-window"
      {
        nativeBuildInputs = [
          omnigraph
          pkgs.curl
          pkgs.jq
        ];
        creator = creatorOf pkgs omnigraph createdBy;
        __darwinAllowLocalNetworking = true;
        meta.description = "behavioural check: the packaged omnigraph serves a cluster root made by the release that created magnetite's, reads its storage format, and the recorded floor is the binary's";
      }
      ''
        set -euo pipefail
        export HOME="$TMPDIR/home" OMNIGRAPH_HOME="$TMPDIR/omnigraph-home"
        mkdir -p "$HOME" "$OMNIGRAPH_HOME"
        omnigraph version --json > version.json
        if ! read -r version lo hi < <(jq -er '
            [.version, .internal_schema.serves[0], .internal_schema.serves[1]]
            | if (.[0] | type) == "string" and (.[1:] | all(type == "number"))
              then map(tostring) | join(" ") else error("malformed") end' version.json); then
          cat version.json >&2
          echo "FAIL: omnigraph version --json reported no internal_schema.serves range" >&2
          exit 1
        fi
        created=${toString createdAtFormat}
        floor=${toString servesFloor}
        echo "omnigraph $version reads storage formats $lo-$hi; ${storageUri} was created at $created; recorded floor $floor"

        if [ "$created" -lt "$lo" ] || [ "$created" -gt "$hi" ]; then
          cat >&2 <<EOF
        FAIL: omnigraph $version reads storage formats $lo-$hi, and the graphs of
        ${storageUri} were created at format $created
        (services.omnigraph.cluster.createdAtFormat), so the server can no longer
        open this root. A cluster graph cannot be upgraded in place: recreate the
        root under a new suffix (services.omnigraph.storageUri) and set
        createdAtFormat to the format this omnigraph writes. A root holding
        anything but example data must first be exported with the omnigraph
        release that still reads it.
        EOF
          exit 1
        fi

        if [ "$floor" != "$lo" ]; then
          {
            echo "FAIL: omnigraph $version reads storage formats $lo-$hi, and the repository records floor $floor (services.omnigraph.cluster.servesFloor); update servesFloor to $lo."
            if [ "$created" = "$lo" ]; then
              echo "The root ${storageUri} was created at format $created, this release's floor: the next release that raises the floor will not open it, so plan its recreation."
            fi
          } >&2
          exit 1
        fi

        written=$("$creator/bin/omnigraph" version --json | jq -r .internal_schema.writes)
        if [ "$written" != "$created" ]; then
          echo "FAIL: omnigraph ${createdBy.version} writes storage format $written, but services.omnigraph.cluster records createdAtFormat $created beside it (createdBy)." >&2
          exit 1
        fi

        root="$TMPDIR/root"
        mkdir "$root"
        cp -rL ${clusterConfig pkgs} config
        export OMNIGRAPH_SERVER_BEARER_TOKENS_JSON='{"admin":"format-window"}'
        address=127.0.0.1:18080
        server=

        # Starts <package>'s server on the root and waits until it is ready;
        # false once the server has exited or two minutes have passed.
        serve() {
          "$1/bin/omnigraph-server" --cluster "$root" --bind "$address" --require-all-graphs \
            > server.log 2>&1 &
          server=$!
          for _ in $(seq 1200); do
            if curl -fsS "http://$address/readyz" 2>/dev/null \
              | jq -e '.ready and .ready_graph_count == 1' > /dev/null; then
              return 0
            fi
            kill -0 "$server" 2>/dev/null || return 1
            sleep 0.1
          done
          return 1
        }
        # A clean stop releases the server's lock on the root.
        stop() {
          kill "$server"
          wait "$server"
        }
        request() { # <path> [curl arguments]
          local path=$1
          shift
          curl -fsS --max-time 60 -H 'Omnigraph-Http-Api: 0.14' \
            -H 'authorization: Bearer format-window' "$@" "http://$address/graphs/notes/$path" # gitleaks:allow
        }
        load() { # <ndjson>
          request 'load/ndjson?mode=append&branch=main' \
            -H 'content-type: application/x-ndjson' --data-binary "$1" > /dev/null
        }
        entities() { request snapshot | jq '[.datasets[].entity_count] | add'; }
        refused() {
          cat server.log >&2
          cat >&2 <<EOF
        FAIL: $1.
        magnetite's root ${storageUri} was created by omnigraph ${createdBy.version}
        (services.omnigraph.cluster.createdBy), so omnigraph $version would not
        serve it either. Recreate the root under a new name, and record the
        release and the format that create it (modules/nixos/omnigraph.nix,
        "Recreating an example-data root"). A root holding anything but example
        data must first be exported with the omnigraph release that serves it.
        EOF
          exit 1
        }

        "$creator/bin/omnigraph" --as admin --target "$root" cluster apply --config config --json > apply.json
        serve "$creator" || { cat server.log >&2; echo "FAIL: omnigraph ${createdBy.version} does not serve the root it created" >&2; exit 1; }
        load '{"type":"Note","data":{"slug":"a","text":"first"}}
        {"type":"Note","data":{"slug":"b","text":"second"}}
        {"edge":"Follows","from":"b","to":"a","data":{}}'
        [ "$(entities)" = 3 ]
        stop

        serve ${omnigraph} \
          || refused "omnigraph $version does not serve a cluster root omnigraph ${createdBy.version} created"
        [ "$(entities)" = 3 ] \
          || refused "omnigraph $version does not read back the entities omnigraph ${createdBy.version} wrote"
        { load '{"type":"Note","data":{"slug":"c","text":"third"}}' && [ "$(entities)" = 4 ]; } \
          || refused "omnigraph $version cannot write to a cluster root omnigraph ${createdBy.version} created"
        stop
        echo "omnigraph $version serves, reads and writes a cluster root created by ${createdBy.version}"

        touch "$out"
      '';
in
{
  perSystem =
    { pkgs, system, ... }:
    let
      omnigraph = self.nixosConfigurations.magnetite.config.services.omnigraph;
    in
    {
      testSizes.checks = lib.optionalAttrs (system == "x86_64-linux") {
        omnigraph-format-window.class = "small";
      };
      checks = lib.optionalAttrs (system == "x86_64-linux") {
        omnigraph-format-window = formatWindow pkgs {
          inherit (omnigraph) storageUri;
          inherit (omnigraph.cluster) createdAtFormat servesFloor createdBy;
          omnigraph = omnigraph.package;
        };
      };
    };
}
