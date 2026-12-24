# The files of the check on names and dependencies

[names-and-dependencies.md](names-and-dependencies.md) explains the check and how to run it.
Each heading is the path of the file that the block below it holds; `spec/Map.lean` comes from [worked-map.md](worked-map.md).

## `check.sh`

Runs all of it in a fresh temporary directory, so that a failed step cannot leave old output to compare.

```sh
#!/usr/bin/env bash
# Any step that fails ends the check, and nothing from an earlier run is read.
set -euo pipefail
cd "$(dirname "$0")"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT

unread=$(find spec -name '*.lean' ! -path spec/Map.lean ! -path spec/Realization.lean \
  ! -path spec/PrintMap.lean)
if [ -n "$unread" ]; then
  echo "unread: $unread is in spec/ but this check does not read it" >&2
  exit 1
fi

export LEAN_PATH="$out"
lean -o "$out/Map.olean" spec/Map.lean
lean -o "$out/Realization.olean" spec/Realization.lean
lean --run spec/PrintMap.lean > "$out/map.json"

RUSTDOCFLAGS="-Z unstable-options --output-format json --document-hidden-items" \
  cargo doc --quiet --no-deps --workspace --document-private-items --target-dir "$out/target"
cargo metadata --no-deps --format-version 1 > "$out/cargo.json"

python3 compare_map.py "$out/map.json" "$out/cargo.json" exceptions.toml "$out/target/doc"
```

## `spec/Realization.lean`

The lists. A name written with two backticks must exist, so renaming a declaration of the map breaks this file until it follows.

```lean
import Map
set_option autoImplicit false

namespace Map

/-- Realized: the item of the code. -/
def inCode : List (Lean.Name × String) :=
  [ (``Run, "shop_domain::Run"),
    (``Command, "shop_domain::Command"),
    (``Event, "shop_domain::Event"),
    (``Refusal, "shop_domain::Refusal"),
    (``Version, "shop_domain::Version"),
    (``decide, "shop_domain::decide"),
    (``Architecture.evolve, "shop_domain::evolve"),
    (``Store, "shop_storage::Store") ]

/-- Not yet written: the item it will be. Every run prints these. -/
def planned : List (Lean.Name × String) :=
  [ (``Architecture.handle, "shop_storage::handle") ]

/-- Never an item of the code: the reason. -/
def neverInCode : List (Lean.Name × String) :=
  [ (``Architecture, "holds the operations together; each of them has its own entry"),
    (``Architecture.decide, "the signature of Map.decide, which has its own entry"),
    (``Architecture.store, "a use of Map.Store, which has its own entry"),
    (``Part, "names the crates, which are compared with Cargo's"),
    (``Part.name, "names the crates, which are compared with Cargo's"),
    (``Part.mayUse, "allows the dependencies, which are compared with Cargo's") ]

def allParts : List Part := [.domain, .storage]

/-- Fails to compile when a constructor of `Part` is missing from `allParts`. -/
theorem allParts_complete (p : Part) : p ∈ allParts := by
  cases p <;> simp [allParts]

/-- Parts whose crate is not yet written. Every run prints these. -/
def plannedParts : List Part := []

def allowed : List (String × String) :=
  allParts.flatMap fun p => p.mayUse.map fun q => (p.name, q.name)

end Map
```

## `spec/PrintMap.lean`

Prints everything the compiled map declares. It stops at a declaration it cannot describe, such as an axiom or a `partial def`, at one without an entry in the lists, and at an imported module it does not read.

```lean
import Lean
import Realization
open Lean Meta

/-- Constants Lean made itself, and instances. -/
def skipped (env : Environment) (n : Name) : Bool :=
  n.isInternalDetail || isAuxRecursor env n || isNoConfusion env n || isRecCore env n ||
    env.isProjectionFn n || isInstanceCore env n || isInstanceCore env n.getPrefix

/-- Kind and members of a declaration; `none` when this program cannot describe it. -/
def describe (env : Environment) (n : Name) : ConstantInfo → Option (String × List Name)
  | .inductInfo v => some <|
    if isStructure env n then ("structure", (getStructureFields env n).toList)
    else ("inductive", v.ctors.map fun c => c.replacePrefix n .anonymous)
  | .defnInfo _ => some ("function", [])
  | _ => none

def printMap : MetaM Unit := do
  let env ← getEnv
  for m in env.header.moduleNames do
    unless [`Init, `Std, `Lean, `Map, `Realization].any (·.isPrefixOf m) do
      throwError "module {m} is imported but not read; move it under Map"
  let listed := Map.inCode.map (fun (n, c) => (n, "code", c)) ++
    Map.planned.map (fun (n, c) => (n, "planned", c)) ++
    Map.neverInCode.map (fun (n, r) => (n, "never", r))
  let item (n user : Name) (kind : String) (members : List Name) : MetaM (String × Json) := do
    let [(_, key, value)] := listed.filter (·.1 == n)
      | throwError "{user} must stand exactly once in inCode, planned or neverInCode"
    return (key, Json.mkObj [("name", toJson user.toString), ("kind", kind),
      ("members", toJson (members.map (·.toString))), (key, value)])
  let mut items := #[]
  for (n, info) in env.constants.map₁.toList do
    let some i := env.getModuleIdxFor? n | continue
    unless (`Map).isPrefixOf env.header.moduleNames[i.toNat]! do continue
    if info matches .ctorInfo _ | .thmInfo _ then continue
    let user := (privateToUserName? n).getD n
    if skipped env user then continue
    if (← findDeclarationRanges? n).isNone then
      -- Lean adds helpers below a type without a place in the source; anything else is unseen.
      if (env.find? n.getPrefix) matches some (.inductInfo _) then continue
      throwError "{user} has no place in the source; write it out instead of generating it"
    let some (kind, members) := describe env n info
      | throwError "cannot describe {user}; add its kind here or change the map"
    let (key, json) ← item n user kind members
    items := items.push json
    -- A structure without a counterpart does not account for its fields.
    if kind == "structure" && key == "never" then
      for field in members do
        items := items.push (← item (n ++ field) (n ++ field) "function" []).2
  unless items.size == listed.length do
    throwError "Realization.lean lists a name that needs no entry of its own"
  let parts := Map.allParts.map (·.name)
  let plannedParts := Map.plannedParts.map (·.name)
  IO.println <| (Json.mkObj [("items", .arr items), ("parts", toJson parts),
    ("plannedParts", toJson plannedParts),
    ("allowed", toJson (Map.allowed.map fun (a, b) => [a, b]))]).compress

unsafe def main : IO Unit := do
  enableInitializersExecution
  initSearchPath (← findSysroot)
  let env ← importModules #[{ module := `Realization }] {} (loadExts := true)
  discard <| printMap.run'.toIO { fileName := "PrintMap", fileMap := default } { env }
```

## `compare_map.py`

The comparer; it needs nothing outside Python's standard library.

```python
import json, sys, tomllib
from pathlib import Path

RUSTDOC_FORMAT = 57
FITS = {"inductive": {"enum"}, "structure": {"struct", "trait"}, "function": {"function"}}


def public_items(index, module, prefix, seen=frozenset()):
    """Yield (path, kind, member names) for every public item a module offers."""
    for i in module["items"]:
        item, name = index[str(i)], index[str(i)]["name"]
        if item["visibility"] != "public":
            continue
        ((kind, body),) = item["inner"].items()
        body = body if isinstance(body, dict) else {}  # a macro's body is its text
        if kind == "use":
            source, i, glob = body["source"], body["id"], body["is_glob"]
            target = index.get(str(i))
            name = body["name"]
            if target is None or target["crate_id"] != 0 or (glob and "module" not in target["inner"]):
                yield f"{source}::*" if glob else f"{prefix}::{name}", "re-export", []
                continue
            ((kind, body),) = target["inner"].items()
            if glob:
                if i not in seen:
                    yield from public_items(index, body, prefix, seen | {i})
                continue
        path = f"{prefix}::{name}"
        if kind == "module":
            if i not in seen:
                yield from public_items(index, body, path, seen | {i})
            continue
        shape = body["kind"] if kind == "struct" else None
        if isinstance(shape, dict):
            ids = shape["tuple"] if "tuple" in shape else shape["plain"]["fields"]
        else:
            ids = body.get({"enum": "variants", "trait": "items"}.get(kind, ""), [])
        yield path, kind, [index[str(m)]["name"] for m in ids]
        for impl in (index[str(n)]["inner"]["impl"] for n in body.get("impls", [])):
            for m in (index[str(n)] for n in impl["items"] if impl["trait"] is None):
                if m["visibility"] == "public":
                    yield f"{path}::{m['name']}", next(iter(m["inner"])), []


def same(spec, code):
    if code and all(c.isdigit() for c in code):  # tuple struct: fields have no names
        return len(spec) == len(code)
    plain = [sorted(n.replace("_", "").lower() for n in side) for side in (spec, code)]
    return plain[0] == plain[1]


def main(map_file, cargo_file, exceptions_file, rustdoc_dir):
    spec = json.loads(Path(map_file).read_text())
    packages = {p["name"]: p for p in json.loads(Path(cargo_file).read_text())["packages"]}
    exceptions = tomllib.loads(Path(exceptions_file).read_text())
    problems, waiting, code, claimed = [], [], {}, set()

    for crate in (p.replace("-", "_") for p in packages):
        file = Path(rustdoc_dir) / f"{crate}.json"
        if not file.exists():
            sys.exit(f"unseen: no library or binary called {crate} in the package of that name")
        doc = json.loads(file.read_text())
        if doc["format_version"] != RUSTDOC_FORMAT:
            sys.exit(f"rustdoc wrote format {doc['format_version']}, this program reads {RUSTDOC_FORMAT}")
        if not doc["includes_private"]:
            sys.exit(f"{crate}: rustdoc ran without --document-private-items")
        root = doc["index"][str(doc["root"])]["inner"]["module"]
        code |= {path: rest for path, *rest in public_items(doc["index"], root, crate)}

    for item in sorted(spec["items"], key=lambda i: i["name"]):
        name = item["name"]
        if "never" in item:
            if not item["never"].strip():
                problems.append(f"no reason: {name} is never in the code")
            continue
        if "planned" in item:
            waiting.append(f"not yet: {name} will be {item['planned']}")
            if item["planned"] in code:
                problems.append(f"stale: {name} is planned, but {item['planned']} is in the code")
            continue
        path = item["code"]
        if path in claimed:
            problems.append(f"twice: {path} realizes two parts of the map")
        claimed.add(path)
        kind, members = code.get(path, (None, []))
        if kind is None:
            problems.append(f"missing: {name} names {path}, which is not public code")
        elif kind not in FITS[item["kind"]]:
            problems.append(f"differs: {name} is a {item['kind']}, {path} a {kind}")
        elif not same(item["members"], members):
            problems.append(f"differs: {name} has {item['members']}, {path} has {members}")

    for path, reason in exceptions.items():
        if not isinstance(reason, str) or not reason.strip():
            problems.append(f"no reason: exception {path}")
        if path not in code or path in claimed:
            problems.append(f"stale: exception {path} is not in the code, or is in the map")
    for path in sorted(code.keys() - claimed - exceptions.keys()):
        problems.append(f"unlisted: {path} is neither in the map nor an exception")

    parts, planned = set(spec["parts"]), set(spec["plannedParts"])
    waiting += [f"not yet: crate {p}" for p in sorted(planned)]
    problems += [f"missing: the map's part {p} has no crate" for p in sorted(parts - planned - packages.keys())]
    problems += [f"stale: crate {p} is planned, but exists" for p in sorted(planned & packages.keys())]
    problems += [f"unlisted: crate {p} is not a part of the map" for p in sorted(packages.keys() - parts)]
    used = {(p["name"], d["name"]) for p in packages.values() for d in p["dependencies"]
            if d["name"] in packages and d["kind"] != "dev"}
    for a, b in sorted(used - {tuple(d) for d in spec["allowed"]}):
        problems.append(f"dependency: {a} uses {b}, which the map does not allow")

    print("\n".join(waiting + problems))
    print(f"problems: {len(problems)}" if problems else
          f"agree: {len(claimed)} items, {len(packages)} crates, {len(used)} dependencies")
    return 1 if problems else 0


sys.exit(main(*sys.argv[1:]))
```

## `exceptions.toml`

The public items of the code that the map leaves out on purpose, each with its reason.

```toml
"shop_domain::Version::first" = "Names the start of a history; the map fixes only what a version holds."
"shop_domain::Version::position" = "Reads a field the map already lists."
```

## `lean-toolchain`

```text
leanprover/lean4:v4.36.0
```

## `rust-toolchain.toml`

```toml
[toolchain]
channel = "nightly-2026-06-01"
```

## `Cargo.toml`

```toml
[workspace]
members = ["crates/*"]
resolver = "3"
```

## `crates/shop-domain/Cargo.toml`

```toml
[package]
name = "shop-domain"
version = "0.1.0"
edition = "2024"
```

## `crates/shop-domain/src/lib.rs`

```rust
mod rules;
pub use rules::{decide, evolve};

pub enum Run {
    Open { started: u64 },
    Closed { started: u64, ended: u64 },
}

pub enum Command {
    Close { at: u64 },
}

pub enum Event {
    Closed { at: u64 },
}

pub enum Refusal {
    AlreadyClosed,
    EndsBeforeStart,
    Conflict,
}

pub struct Version {
    position: u64,
}

impl Version {
    pub fn first() -> Self {
        Version { position: 0 }
    }

    pub fn position(&self) -> u64 {
        self.position
    }
}
```

## `crates/shop-domain/src/rules.rs`

```rust
use crate::{Command, Event, Refusal, Run};

pub fn decide(command: &Command, run: &Run) -> Result<Vec<Event>, Refusal> {
    match (command, run) {
        (Command::Close { at }, Run::Open { started }) if started <= at => {
            Ok(vec![Event::Closed { at: *at }])
        }
        (Command::Close { .. }, Run::Open { .. }) => Err(Refusal::EndsBeforeStart),
        (Command::Close { .. }, Run::Closed { .. }) => Err(Refusal::AlreadyClosed),
    }
}

pub fn evolve(run: Run, event: &Event) -> Run {
    match (run, event) {
        (Run::Open { started }, Event::Closed { at }) if started <= *at => {
            Run::Closed { started, ended: *at }
        }
        (run, _) => run,
    }
}
```

## `crates/shop-storage/Cargo.toml`

```toml
[package]
name = "shop-storage"
version = "0.1.0"
edition = "2024"

[dependencies]
shop-domain = { path = "../shop-domain" }
```

## `crates/shop-storage/src/lib.rs`

```rust
use shop_domain::{Event, Refusal, Version};

pub trait Store {
    fn history(&self) -> (Vec<Event>, Version);
    fn append(&mut self, decided_on: Version, events: &[Event]) -> Result<Version, Refusal>;
}
```
