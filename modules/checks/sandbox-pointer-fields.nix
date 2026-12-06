# checks.x86_64-linux.sandbox-pointer-fields: every field in the
# sandbox-pointer program's READS table is defined where the locked nixbot
# defines it: a response model of web/api_routes.py, the id-token route's
# answer (web/workload_routes.py) or the token's claims (workload_identity.py),
# and every model the fixtures hold carries it in each instance. Outputs keys
# have no model and are checked in the fixtures alone. Mutants: the program
# naming a field the models lack, a fixture without a field the program reads.
{ inputs, lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks.sandbox-pointer-fields = {
        class = "medium";
        measured = false;
      };
      checks.sandbox-pointer-fields =
        pkgs.runCommand "sandbox-pointer-fields"
          {
            nativeBuildInputs = [
              pkgs.python3
              pkgs.jq
            ];
            program = ../../pkgs/by-name/sandbox-pointer/sandbox_pointer.py;
            fixtures = ../../pkgs/by-name/sandbox-pointer/fixtures;
            nixbot = "${inputs.nixbot}/nixbot/nixbot";
            meta.description = "the fields the sandbox-pointer program reads exist in the locked nixbot's source and in its fixtures";
          }
          ''
            cat >compare.py <<'EOF'
            import ast
            import json
            import pathlib
            import sys

            program, nixbot, fixtures = sys.argv[1:]


            def tree(path):
                return ast.parse(pathlib.Path(nixbot, path).read_text())


            def reads():
                for node in ast.parse(pathlib.Path(program).read_text()).body:
                    if isinstance(node, ast.Assign) and [t.id for t in node.targets if isinstance(t, ast.Name)] == ["READS"]:
                        return ast.literal_eval(node.value)
                sys.exit(f"{program} has no READS table")


            def keys(node):
                """The string keys of the dict literals and string subscript
                assignments under node."""
                found = set()
                for n in ast.walk(node):
                    if isinstance(n, ast.Dict):
                        found |= {k.value for k in n.keys if isinstance(k, ast.Constant) and isinstance(k.value, str)}
                    if isinstance(n, ast.Assign):
                        for t in n.targets:
                            if isinstance(t, ast.Subscript) and isinstance(t.slice, ast.Constant) and isinstance(t.slice.value, str):
                                found.add(t.slice.value)
                return found


            def function(module, name):
                hits = [n for n in ast.walk(module) if isinstance(n, (ast.FunctionDef, ast.AsyncFunctionDef)) and n.name == name]
                if len(hits) != 1:
                    sys.exit(f"nixbot's source has {len(hits)} functions named {name}, not one")
                return hits[0]


            def defined():
                """model -> its fields in nixbot's source, or None for a model
                checked in the fixtures alone."""
                found = {"Outputs": None}
                for node in tree("web/api_routes.py").body:
                    if isinstance(node, ast.ClassDef):
                        found[node.name] = {s.target.id for s in node.body if isinstance(s, ast.AnnAssign) and isinstance(s.target, ast.Name)}
                answer = function(tree("web/workload_routes.py"), "id_token")
                found["IdTokenAnswer"] = set().union(*(keys(r) for r in ast.walk(answer) if isinstance(r, ast.Return)))
                found["IdTokenClaims"] = keys(function(tree("workload_identity.py"), "claims"))
                return found


            def instances():
                """model -> [(where, record)] over the fixtures."""
                found = {}

                def add(model, where, record):
                    found.setdefault(model, []).append((where, record))

                for path in sorted(pathlib.Path(fixtures).glob("*.json")):
                    record = json.loads(path.read_text())
                    if path.name.startswith("builds-page-"):
                        add("BuildPage", path.name, record)
                        for i, r in enumerate(record.get("items", [])):
                            add("Build", f"{path.name} items[{i}]", r)
                    else:
                        add("BuildDetail", path.name, record)
                        add("Build", f"{path.name} build", record.get("build"))
                        for i, r in enumerate(record.get("attributes", [])):
                            add("Attribute", f"{path.name} attributes[{i}]", r)
                            if isinstance(r, dict) and r.get("status") in ("succeeded", "skipped_local"):
                                add("Outputs", f"{path.name} attributes[{i}].outputs", r.get("outputs"))
                return found


            table, fields, seen = reads(), defined(), instances()
            errors = []
            for model, names in table.items():
                if model not in fields:
                    errors.append(f"nixbot's source defines no {model}")
                    continue
                if fields[model] is None and not seen.get(model):
                    errors.append(f"no fixture holds a {model}, which only the fixtures check")
                for name in names:
                    if fields[model] is not None and name not in fields[model]:
                        errors.append(f"the program reads {model}.{name}, which nixbot's {model} lacks")
                    for where, record in seen.get(model, []):
                        if not isinstance(record, dict) or name not in record:
                            errors.append(f"the program reads {model}.{name}, which fixture {where} lacks")
            for error in errors:
                print(error)
            sys.exit(1 if errors else 0)
            EOF

            python3 compare.py "$program" "$nixbot" "$fixtures"

            # mutant PATTERN REPLACEMENT EXPECTED: the program with READS edited
            # fails naming the field.
            mutant() {
              sed "s/$1/$2/" "$program" >mutant.py
              ! cmp -s "$program" mutant.py || { echo "the program mutant $2 no longer matches READS"; exit 1; }
              if said=$(python3 compare.py mutant.py "$nixbot" "$fixtures"); then
                echo "a program reading $3 passed"; exit 1
              fi
              [[ $said == *"the program reads $3, which nixbot's "* ]] \
                || { echo "the program mutant $3 failed for another reason: $said"; exit 1; }
            }
            mutant '"status", "outputs")' '"status", "output_paths")' Attribute.output_paths
            mutant '"IdTokenAnswer": ("token",)' '"IdTokenAnswer": ("id_token",)' IdTokenAnswer.id_token
            mutant '"IdTokenClaims": ("build_id",)' '"IdTokenClaims": ("build",)' IdTokenClaims.build

            cp -r "$fixtures" mutant-fixtures
            chmod -R u+w mutant-fixtures
            jq 'del(.has_next)' "$fixtures/builds-page-1.json" >mutant-fixtures/builds-page-1.json
            if said=$(python3 compare.py "$program" "$nixbot" mutant-fixtures); then
              echo "a fixture without BuildPage.has_next passed"; exit 1
            fi
            [[ $said == "the program reads BuildPage.has_next, which fixture builds-page-1.json lacks" ]] \
              || { echo "the fixture mutant failed for another reason: $said"; exit 1; }
            touch $out
          '';
    };
}
