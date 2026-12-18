# checks.x86_64-linux.sops-correspondence: every public key the legacy sops
# tree names corresponds to what the repository records for it.
#
# Public data only: .sops.yaml, sops/users/*/key.json, sops/machines/*/key.json,
# the sops headers of every encrypted file under secrets/, sops/secrets/ and
# vars/, flake.secretRotation.readerKeys and flake.lib.darwinHostKeys. No host
# configuration is evaluated and nothing is decrypted, so the key set is
# static (one name, one system).
#
# A .sops.yaml anchor is named after the readerKeys entry it is the recipient
# of, so registering a key and anchoring it needs no change here. Recipients
# are compared as strings, so post-quantum (age1pq1…) and plugin (age1tagpq1…)
# recipients are judged as any other.
#
# Fails when:
# - an anchor is not a readerKeys entry, or differs from that entry's
#   recipient; or an entry with the root, home, ci or recovery role, an
#   enrolled NixOS machine or a host-key anchor below has no anchor;
# - a clan user's sops/users/<u>/key.json does not list exactly the
#   recipients of the readerKeys entries whose clanUsers name <u> (a clan
#   user holding two keys is named by two entries), no entry names <u>, or an
#   entry names a clan user that does not exist;
# - a machine anchor differs from sops/machines/<m>/key.json;
# - a host-key anchor differs from ssh-to-age of the pinned darwin host key;
# - a file under secrets/ carries recipients other than the anchors of the
#   first .sops.yaml rule whose path_regex matches it, or matches no rule;
# - an entry that declares `reads` is a recipient of a file outside that list,
#   or a listed file does not name it;
# - the fleet deployer's reach differs from flake.lib.fleetDeployer: before
#   its keys are committed, sops/users/fleet-deployer and any fleet-deployers
#   group must not exist; after, the user's key.json must be keys.age, the
#   group must hold only that user, every target's machine key must name the
#   group, and no other machine key, shared var or other machine's var may;
# - the scan finds no anchor, no rule or no file.
# Each failure mode has a mutant case that must fail, so the check cannot pass
# vacuously.
#
# path_regex is matched with jq's Oniguruma `test`, while sops uses Go RE2; the
# patterns in .sops.yaml use only anchors, literal dots, `.*`, alternation and
# groups, on which both agree. A pattern outside that subset needs this check
# revisited.
{ config, lib, ... }:
let
  inherit (config.flake.secretRotation) readerKeys;

  # The roles whose keys are readers of the legacy tree and so need an anchor.
  anchoredRoles = [
    "root"
    "home"
    "ci"
    "recovery"
  ];
  anchoredKeys = lib.attrNames (
    lib.filterAttrs (_: k: lib.any (r: lib.elem r anchoredRoles) k.roles) readerKeys
  );
  # anchor = clan machine name: every enrolled NixOS host. A darwin host's
  # machine key is no .sops.yaml recipient; its anchor, where it has one, is
  # its pinned host key below.
  machineAnchors = lib.attrNames (
    lib.filterAttrs (_: host: host.enrolled && host.class == "nixos") config.flake.lib.hosts
  );
  # anchor -> host in flake.lib.darwinHostKeys
  hostKeyAnchors = {
    blackphos = "blackphos";
  };

  tsv = attrs: lib.concatStrings (lib.mapAttrsToList (k: v: "${k}\t${v}\n") attrs);
  lines = lib.concatMapStrings (x: "${x}\n");
  pairs =
    f:
    lib.concatStrings (
      lib.concatLists (lib.mapAttrsToList (n: k: map (x: "${x}\n") (f n k)) readerKeys)
    );
  restricted = lib.filterAttrs (_: k: k.reads != null) readerKeys;

  # The fleet deployer (modules/lib/fleet-deployer.nix): a clan user mapped to
  # its own committed age key rather than to a person's login key.
  inherit (config.flake.lib) fleetDeployer;
  deployerAge = if fleetDeployer.keys == null then "" else fleetDeployer.keys.age;
in
{
  perSystem =
    { pkgs, system, ... }:
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks = {
        sops-correspondence.class = "small";
      };
      checks.sops-correspondence =
        pkgs.runCommand "sops-correspondence"
          {
            nativeBuildInputs = [
              pkgs.ssh-to-age
              pkgs.jq
              pkgs.yq-go
            ];
            readerKeys = tsv (lib.mapAttrs (_: k: k.recipient) readerKeys);
            anchoredKeys = lines anchoredKeys;
            clanUserKeys = pairs (_: k: map (u: "${u}\t${k.recipient}") k.clanUsers);
            readsKeys = tsv (lib.mapAttrs (_: k: k.recipient) restricted);
            readsPaths = pairs (n: k: map (p: "${n}\t${p}") (if k.reads == null then [ ] else k.reads));
            hostKeyAnchors = tsv (lib.mapAttrs (_: h: config.flake.lib.darwinHostKeys.${h}) hostKeyAnchors);
            machineAnchors = lines machineAnchors;
            inherit deployerAge;
            deployerTargets = lines fleetDeployer.targets;
            passAsFile = [
              "readerKeys"
              "anchoredKeys"
              "clanUserKeys"
              "readsKeys"
              "readsPaths"
              "hostKeyAnchors"
              "machineAnchors"
              "deployerTargets"
            ];
            tree = lib.fileset.toSource {
              root = ../..;
              fileset = lib.fileset.unions [
                ../../.sops.yaml
                ../../sops/users
                ../../sops/machines
                ../../secrets
                (lib.fileset.maybeMissing ../../sops/secrets)
                (lib.fileset.maybeMissing ../../sops/groups)
                (lib.fileset.maybeMissing ../../vars)
              ];
            };
            passthru.meta.description = "sops recipients correspond to the public keys the repository records";
          }
          ''
            set -uo pipefail

            # The registry data, copied so that a mutant can change it.
            mkdir data
            for f in readerKeys anchoredKeys clanUserKeys readsKeys readsPaths hostKeyAnchors machineAnchors deployerTargets; do
              p=''${f}Path
              cp "''${!p}" "data/$f"
            done

            # verify_tree <tree> <data>: prints one line per failure; returns non-zero on any.
            verify_tree() {
              local d=$1 k=$2 fails=0 n_anchors n_rules n_files=0 n_judged=0 a r u dir want have rule rel name p m g
              fail() { echo "FAIL: $*"; fails=$((fails + 1)); }
              yq '.keys[] | anchor + " " + .' "$d/.sops.yaml" > anchors
              n_anchors=$(wc -l < anchors)
              n_rules=$(yq '.creation_rules | length' "$d/.sops.yaml")
              key_of() { awk -v a="$1" '$1 == a { print $2 }' anchors; }
              recorded() { awk -F '\t' -v a="$1" '$1 == a { print $2 }' "$k/readerKeys"; }

              # Every recipient of an encrypted file, one "path<TAB>recipient" per line.
              { find "$d/secrets" -type f ! -name '.*'
                find "$d/sops/secrets" "$d/vars" -type f -name secret 2>/dev/null
              } | sed "s|^$d/||" | sort > scanned
              : > headers
              while read -r p; do
                case "$p" in
                  *.yaml | *.yml) yq '.sops.age[].recipient' "$d/$p" | awk -v p="$p" '{ print p "\t" $0 }' >> headers ;;
                esac
              done < scanned
              grep -v '\.ya\?ml$' scanned | sed "s|^|$d/|" | tr '\n' '\0' \
                | xargs -0 -r jq -r 'input_filename as $f | .sops.age[]?.recipient | $f + "\t" + .' \
                | awk -v d="$d/" 'index($0, d) == 1 { print substr($0, length(d) + 1) }' >> headers
              while read -r p; do
                fail "$p names no age recipient in its sops header"
              done < <(awk -F '\t' 'NR == FNR { seen[$1] = 1; next } !($0 in seen)' headers scanned)

              while read -r a r; do
                want=$(recorded "$a")
                if [ -z "$want" ]; then
                  fail "anchor '$a' is not a readerKeys entry"
                elif [ "$r" != "$want" ]; then
                  fail "anchor '$a' differs from readerKeys.$a.recipient"
                fi
              done < anchors
              while read -r a; do
                [ -n "$(key_of "$a")" ] || fail "readerKeys entry '$a' has no anchor"
              done < <(cat "$k/anchoredKeys" "$k/machineAnchors"; cut -f1 "$k/hostKeyAnchors")

              for dir in "$d"/sops/users/*/; do
                u=$(basename "$dir")
                [ "$u" = fleet-deployer ] && continue
                want=$(awk -F '\t' -v u="$u" '$1 == u { print $2 }' "$k/clanUserKeys" | sort)
                have=$(jq -r '.[].publickey' "$dir/key.json" 2>/dev/null | sort)
                if [ -z "$want" ]; then
                  fail "clan user '$u' is named by no readerKeys entry's clanUsers"
                elif [ "$want" != "$have" ]; then
                  fail "clan user '$u' key.json differs from the readerKeys recipients naming it"
                fi
              done
              while read -r u; do
                [ -d "$d/sops/users/$u" ] || fail "readerKeys names clan user '$u', which has no sops/users/$u"
              done < <(cut -f1 "$k/clanUserKeys" | sort -u)

              while read -r m; do
                [ "$(key_of "$m")" = "$(jq -r '.[0].publickey' "$d/sops/machines/$m/key.json" 2>/dev/null)" ] \
                  || fail "machine anchor '$m' differs from sops/machines/$m/key.json"
              done < "$k/machineAnchors"
              while IFS=$'\t' read -r a ssh; do
                [ "$(key_of "$a")" = "$(printf '%s\n' "$ssh" | ssh-to-age)" ] \
                  || fail "host-key anchor '$a' is not ssh-to-age of its pinned host key"
              done < "$k/hostKeyAnchors"

              yq -o=json '[.creation_rules[].path_regex]' "$d/.sops.yaml" > regexes.json
              grep '^secrets/' scanned > files
              n_files=$(wc -l < files)
              local -A want_of=()
              while IFS=$'\t' read -r rule rel; do
                n_judged=$((n_judged + 1))
                if [ "$rule" -lt 0 ]; then fail "$rel matches no creation rule"; continue; fi
                [ -n "''${want_of[$rule]+x}" ] || want_of[$rule]=$(yq ".creation_rules[$rule].key_groups[0].age[] | alias" "$d/.sops.yaml" \
                  | while read -r a; do key_of "$a"; done | sort)
                have=$(awk -F '\t' -v p="$rel" '$1 == p { print $2 }' headers | sort)
                [ "''${want_of[$rule]}" = "$have" ] || fail "$rel recipients differ from rule $rule"
              done < <(jq -rR --slurpfile res regexes.json \
                '. as $p | ([$res[0] | to_entries[] | select(.value as $re | $p | test($re)) | .key] | first // -1) as $i | "\($i)\t\($p)"' files)
              [ "$n_judged" -eq "$n_files" ] || fail "matched $n_judged of $n_files files under secrets/ against the rules"

              # Keys whose reach is declared file by file.
              while IFS=$'\t' read -r name r; do
                while read -r p; do
                  grep -qxF -- "$name"$'\t'"$p" "$k/readsPaths" \
                    || fail "reader key '$name' reads $p, which its reads do not list"
                done < <(awk -F '\t' -v r="$r" '$2 == r { print $1 }' headers | sort -u)
                while read -r p; do
                  grep -qxF -- "$p"$'\t'"$r" headers \
                    || fail "reader key '$name' does not read $p, which its reads list"
                done < <(awk -F '\t' -v n="$name" '$1 == n { print $2 }' "$k/readsPaths")
              done < "$k/readsKeys"

              # The fleet deployer's reach.
              if [ -z "$deployerAge" ]; then
                [ ! -e "$d/sops/users/fleet-deployer" ] || fail "sops/users/fleet-deployer exists before flake.lib.fleetDeployer.keys"
                [ ! -e "$d/sops/groups/fleet-deployers" ] || fail "sops/groups/fleet-deployers exists before flake.lib.fleetDeployer.keys"
              else
                [ "$(jq -r '.[0].publickey' "$d/sops/users/fleet-deployer/key.json" 2>/dev/null)" = "$deployerAge" ] \
                  || fail "clan user 'fleet-deployer' key.json is not flake.lib.fleetDeployer.keys.age"
                [ "$(ls "$d/sops/groups/fleet-deployers/users" 2>/dev/null)" = fleet-deployer ] \
                  || fail "sops group fleet-deployers does not hold exactly fleet-deployer"
                while read -r m; do
                  [ -e "$d/sops/secrets/$m-age.key/groups/fleet-deployers" ] \
                    || fail "$m-age.key does not name the fleet-deployers group"
                done < "$k/deployerTargets"
              fi
              while IFS= read -r -d "" g; do
                rel=''${g#"$d"/}
                case "$rel" in
                  sops/secrets/*-age.key/groups/fleet-deployers)
                    m=''${rel#sops/secrets/}; m=''${m%-age.key/groups/fleet-deployers} ;;
                  vars/per-machine/*)
                    m=''${rel#vars/per-machine/}; m=''${m%%/*} ;;
                  *) m="" ;;
                esac
                if [ -z "$m" ] || ! grep -qx -- "$m" "$k/deployerTargets"; then
                  fail "$rel gives the fleet deployer a secret outside its targets' machine keys and vars"
                fi
              done < <(find "$d/sops/secrets" "$d/vars" \( -path '*/groups/fleet-deployers' -o -path '*/users/fleet-deployer' \) -print0 2>/dev/null | sort -z)

              [ "$n_anchors" -gt 0 ] || fail "no anchors in .sops.yaml"
              [ "$n_rules" -gt 0 ] || fail "no creation rules in .sops.yaml"
              [ "$n_files" -gt 0 ] || fail "no secret files under secrets/"
              echo "read the sops headers of $(wc -l < scanned) files (secrets/ $n_files, sops/secrets/ $(grep -c '^sops/secrets/' scanned), vars/ $(grep -c '^vars/' scanned)), $(wc -l < headers) recipients;" \
                "compared $n_anchors anchors and $n_rules rules, and the $n_files secrets/ files with their rules: $fails failures"
              [ "$fails" -eq 0 ]
            }

            verify_tree "$tree" data || { echo "sops correspondence failed"; exit 1; }
            cp headers tree-headers

            # Mutants: each plants one defect and must fail; `control` cases
            # change the data without a defect and must pass.
            prepare() { rm -rf m md; cp -r "$tree" m; cp -r data md; chmod -R u+w m md; }
            mutant() {
              local name=$1; shift
              prepare
              "$@"
              if verify_tree m md > mutant.log; then
                echo "mutant '$name' passed; the check is vacuous for it"; cat mutant.log; exit 1
              fi
              echo "mutant '$name' failed as expected: $(grep -m1 FAIL mutant.log)"
            }
            control() {
              local name=$1; shift
              prepare
              "$@"
              verify_tree m md > mutant.log || { echo "control '$name' failed"; cat mutant.log; exit 1; }
              echo "control '$name' passed"
            }
            other=$(yq '.keys[] | select(anchor == "admin")' "$tree/.sops.yaml")
            # Invented recipients in the post-quantum forms; no key is behind them.
            pq=age1pq1$(head -c 1950 /dev/zero | tr '\0' q)
            tagpq=age1tagpq1$(head -c 100 /dev/zero | tr '\0' q)
            swap() { sed -i "s/$(yq ".keys[] | select(anchor == \"$1\")" m/.sops.yaml)/$2/" m/.sops.yaml; }
            user_key() { jq --arg r "$2" "$3" "m/sops/users/$1/key.json" > k.json && mv k.json "m/sops/users/$1/key.json"; }
            new_user() { mkdir -p "m/sops/users/$1" && printf '[{"publickey":"%s","type":"age"}]\n' "$2" > "m/sops/users/$1/key.json"; }
            mutant user-anchor swap raquel-user "$other"
            mutant pq-anchor-unrecorded swap admin-user "$pq"
            mutant machine-anchor swap magnetite "$other"
            mutant host-key-anchor swap blackphos "$other"
            mutant rule-recipients awk -i inplace '
              { print }
              /secrets\/shared/ { inrule = 1 }
              inrule && /- \*admin-user/ { print "        - *ci"; inrule = 0 }
            ' m/.sops.yaml
            mutant unregistered-anchor sed -i "s/^keys:$/keys:\n  - \&stranger $other/" m/.sops.yaml
            mutant dev-reintroduced sed -i "s/^keys:$/keys:\n  - \&dev age1js028xag70wpwpp47elpq50mjjv7zn7sxuwuhk8yltkjzqzdvq5qq8w8cy/" m/.sops.yaml
            mutant unanchored-key sh -c 'echo orphan >> md/anchoredKeys'
            mutant clan-user-key user_key raquel "$other" '.[0].publickey = $r'
            mutant plugin-key-unrecorded user_key crs58 "$tagpq" '. + [{publickey: $r, type: "age"}]'
            mutant unregistered-clan-user new_user stranger "$other"
            mutant clan-user-missing sh -c "printf 'ghost\t%s\n' '$other' >> md/clanUserKeys"
            mutant empty-secrets sh -c 'rm -rf m/secrets && mkdir m/secrets'
            mutant headerless-secret sh -c "echo '{}' > m/$(awk -F '\t' '$1 ~ /^vars\// { print $1; exit }' tree-headers)"
            mutant unmatchable-rule yq -i '.creation_rules[0].path_regex = "("' m/.sops.yaml

            # The first key whose reads are declared, or tara-user standing in
            # for one: declared as exactly the files that name it (control),
            # then named by a third file, then declared to read that file.
            if [ -s data/readsKeys ]; then
              IFS=$'\t' read -r rk rr < data/readsKeys
            else
              rk=tara-user rr=$(awk -F '\t' '$1 == "tara-user" { print $2 }' data/readerKeys)
            fi
            third=$(awk -F '\t' -v r="$rr" '
              $2 == r { reads[$1] = 1 } { seen[NR] = $1 }
              END { for (i = 1; i <= NR; i++) if (!(seen[i] in reads) && seen[i] !~ /^secrets\//) { print seen[i]; exit } }
            ' tree-headers)
            [ -n "$third" ] || { echo "every encrypted file names $rk; the reads cases are vacuous"; exit 1; }
            declare_reads() {
              printf '%s\t%s\n' "$rk" "$rr" > md/readsKeys
              awk -F '\t' -v r="$rr" -v k="$rk" '$2 == r { print k "\t" $1 }' tree-headers | sort -u > md/readsPaths
              [ -s md/readsPaths ] || { echo "$rk reads no file; the reads cases are vacuous"; exit 1; }
            }
            exceed_reads() {
              declare_reads
              jq --arg r "$rr" '.sops.age += [{recipient: $r, enc: "-"}]' "m/$third" > s.json && mv s.json "m/$third"
            }
            unread_reads() {
              declare_reads
              printf '%s\t%s\n' "$rk" "$third" >> md/readsPaths
            }
            control reads-exact declare_reads
            mutant reads-exceeded exceed_reads
            grep -qF "FAIL: reader key '$rk' reads $third, which its reads do not list" mutant.log \
              || { echo "mutant 'reads-exceeded' failed without naming $rk and $third"; cat mutant.log; exit 1; }
            mutant reads-unread unread_reads

            mutant deployer-reaches-stibnite sh -c 'mkdir -p m/sops/secrets/stibnite-age.key/groups && ln -s ../../../groups/fleet-deployers m/sops/secrets/stibnite-age.key/groups/fleet-deployers'
            mutant deployer-reads-shared sh -c 'mkdir -p m/vars/shared/ntfy-alerter/token/users && ln -s ../../../../../sops/users/fleet-deployer m/vars/shared/ntfy-alerter/token/users/fleet-deployer'
            if [ -z "$deployerAge" ]; then
              mutant deployer-user-early sh -c 'mkdir -p m/sops/users/fleet-deployer && echo "[{\"publickey\":\"age1x\",\"type\":\"age\"}]" > m/sops/users/fleet-deployer/key.json'
            else
              mutant deployer-key-changed sh -c "sed -i 's/$deployerAge/$other/' m/sops/users/fleet-deployer/key.json"
              first=$(head -1 data/deployerTargets)
              mutant deployer-group-missing rm "m/sops/secrets/$first-age.key/groups/fleet-deployers"
            fi

            touch "$out"
          '';
    };
}
