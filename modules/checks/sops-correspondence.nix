# checks.x86_64-linux.sops-correspondence: every public key the legacy sops
# tree names corresponds to what the repository records for it.
#
# Public data only:
# - .sops.yaml, sops/users/*/key.json and sops/machines/*/key.json;
# - the sops headers of every encrypted file under secrets/, sops/secrets/ and
#   vars/, and the reader links beside the encrypted files under vars/;
# - the members of sops/groups/;
# - flake.secretRotation.readerKeys and the names in
#   flake.lib.fleetDeployer.targets.
#
# No host configuration is evaluated and nothing is decrypted, so the key set is
# static (one name, one system).
#
# A .sops.yaml anchor is named after the readerKeys entry it is the recipient
# of, so registering a key and anchoring it needs no change here. Recipients
# are compared as strings, so post-quantum (age1pq1…) and plugin (age1tagpq1…)
# recipients are judged as any other.
#
# Fails when:
# - an anchor is not a readerKeys entry, or differs from that entry's
#   recipient; or an entry with the root, home, ci or recovery role or an
#   enrolled NixOS machine has no anchor;
# - a clan user's sops/users/<u>/key.json does not list exactly the
#   recipients of the readerKeys entries whose clanUsers name <u> (a clan
#   user holding two keys is named by two entries), no entry names <u>, or an
#   entry names a clan user that does not exist;
# - a machine anchor differs from sops/machines/<m>/key.json;
# - a file under secrets/ carries recipients other than the anchors of the
#   first .sops.yaml rule whose path_regex matches it, or matches no rule;
# - a secret file under vars/ that a machine reads, through a machines/<m>
#   link beside it or a groups/<g> link whose group holds the machine, names
#   none of the keys in sops/machines/<m>/key.json (any listed key counts);
# - a machines/<m> or groups/<g> link under vars/ has no secret file beside it;
# - the key.json of a deploy target, or of a machine that reads a file under
#   vars/, is missing or lists no key;
# - some file under vars/ names a machine's key, but none is linked to that
#   machine; or no file under vars/ is linked to any deploy target;
#   Some files under vars/per-machine/<host>/ are deliberately linked to no
#   machine because no host is given them (emergency-access, for example), so
#   a file with no link is not judged;
# - an entry that declares `reads` is a recipient of a file outside that list,
#   or a listed file does not name it;
# - the fleet deployer reads a secret. Before its keys are committed,
#   sops/users/fleet-deployer and any fleet-deployers group must not exist.
#   Once they are committed, the user's key.json must be keys.age and the group
#   must hold only that user. In both states no secret may name the group or the
#   user, and no sops header may name keys.age, since a deploy uploads nothing;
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
  # machine key is no .sops.yaml recipient.
  machineAnchors = lib.attrNames (
    lib.filterAttrs (_: host: host.enrolled && host.class == "nixos") config.flake.lib.hosts
  );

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
              pkgs.jq
              pkgs.yq-go
            ];
            readerKeys = tsv (lib.mapAttrs (_: k: k.recipient) readerKeys);
            anchoredKeys = lines anchoredKeys;
            clanUserKeys = pairs (_: k: map (u: "${u}\t${k.recipient}") k.clanUsers);
            readsKeys = tsv (lib.mapAttrs (_: k: k.recipient) restricted);
            readsPaths = pairs (n: k: map (p: "${n}\t${p}") (if k.reads == null then [ ] else k.reads));
            machineAnchors = lines machineAnchors;
            deployTargets = lines fleetDeployer.targets;
            inherit deployerAge;
            passAsFile = [
              "readerKeys"
              "anchoredKeys"
              "clanUserKeys"
              "readsKeys"
              "readsPaths"
              "machineAnchors"
              "deployTargets"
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
            for f in readerKeys anchoredKeys clanUserKeys readsKeys readsPaths machineAnchors deployTargets; do
              p=''${f}Path
              cp "''${!p}" "data/$f"
            done

            # verify_tree <tree> <data>: prints one line per failure; returns non-zero on any.
            verify_tree() {
              local d=$1 k=$2 fails=0 n_anchors n_rules n_files=0 n_judged=0 n_vars=0 a r u dir want have rule rel name p m g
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
              done < <(cat "$k/anchoredKeys" "$k/machineAnchors")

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

              # Every secret file under vars/ that a machine reads names one of the
              # machine's keys. The two lists hold "path<TAB>machine" lines:
              # vars_reads by the links, vars_encrypted by the recipients.
              : > machine_keys
              for dir in "$d"/sops/machines/*/; do
                m=$(basename "$dir")
                jq -r --arg m "$m" '.[].publickey // empty | select(. != "") | $m + "\t" + .' "$dir/key.json" 2>/dev/null >> machine_keys
              done
              find "$d/sops/groups" -path '*/machines/*' 2>/dev/null \
                | sed -nE "s,^.*/groups/([^/]+)/machines/([^/]+)\$,\1\t\2,p" > group_machines
              find "$d/vars" -type l \( -path '*/machines/*' -o -path '*/groups/*' \) 2>/dev/null \
                | sed -nE "s,^$d/(.*)/(machines|groups)/([^/]+)\$,\1/secret\t\2\t\3,p" | sort > links
              awk -F '\t' -v OFS='\t' '
                FILENAME == ARGV[1] { file[$1]; next }
                FILENAME == ARGV[2] { members[$1] = members[$1] $2 "\t"; next }
                !($1 in file) { next }
                $2 == "machines" { print $1, $3 }
                $2 == "groups" { n = split(members[$3], h, "\t"); for (i = 1; i < n; i++) print $1, h[i] }
              ' scanned group_machines links | sort -u > vars_reads
              awk -F '\t' -v OFS='\t' '
                FILENAME == ARGV[1] { machines[$2] = machines[$2] $1 "\t"; next }
                $1 ~ /^vars\// && $2 in machines { n = split(machines[$2], h, "\t"); for (i = 1; i < n; i++) print $1, h[i] }
              ' machine_keys headers | sort -u > vars_encrypted
              cut -f2 vars_reads | sort -u > vars_readers
              while IFS=$'\t' read -r p name m; do
                fail "''${p%/secret} holds the reader link $name/$m but no secret file"
              done < <(awk -F '\t' 'FILENAME == ARGV[1] { file[$1]; next } !($1 in file)' scanned links)
              while read -r m; do
                fail "deploy target '$m' has no key in sops/machines/$m/key.json"
              done < <(comm -23 <(sort -u "$k/deployTargets") <(cut -f1 machine_keys | sort -u))
              while read -r m; do
                fail "machine '$m' reads files under vars/ but has no key in sops/machines/$m/key.json"
              done < <(comm -23 vars_readers <(cut -f1 machine_keys | sort -u))
              while IFS=$'\t' read -r p m; do
                fail "$p is read by machine '$m' but names no key of sops/machines/$m/key.json"
              done < <(comm -23 vars_reads vars_encrypted)
              while read -r m; do
                fail "files under vars/ name the key of machine '$m', but none is linked to it, so none was judged"
              done < <(comm -13 vars_readers <(cut -f2 vars_encrypted | sort -u))
              n_vars=$(cut -f1 vars_reads | uniq | wc -l)
              n_targets=$(comm -12 vars_readers <(sort -u "$k/deployTargets") | wc -l)
              [ "$n_targets" -gt 0 ] || fail "no file under vars/ is linked to any deploy target"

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
              fi
              while IFS= read -r -d "" g; do
                fail "''${g#"$d"/} gives the fleet deployer a secret"
              done < <(find "$d/sops/secrets" "$d/vars" \( -path '*/groups/fleet-deployers' -o -path '*/users/fleet-deployer' \) -print0 2>/dev/null | sort -z)
              if [ -n "$deployerAge" ]; then
                while read -r p; do
                  fail "$p is encrypted to the fleet deployer's key"
                done < <(awk -F '\t' -v r="$deployerAge" '$2 == r { print $1 }' headers | sort -u)
              fi

              [ "$n_anchors" -gt 0 ] || fail "no anchors in .sops.yaml"
              [ "$n_rules" -gt 0 ] || fail "no creation rules in .sops.yaml"
              [ "$n_files" -gt 0 ] || fail "no secret files under secrets/"
              echo "read the sops headers of $(wc -l < scanned) files (secrets/ $n_files, sops/secrets/ $(grep -c '^sops/secrets/' scanned), vars/ $(grep -c '^vars/' scanned)), $(wc -l < headers) recipients;" \
                "compared $n_anchors anchors and $n_rules rules, the $n_files secrets/ files with their rules," \
                "and $n_vars vars/ files with the keys of the $(wc -l < vars_readers) machines that read them ($n_targets of them deploy targets): $fails failures"
              [ "$fails" -eq 0 ]
            }

            verify_tree "$tree" data || { echo "sops correspondence failed"; exit 1; }
            cp headers tree-headers
            cp vars_reads tree-vars-reads
            cp vars_encrypted tree-vars-encrypted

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
            other=$(yq '.keys[] | select(anchor == "k3d-local")' "$tree/.sops.yaml")
            # Invented recipients in the post-quantum forms; no key is behind them.
            pq=age1pq1$(head -c 1950 /dev/zero | tr '\0' q)
            tagpq=age1tagpq1$(head -c 100 /dev/zero | tr '\0' q)
            swap() { sed -i "s/$(yq ".keys[] | select(anchor == \"$1\")" m/.sops.yaml)/$2/" m/.sops.yaml; }
            user_key() { jq --arg r "$2" "$3" "m/sops/users/$1/key.json" > k.json && mv k.json "m/sops/users/$1/key.json"; }
            new_user() { mkdir -p "m/sops/users/$1" && printf '[{"publickey":"%s","type":"age"}]\n' "$2" > "m/sops/users/$1/key.json"; }
            mutant user-anchor swap raquel-home-argentum "$other"
            mutant pq-anchor-unrecorded swap crs58-home-nixos "$pq"
            mutant machine-anchor swap magnetite "$other"
            mutant rule-recipients awk -i inplace '
              { print }
              /secrets\/shared/ { inrule = 1 }
              inrule && /- \*recovery/ { print "        - *k3d-local"; inrule = 0 }
            ' m/.sops.yaml
            mutant unregistered-anchor sed -i "s/^keys:$/keys:\n  - \&stranger $other/" m/.sops.yaml
            mutant dev-reintroduced sed -i "s/^keys:$/keys:\n  - \&dev age1js028xag70wpwpp47elpq50mjjv7zn7sxuwuhk8yltkjzqzdvq5qq8w8cy/" m/.sops.yaml
            mutant unanchored-key sh -c 'echo orphan >> md/anchoredKeys'
            mutant clan-user-key user_key recovery "$other" '.[0].publickey = $r'
            mutant plugin-key-unrecorded user_key recovery "$tagpq" '. + [{publickey: $r, type: "age"}]'
            mutant unregistered-clan-user new_user stranger "$other"
            mutant clan-user-missing sh -c "printf 'ghost\t%s\n' '$other' >> md/clanUserKeys"
            mutant empty-secrets sh -c 'rm -rf m/secrets && mkdir m/secrets'
            mutant headerless-secret sh -c "echo '{}' > m/$(awk -F '\t' '$1 ~ /^vars\// { print $1; exit }' tree-headers)"
            mutant unmatchable-rule yq -i '.creation_rules[0].path_regex = "("' m/.sops.yaml

            # The first key whose reads are declared, or runner-home-stibnite standing in
            # for one: declared as exactly the files that name it (control),
            # then named by a third file, then declared to read that file.
            if [ -s data/readsKeys ]; then
              IFS=$'\t' read -r rk rr < data/readsKeys
            else
              rk=runner-home-stibnite rr=$(awk -F '\t' '$1 == "runner-home-stibnite" { print $2 }' data/readerKeys)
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

            # Fails unless the last mutant's log holds the given failure.
            names() {
              grep -qF "FAIL: $1" mutant.log \
                || { echo "the last mutant failed without the message: $1"; cat mutant.log; exit 1; }
            }
            # A file under vars/ with a machine that reads it, one that machine does
            # not read, and a file with a reader that is no deploy target.
            IFS=$'\t' read -r vf vm < tree-vars-reads
            unread=$(awk -F '\t' -v m="$vm" '
              FILENAME == ARGV[1] { if ($2 == m) reads[$1]; next }
              $1 ~ /^vars\// && !($1 in reads) { print $1; exit }
            ' tree-vars-encrypted tree-headers)
            [ -n "$unread" ] || { echo "$vm reads every file under vars/; the group case is vacuous"; exit 1; }
            IFS=$'\t' read -r of om < <(awk -F '\t' 'FILENAME == ARGV[1] { target[$1]; next } !($2 in target)' data/deployTargets tree-vars-reads)
            [ -n "$om" ] || { echo "every machine that reads vars/ is a deploy target; the other-machine cases are vacuous"; exit 1; }
            # A target with no .sops.yaml anchor, so that no other rule judges its key.json.
            unanchored=$(comm -13 <(sort data/machineAnchors) \
              <(comm -12 <(sort data/deployTargets) <(cut -f2 tree-vars-reads | sort -u)) | head -n 1)
            [ -n "$unanchored" ] || { echo "every deploy target has an anchor; the key.json cases are vacuous"; exit 1; }
            # drop_key <file> <machine>
            drop_key() {
              jq --slurpfile k "m/sops/machines/$2/key.json" \
                'del(.sops.age[] | select(.recipient as $r | any($k[0][]; .publickey == $r)))' "m/$1" > s.json && mv s.json "m/$1"
            }
            group_reader() {
              mkdir -p m/sops/groups/readers/machines "m/$(dirname "$unread")/groups"
              ln -s "../../../machines/$vm" "m/sops/groups/readers/machines/$vm"
              ln -s readers "m/$(dirname "$unread")/groups/readers"
            }
            unlink_targets() {
              local t
              while read -r t; do find m/vars -type l -path "*/machines/$t" -delete; done < data/deployTargets
            }
            # Unlinks the target too, so that only the rule on targets sees the lost key.
            target_without_key() {
              find m/vars -type l -path "*/machines/$unanchored" -delete
              rm "m/sops/machines/$unanchored/key.json"
            }
            # Lists another key first, so that the files name only the second.
            second_key() {
              jq --arg r "$other" '[{publickey: $r, type: "age"}] + .' "m/sops/machines/$unanchored/key.json" > k.json \
                && mv k.json "m/sops/machines/$unanchored/key.json"
            }
            mutant machine-key-dropped drop_key "$vf" "$vm"
            names "$vf is read by machine '$vm' but names no key of sops/machines/$vm/key.json"
            mutant non-target-key-dropped drop_key "$of" "$om"
            names "$of is read by machine '$om' but names no key of sops/machines/$om/key.json"
            mutant group-reader group_reader
            names "$unread is read by machine '$vm' but names no key of sops/machines/$vm/key.json"
            mutant link-without-secret rm "m/$vf"
            names "$(dirname "$vf") holds the reader link machines/$vm but no secret file"
            mutant machine-links-dropped find m/vars -type l -path "*/machines/$om" -delete
            names "files under vars/ name the key of machine '$om', but none is linked to it"
            mutant target-links-emptied unlink_targets
            names "no file under vars/ is linked to any deploy target"
            mutant target-key-missing target_without_key
            names "deploy target '$unanchored' has no key in sops/machines/$unanchored/key.json"
            mutant linked-key-empty sh -c "echo '[]' > m/sops/machines/$om/key.json"
            names "machine '$om' reads files under vars/ but has no key in sops/machines/$om/key.json"
            mutant linked-machine-unknown ln -s ghost "m/$(dirname "$vf")/machines/ghost"
            names "machine 'ghost' reads files under vars/ but has no key in sops/machines/ghost/key.json"
            control second-key second_key

            mutant deployer-reaches-stibnite sh -c 'mkdir -p m/sops/secrets/stibnite-age.key/groups && ln -s ../../../groups/fleet-deployers m/sops/secrets/stibnite-age.key/groups/fleet-deployers'
            mutant deployer-reads-shared sh -c 'mkdir -p m/vars/shared/ntfy-alerter/token/users && ln -s ../../../../../sops/users/fleet-deployer m/vars/shared/ntfy-alerter/token/users/fleet-deployer'
            if [ -z "$deployerAge" ]; then
              mutant deployer-user-early sh -c 'mkdir -p m/sops/users/fleet-deployer && echo "[{\"publickey\":\"age1x\",\"type\":\"age\"}]" > m/sops/users/fleet-deployer/key.json'
            else
              mutant deployer-key-changed sh -c "sed -i 's/$deployerAge/$other/' m/sops/users/fleet-deployer/key.json"
              encrypted_to_deployer() {
                jq --arg r "$deployerAge" '.sops.age += [{recipient: $r, enc: "-"}]' m/sops/secrets/rosegold-age.key/secret > s.json \
                  && mv s.json m/sops/secrets/rosegold-age.key/secret
              }
              mutant deployer-encrypted-to encrypted_to_deployer
              grep -qF "FAIL: sops/secrets/rosegold-age.key/secret is encrypted to the fleet deployer's key" mutant.log \
                || { echo "mutant 'deployer-encrypted-to' failed without naming rosegold's machine key"; cat mutant.log; exit 1; }
            fi

            touch "$out"
          '';
    };
}
