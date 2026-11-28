---
title: Module system primitives
description: Understanding deferredModule, evalModules, and fixpoint computation - the foundations that enable Nix configuration composition
sidebar:
  order: 3
---

The Nix module system implements a sophisticated configuration composition mechanism that can be understood through its core algebraic primitives.
This document provides three-tier explanations (intuitive, computational, and formal) for each primitive to illuminate both practical usage and mathematical structure.

Understanding these primitives is essential for working with Nix at scale because they explain why the module system supports complex patterns like conditional imports, priority overrides, and recursive submodules while maintaining predictable semantics.
The algebraic foundations are not merely theoretical—they are the reason NixOS configurations compose reliably.

### Where this fits

This document provides the foundational understanding of Nix module system primitives.
After mastering these concepts, see:

- [Flake-parts and the module system](/concepts/flake-parts-module-system/) — How flake-parts wraps these primitives for flake integration
- [Deferred module composition](/concepts/deferred-module-composition/) — Organizational patterns built on these primitives

## deferredModule

**Source reference**: [nixpkgs lib/types.nix:1138-1180](https://github.com/NixOS/nixpkgs/blob/nixos-25.11/lib/types.nix#L1138-L1180)

### Intuitive explanation

A deferred module is a module definition that hasn't been evaluated yet because it needs to wait for the final configuration to be computed.
Think of it as a recipe that says "once you know what the final meal looks like, I'll tell you what ingredients I need."
This is the fundamental mechanism that allows modules to reference the final configuration value without creating infinite loops.

The most common form is a function taking `{ config, ... }` arguments, where `config` refers to the fully-merged configuration after all modules have been combined.
This enables conditional logic like "if some other option is enabled, then enable this feature too" without the evaluator getting stuck in circular dependencies.

### Computational explanation

When you write a module as a function:

```nix
{ config, pkgs, ... }: {
  services.nginx.enable = config.services.web.enable;
}
```

This function IS called immediately during the collection phase.
The module system:

1. Collects all modules by calling their functions with args including a lazy `config` reference
2. Normalizes returned attrsets to canonical form `{ _file, key, imports, options, config }`
3. Computes a fixpoint where the lazy `config` reference resolves to the merged result

The "deferral" is in the lazy evaluation of `config` values within the returned attrsets, not in suspending function calls.

The type implementation shows this clearly:

```nix
deferredModuleWith = { staticModules ? [] }: mkOptionType {
  name = "deferredModule";
  check = x: isAttrs x || isFunction x || path.check x;
  merge = loc: defs: {
    imports = staticModules ++ map (def:
      lib.setDefaultModuleLocation "${def.file}, via option ${showOption loc}" def.value
    ) defs;
  };
  # ...
};
```

The `merge` function doesn't evaluate the modules—it just collects them into an `imports` list.
The actual evaluation happens later in `evalModules` via the fixpoint computation.

**Type vs value**: `deferredModule` is an option *type* (specifically `types.deferredModuleWith`), not a value. When you write `flake.modules.homeManager.foo = { ... }: { ... }`, you're assigning a *value* of type deferredModule to an option. The type's merge function defines how multiple such values compose.

### What "deferred" means (and doesn't mean)

The term "deferred" in module system context is frequently misunderstood:

**NOT deferred (happens immediately during collection)**:
- Module function calls — `applyModuleArgs` invokes functions eagerly
- Import resolution — paths are imported and processed during collection
- Structural normalization — modules converted to canonical form

**IS deferred (resolved later)**:
- Config value evaluation — thunks referencing `config` resolve on demand during fixpoint computation
- deferredModule-typed option consumption — values stored in options like `flake.modules.*` are only evaluated when a consumer imports them into their own `evalModules` call

The circularity in `{ config, ... }: { foo = config.bar; }` works NOT because the function call is deferred, but because `config` is a lazy reference to the fixpoint result.
The function executes immediately and returns an attrset containing an unevaluated thunk (`config.bar`).

### Formal characterization

A module is either a constant (an attribute set, or a path to a file holding one) or a function of the module arguments: `config`, `options`, `lib`, the `_module.args` values such as `pkgs`, and `specialArgs`.
The `check` of `deferredModuleWith` accepts all three forms (`isAttrs x || isFunction x || path.check x`).
A function module reads its arguments the way a reader-monad computation reads its environment, so modules are Reader-like over the module arguments; constant modules ignore them.

Every module yields option declarations and definitions:

$$
m : \text{Args} \to \{ \text{options} : \text{Options}, \text{config} : \text{Definitions} \}
$$

where $\text{Args}$ includes the final configuration as `config`:

:::note[Terminology]
"Least fixpoint" is domain-theoretic (mathematical object). "Fixpoint" or "lazy fixpoint" describes the computational mechanism. Nix does not compute via Kleene iteration—it uses demand-driven thunk evaluation.
:::

$$
\text{config}_{\text{final}} = \mu c.\, \text{merge}(m_1(c), \ldots, m_n(c))
$$

where $\mu$ denotes the least fixpoint in the definedness order (see evalModules) and $\text{merge}$ is the per-option merge described under option merging.

Modules combine at two stages:

1. **Module collection** (monoid): deferredModule values form a monoid under concatenation of imports lists—identity is the empty list `[]`, operation is list concatenation `++`—and collection happens before any option value is evaluated
2. **Definition merging** (type-dependent): each option's definitions are filtered by priority and folded by the type's merge, a semilattice for some types and an order-dependent monoid for others

### Connecting formalism to implementation

The Reader-like view corresponds to everyday Nix module syntax:

| Reader Operation | Module System Primitive | Nix Manifestation |
|------------------|-------------------------|-------------------|
| `ask` | Config access | `{ config, ... }: config.foo.bar` |
| `fmap` | Option transformation | Defining values in terms of other options |

Function modules read the module arguments the way a reader computation reads its environment.
The reader view explains how modules see `config` without explicit threading; it does not explain where `config` comes from.
`evalModules` supplies it by binding `config` to the merge of all module outputs applied to that same `config` (`let config = F config`).
The fixpoint characterization under evalModules explains why that binding denotes a value.

Concretely:

```nix
{ config, lib, ... }: {
  options.paths.base = lib.mkOption { type = lib.types.str; };
  options.paths.processed = lib.mkOption { type = lib.types.str; };

  config.paths.processed = "${config.paths.base}/processed";
}
```

This seemingly circular reference works because the module reads `config` as an argument, and `evalModules` binds that argument to the fixpoint.
Calling the module does not evaluate `config.paths.base`; it returns an attribute set holding an unevaluated thunk.
When evaluation later demands `config.paths.processed`, the thunk reads the final merged `config.paths.base` without explicit threading.

Note that while this demonstrates the fixpoint mechanism, `paths.base` must still be defined by another module or have a default value.
The module system resolves the reference to the final merged value, but doesn't create values from nothing.
If `paths.base` is undefined, evaluation will fail with "The option `paths.base' was accessed but has no value defined. Try setting the option."
This is not a limitation of the fixpoint—it's the correct behavior: the module declares it *needs* a base path but doesn't *provide* one.

## evalModules

**Source reference**: [nixpkgs lib/modules.nix:84-367](https://github.com/NixOS/nixpkgs/blob/nixos-25.11/lib/modules.nix#L84-L367)

### Intuitive explanation

`evalModules` is the function that takes a list of modules and produces a final configuration by:
1. Recursively discovering all imported modules
2. Collecting all option declarations
3. Collecting all configuration definitions
4. Computing a fixpoint where configuration values can reference the final merged result
5. Merging all definitions according to option types and priorities
6. Checking that all definitions match declared options

It's the "main" function of the module system—the evaluator that turns a collection of module fragments into a coherent configuration.

The fixpoint computation is what enables powerful patterns like "enable this service if that service is enabled" without falling into infinite recursion, because all references to `config` are accessing the same final value.

### Computational explanation

The evaluation proceeds in phases:

**Phase 1: Collection** (`collectModules`)
```nix
collectModules class modulesPath (regularModules ++ [internalModule]) args
```
Recursively expands all `imports`, filters `disabledModules`, and produces a flat list of normalized modules.

**Phase 2: Merging** (`mergeModules`)
```nix
merged = mergeModules prefix (reverseList (doCollect {}).modules);
```
Traverses the option tree, matching definitions to declarations and recursing into submodules.

**Phase 3: Fixpoint resolution**
```nix
config = let
  declaredConfig = mapAttrsRecursiveCond (v: !isOption v) (_: v: v.value) options;
  freeformConfig = /* handle unmatched definitions */;
in if declaredConfig._module.freeformType == null
   then declaredConfig
   else recursiveUpdate freeformConfig declaredConfig;
```

The fixpoint is implicit in Nix's lazy evaluation: when a module function is called with `config`, it receives a thunk that will eventually evaluate to the merged result—which may include values produced by that same function.
Nix's laziness ensures this only works if there are no strict cycles (e.g., `a = a + 1` fails, but `a = if b then x else y; b = someCondition` works).

The key implementation detail:
```nix
config = addErrorContext
  "if you get an infinite recursion here, you probably reference `config` in `imports`..."
  config;
```

This shows `config` is a self-referential binding that relies on lazy evaluation to resolve.

### Module collection as a keyed set

`collectModules` gives every module a `key`.
A module that sets `key` keeps it, and a module imported from a file is keyed by its path.
An anonymous module gets a positional key `"<parent key>:anon-<i>"` from its index in its parent's `imports` (`lib/modules.nix:546` on nixpkgs master).
`builtins.genericClosure` then walks the import graph and keeps the first module it reaches for each key.

Keyed modules therefore form a set under union: a keyed module imported from two parents is included once.
`disabledModules` removes modules from that set by path or key.
Anonymous modules are positional, so the same anonymous value imported from two parents is included twice, and its list definitions appear twice.
`builtins.genericClosure` expands each key once, but `collectStructuredModules` first loads every import occurrence into a tree, and gathering `disabledModules` from that tree (`lib/modules.nix:586` and `:603` on nixpkgs master) forces all of it, so a module imported from many parents is loaded once per import.

flake-parts sets no `key` on `flake.modules.<class>.<name>` values, so this repository keys them with `flake.lib.exportAs` (`modules/lib/export-as.nix`), which adds `key = "vanixiets/<key>"` to the module itself; one module exported under several names is then applied once.

### Formal characterization

Order partial configurations by definedness: $c_1 \sqsubseteq c_2$ when $c_2$ agrees with $c_1$ wherever $c_1$ is defined and may be defined in more places.
The least element $\bot$ is the configuration with nothing defined.
Every directed set of partial configurations has a least upper bound, so the configurations form a pointed dcpo $\mathcal{C}$.

For a fixed list of modules $m_1, \ldots, m_n$, define

$$
F : \mathcal{C} \to \mathcal{C}, \quad F(c) = \text{merge}(m_1(c), \ldots, m_n(c))
$$

which calls every module with `config` set to $c$ and merges the results per option (see option merging below).
Nix functions are Scott-continuous in the definedness order (`builtins.tryEval` aside), so $F$ is continuous, and Kleene's fixpoint theorem gives its least fixpoint:

$$
\text{evalModules}(m_1, \ldots, m_n) = \mu F = \bigsqcup_{k \geq 0} F^k(\bot)
$$

A condition such as `mkIf (!config.x)` fits this order: while `x` is $\bot$, the condition is $\bot$, and it becomes defined once `x` is.

Nix does not compute the chain $F^0(\bot), F^1(\bot), \ldots$.
Modules receive `config` as an argument (`lib/modules.nix:273` on nixpkgs master), and that argument refers back to the recursive `config` binding of the same `let` in `evalModules` (`lib/modules.nix:282`).
Together they form a lazy recursive binding, `let config = F config`, and evaluation forces only the parts of $\mu F$ that something demands.
A strict cycle has least fixpoint $\bot$ at the options it involves, and Nix reports it as infinite recursion.

$F$ is monotone in `config`, not in the set of modules.
Adding a module can remove definedness: an `mkForce` definition filters out the definitions it outranks, two unequal definitions of a `mergeEqualOption` option conflict and throw, and `disabledModules` removes modules from collection (`isDisabled` at `lib/modules.nix:484-508` and `filterModules` at `lib/modules.nix:594-614` on nixpkgs master).

**Product structure**: The configuration is a product of per-option values:

$$
\mathcal{C} = \prod_{o \in \text{Options}} \mathcal{L}_o
$$

where each option's ordering $\mathcal{L}_o$ is determined by its type:
- Primitive types (int, string): flat (only $\bot$ and incomparable values)
- `submodule`: a nested configuration with its own fixpoint

How the definitions of one option combine is the type's merge, not the definedness order; priorities, `mkMerge` and `mkOrder` act there.

**Convergence**: Nix reaches the fixpoint without exhaustive iteration because:
1. Lazy evaluation computes only demanded portions of the configuration space
2. Each demand resolves more thunks, monotonically increasing defined values
3. The demanded slice has finite height (no infinite ascending chains in practice)
4. Stabilization happens per-demanded-value, not globally across the entire configuration

The mathematical result is the same least fixpoint that Kleene iteration describes, but the computational path is different.

## Option merging primitives

**Source references**:
- [nixpkgs lib/modules.nix:1469-1509](https://github.com/NixOS/nixpkgs/blob/nixos-25.11/lib/modules.nix#L1469-L1509) (mkIf, mkMerge, mkOverride)
- [nixpkgs lib/modules.nix:1155-1257](https://github.com/NixOS/nixpkgs/blob/nixos-25.11/lib/modules.nix#L1155-L1257) (mergeDefinitions)

### Intuitive explanation

Option merging determines what happens when multiple modules define the same option.
The module system provides several primitives to control this:

**`mkMerge`**: Explicitly combine multiple values. Without this, writing `foo = [a]; foo = [b];` in the same module would be an error (duplicate attribute). `mkMerge [a b]` says "I'm intentionally providing multiple values to be merged."

**`mkOverride`** (and its aliases `mkDefault`, `mkForce`): Attach a priority to a value.
Lower numeric priorities win.
This enables the pattern where modules can set sensible defaults (`mkDefault`) that users can override without conflicts.

**`mkIf`**: Conditionally include a value.
The module system pushes the condition into each definition it wraps, so the module's attribute set keeps the same structure whatever the condition, and computing that structure does not force `config`.
A plain `if` around an attribute set that reads `config` forces `config` just to learn which attributes exist, which often causes infinite recursion.
`mkIf false` values disappear entirely (don't contribute to merging).

**`mkOrder`** (and `mkBefore`/`mkAfter`): Control the order of list elements when merging.
Useful for ensuring certain items appear first or last in merged lists.

### Computational explanation

The merging process (`mergeDefinitions`) operates in stages.
On nixpkgs master, when an option has exactly one definition and that definition carries no property wrapper (no `_type`), `mergeDefinitions` skips stages 1-3 and hands the definition straight to the type's merge ([lib/modules.nix:1373-1389](https://github.com/NixOS/nixpkgs/blob/master/lib/modules.nix#L1373-L1389)).

**Stage 1: Discharge properties**
```nix
defsNormalized = concatMap (m:
  map (value: if value._type or null == "definition" then value else { inherit (m) file; inherit value; })
  (dischargeProperties m.value)
) defs;
```

This expands `mkMerge` (flattens nested merges) and evaluates `mkIf` conditions:
- `mkMerge [a b c]` becomes `[a, b, c]`
- `mkIf true x` becomes `[x]`
- `mkIf false x` becomes `[]`

**Stage 2: Filter by priority**
```nix
defsFiltered = filterOverrides' defsNormalized;
```

Examines all `mkOverride` priorities and keeps only definitions with the highest priority (lowest number):
```nix
getPrio = def: if def.value._type or "" == "override"
               then def.value.priority
               else defaultOverridePriority;  # 100
highestPrio = foldl' (prio: def: min (getPrio def) prio) 9999 defs;
values = filter (def: getPrio def == highestPrio) defs;
```

Priority values (lower number = higher priority, "wins" in merge):
- `mkForce`: 50 (force override)
- No modifier: 100 (user value)
- `mkDefault`: 1000 (module default)
- `mkOptionDefault`: 1500 (option's own default)

**Stage 3: Sort by order**
```nix
defsSorted = if any (def: def.value._type or "" == "order") defsFiltered.values
             then sortProperties defsFiltered.values
             else defsFiltered.values;
```

For list-valued options, `mkBefore` (priority 500) items appear before default (1000) before `mkAfter` (1500).

**Stage 4: Type-specific merge**
```nix
mergedValue = if type.merge ? v2
              then checkedAndMerged.value  # new v2 protocol
              else type.merge loc defsFinal;  # classic merge
```

Each type defines its own merge function:
- Lists: concatenate
- Attribute sets: recursive merge
- Integers: must all be equal (or use `mergeEqualOption`)
- Submodules: recursive `evalModules`

### Formal characterization

For each option, `mergeDefinitions` applies a fixed pipeline to the list of definitions:

1. Discharge `mkMerge` and `mkIf`, giving a flat list of definitions
2. Keep the definitions at the minimum priority number
3. If any surviving definition carries `mkOrder`, sort by order priority
4. Fold the survivors with the type's merge

$$
\text{mergeWithPrio}([(p_1, d_1), \ldots, (p_n, d_n)]) = \text{merge}_\tau([\, d_i \mid p_i = \min_j p_j \,])
$$

The algebra of the type's merge decides whether the result depends on definition order.

**Semilattice merges** (order-independent and idempotent):
- `types.boolByOr` folds with `||`, a join on $\text{false} < \text{true}$
- Types merged by `mergeEqualOption` (`int`, `str`, `bool`, `enum` and others) return the common value when all definitions are equal and throw otherwise: a flat partial semilattice, where equal values join to themselves and unequal values have no join
- `attrsOf` of these merges pointwise, and the pointwise lift keeps the element type's properties:

$$
(f \oplus g)(n) = \begin{cases}
f(n) \oplus g(n) & \text{if } n \in \text{dom}(f) \cap \text{dom}(g) \\
f(n) & \text{if } n \in \text{dom}(f) \setminus \text{dom}(g) \\
g(n) & \text{if } n \in \text{dom}(g) \setminus \text{dom}(f)
\end{cases}
$$

For these types, the merged value depends only on the set of definitions.
The priority filter keeps that property.
Order (priority, value) pairs lexicographically:
$$
\mathcal{L}_{\text{withPrio}} = \mathbb{N}^{\text{op}} \times \mathcal{L}
$$
ordered by $(p_1, v_1) \leq (p_2, v_2)$ iff $p_1 \geq p_2$ and ($p_1 > p_2$ or $v_1 \leq v_2$).
When the base merge is a semilattice join, the priority filter computes the join in this order: the minimum priority number wins, and the values at that priority are joined.

**Monoid merges** (order-dependent):
- `listOf` concatenates: $xs \oplus ys = xs \mathbin{+\!\!+} ys$, associative with identity $[]$, but neither commutative nor idempotent
- `lines` and other separated strings concatenate strings
- `submodule` and `deferredModule` concatenate module lists

For these types, the result depends on definition order, which follows module collection order unless `mkOrder` fixes it, and a value defined twice appears twice.

**Submodules**: $\mathcal{L}_{\text{submodule}\, M} = \mu C.\, \text{Eval}(M, C)$ (recursive fixpoint).

**Conditional merging** (`mkIf`): Discharge resolves the condition before priority filtering, so `mkIf false v` contributes no definition and takes no part in priority comparison:

$$
\text{mkIf}(b, v) = \begin{cases}
[v] & \text{if } b = \text{true} \\
[\,] & \text{if } b = \text{false}
\end{cases}
$$

**Order control** (`mkBefore`, `mkAfter`): For list-typed options, elements carry an order priority $o \in \mathbb{N}$.
The merge operation first sorts by order priority, then concatenates:

$$
\text{mergeOrdered}([(o_1, xs_1), \ldots, (o_n, xs_n)]) = \text{concat}(\text{sortBy}(\pi_1, [(o_1, xs_1), \ldots, (o_n, xs_n)]))
$$

where $\text{sortBy}(\pi_1, \_)$ sorts tuples by their first component.

**What this gives modular reasoning**:
1. **Associativity**: Grouping definitions with nested `mkMerge` does not change the result, because discharge flattens nested `mkMerge` before merging
2. **Order-independence**: The result is independent of module order exactly for options whose merge is commutative (the semilattice merges above)
3. **Idempotence**: Importing a module twice equals importing it once only if the module has a `key` (see module collection under evalModules)
4. **Composability**: Submodules compose with the same pipeline as top-level options

For options with semilattice merges, each module's contribution can be read independently; for order-dependent options, the collection order is part of the meaning.

## Type system and constraints

**Source reference**: [nixpkgs lib/types.nix](https://github.com/NixOS/nixpkgs/blob/nixos-25.11/lib/types.nix) (entire file, especially type definitions)

### Intuitive explanation

Option types serve two purposes:
1. **Runtime validation**: Check that defined values match the expected shape (e.g., "is this actually an integer?")
2. **Merge behavior specification**: Define how to combine multiple definitions into a single value

Every option has a type (defaulting to `types.unspecified` if not given).
The type's `check` function validates values, and its `merge` function combines them.

Common types:
- **Primitives** (`int`, `str`, `bool`, `path`): Validate structure, require all definitions to be equal
- **Containers** (`listOf`, `attrsOf`): Recursively validate elements, concatenate or recursively merge
- **Submodules** (`submodule`, `submoduleWith`): Nest entire module evaluations
- **Combinators** (`nullOr`, `either`, `enum`): Logical combinations of types

Types form a little language for describing configuration schemas, similar to JSON Schema or TypeScript types, but with merge semantics baked in.

### Computational explanation

A type is an attribute set with specific attributes:

```nix
mkOptionType {
  name = "descriptive-name";
  description = "human-readable description";
  check = value: /* returns true if value is valid */;
  merge = loc: defs: /* combines list of definitions into single value */;

  # Optional but important:
  getSubOptions = prefix: /* for documentation and submodules */;
  getSubModules = /* list of submodules if this is a submodule type */;
  substSubModules = m: /* rebind submodules for type merging */;
  typeMerge = functor: /* merge two types (e.g., two listOfs) */;
}
```

**Type checking happens during merge**:
```nix
mergedValue =
  if isDefined then
    if type.merge ? v2 then
      if checkedAndMerged.headError or null != null
      then throw "not of type ${type.description}"
      else checkedAndMerged.value
    else if all (def: type.check def.value) defsFinal
    then type.merge loc defsFinal
    else throw "not of type ${type.description}"
  else throw "option has no value defined";
```

**Type merging** allows combining option declarations:
```nix
# Module 1
options.foo = mkOption { type = types.listOf types.int; };

# Module 2
options.foo = mkOption { type = types.listOf types.int; };

# Result: types are merged, option is declared once
```

The `typeMerge` function checks compatibility:
```nix
defaultTypeMerge = f: f':
  if f.name != f'.name then null  # incompatible
  else if hasPayload then
    if mergedPayload == null then null
    else f.type mergedPayload  # e.g., merge elemTypes
  else f.type;
```

**Submodule nesting** creates recursive evaluations:
```nix
types.submoduleWith { modules = [...]; }
```
When merged, creates a nested `evalModules` call with the submodule list, creating a recursive fixpoint:
```nix
merge = loc: defs:
  let configuration = base.extendModules {
    modules = allModules defs;
    prefix = loc;
  };
  in configuration.config;
```

### Formal characterization

Each type $\tau$ defines:

1. **Value space**: $\llbracket \tau \rrbracket \subseteq \text{Value}$ (the set of values `check` accepts)
2. **Merge function**: $\text{merge}_\tau : \text{List}(\llbracket \tau \rrbracket) \to \llbracket \tau \rrbracket$, which may throw; write $\oplus_\tau$ for its binary form

Whether $\oplus_\tau$ is a semilattice or an order-dependent monoid depends on the type (see option merging above).

**Type constructors** map types to types and lift the merge:

**ListOf functor**:
$$
\text{ListOf} : \mathbf{Type} \to \mathbf{Type}
$$
$$
\llbracket \text{listOf}\, \alpha \rrbracket = \text{List}(\llbracket \alpha \rrbracket)
$$
$$
\oplus_{\text{listOf}\, \alpha} = \text{concat} : \text{List}(\llbracket \alpha \rrbracket) \times \text{List}(\llbracket \alpha \rrbracket) \to \text{List}(\llbracket \alpha \rrbracket)
$$

**AttrsOf functor**:
$$
\text{AttrsOf} : \mathbf{Type} \to \mathbf{Type}
$$
$$
\llbracket \text{attrsOf}\, \alpha \rrbracket = \text{Name} \to \llbracket \alpha \rrbracket
$$
$$
(f \oplus_{\text{attrsOf}\, \alpha} g)(n) = \begin{cases}
f(n) \oplus_\alpha g(n) & n \in \text{dom}(f) \cap \text{dom}(g) \\
f(n) & n \in \text{dom}(f) \setminus \text{dom}(g) \\
g(n) & n \in \text{dom}(g) \setminus \text{dom}(f)
\end{cases}
$$

**Submodule as fixpoint**:
$$
\text{Submodule} : \text{List}(\text{Module}) \to \mathbf{Type}
$$
$$
\llbracket \text{submodule}\, [m_1, \ldots, m_n] \rrbracket = \mu C.\, \text{evalModules}([m_1, \ldots, m_n], C)
$$

This is a recursive type equation: the type of a submodule is defined as the fixpoint of evaluating its modules, which may themselves contain submodules.

**Type merging**: When two modules declare the same option, the system attempts to merge the two types with `typeMerge`.
Type merging is a partial binary operation on type functors:
- For `enum`, it is a join: the merged type accepts the union of both value lists
- For container types built with `elemTypeFunctor` (`listOf` and `nullOr`, for example), it merges the element types recursively (`lib/types.nix:101-112` on nixpkgs master), so `listOf (enum [ "a" ])` and `listOf (enum [ "b" ])` merge to `listOf (enum [ "a" "b" ])`
- For types with another payload, such as `strMatching` and `pathWith`, it succeeds only when the payloads are equal (`lib/types.nix:784` and `:992`)
- For types without a payload (`bool` and `package`, for example), it succeeds when the type names match (`defaultTypeMerge`, `lib/types.nix:163-178`)
- For `submodule` and `deferredModule`, it concatenates the module lists
- For different type names (`int` and `str`, for example), `defaultTypeMerge` returns null, and the system throws an error

**Constraint propagation**: Type checking is interleaved with merging via the v2 merge protocol:

$$
\text{merge}_\tau^{v2} : \text{List}(\llbracket \tau \rrbracket) \to (\llbracket \tau \rrbracket + \text{Error})
$$

returning either the merged value or a type error.
This enables fine-grained error messages pointing to specific problematic definitions.

**Why types matter for composition**: Types give:
1. **Local type checking**: Each module's definitions can be checked independently against declared types
2. **Compositional merging**: Merge operations distribute over type constructors (e.g., merging two `listOf int` gives `listOf int`)
3. **Submodule isolation**: Submodules can't violate their parent's type constraints
4. **Documentation generation**: Types provide machine-readable schemas for automatic documentation

The type system transforms the module system from untyped attribute set merging into a typed configuration language with static guarantees.

## Fixpoint computation and lazy evaluation

While not a single primitive, the interaction between Nix's lazy evaluation and the module system's fixpoint computation deserves explicit treatment.

### Intuitive explanation

The module system's "killer feature" is allowing modules to reference the final configuration while that configuration is still being computed.
This works because Nix doesn't evaluate expressions until their values are actually needed.

When you write:
```nix
{ config, ... }: {
  services.foo.enable = config.services.bar.enable;
}
```

Nix doesn't immediately try to look up `config.services.bar.enable`.
Instead, it creates a **thunk** (a suspended computation).
Later, when something needs the value of `services.foo.enable`, Nix evaluates the thunk, which triggers evaluation of `config.services.bar.enable`, which may trigger other evaluations, and so on.

As long as there's no strict cycle (A needs B's value before B is computed, and B needs A's value before A is computed), lazy evaluation finds a consistent solution.

### Computational explanation

The fixpoint is established via Nix's `let rec` binding:

```nix
let
  # Simplified view of evalModules internals
  config = mapAttrs (_: opt: opt.value) options;
  options = /* compute options by evaluating modules with 'config' */;
in config
```

This is a mutually recursive definition.
Nix resolves it by:

1. Allocating thunks for both `config` and `options`
2. When `options` is demanded, evaluate it, which may demand parts of `config`
3. When parts of `config` are demanded, evaluate those specific attributes, which demands parts of `options`
4. Continue until a consistent fixpoint is reached (or detect infinite recursion)

**Infinite recursion detection**: Nix tracks which thunks are currently being evaluated.
If evaluating thunk A demands the value of thunk A (before A has finished), that's infinite recursion:

```nix
# This fails:
{ config, ... }: {
  services.foo.value = config.services.foo.value + 1;
}
```

But conditional recursion works:
```nix
# This works:
{ config, ... }: {
  services.foo.value =
    if config.services.bar.enable
    then config.services.baz.value
    else 42;
}
```

As long as the chain of demands terminates before cycling back, lazy evaluation succeeds.

**The practical implication**: You can write modules that make decisions based on what other modules decided, creating a declarative "logic programming" style configuration where the order in which Nix forces thunks doesn't matter.

### Formal characterization

**Terminology note**: When describing the computational mechanism, we use "fixpoint" or "lazy fixpoint" to emphasize self-referential binding with demand-driven evaluation.
"Least fixpoint" is appropriate only in formal domain-theoretic contexts (like this section) where we characterize the mathematical object.
Nix does not compute via Kleene iteration `⊥, f(⊥), f²(⊥), ...`—it uses `let x = f x in x` with lazy thunk resolution.

The fixpoint computation implements a **domain-theoretic least fixpoint** via Nix's lazy evaluation strategy.

**Domains**: Nix values ordered by information content form a pointed dcpo:
1. Every directed subset has a least upper bound
2. The ordering represents "information content" ($\bot \sqsubseteq x$ means $\bot$ is "less defined" than $x$), and $\bot$ is the least element

A Scott domain additionally requires algebraicity and bounded completeness; the fixpoint theorem below needs only a pointed dcpo.

The bottom element $\bot$ is the undefined value: a computation that loops or fails.
An unevaluated thunk is a representation, not $\bot$ itself: its value may be $\bot$ or defined, and only forcing it finds out which.

**Continuous functions**: Each module defines a continuous function:
$$
F_m : \mathcal{D}_{\text{Config}} \to \mathcal{D}_{\text{Config}}
$$

where $\mathcal{D}_{\text{Config}}$ is the domain of partial configurations, and continuity means:
$$
F(\bigsqcup_{i \in I} c_i) = \bigsqcup_{i \in I} F(c_i)
$$

for any directed set $\{c_i\}_{i \in I}$.

**Fixpoint theorem** (Kleene): For a continuous function $F : \mathcal{D} \to \mathcal{D}$ on a pointed dcpo $(\mathcal{D}, \sqsubseteq, \bot)$, the least fixpoint exists and equals:

$$
\mu F = \bigsqcup_{n \geq 0} F^n(\bot)
$$

Nix's lazy evaluation implements this via **demand-driven thunk resolution** (not iteration):
- All values start as thunks (unevaluated expressions)
- When a value is demanded, its thunk is forced, which may demand other thunks
- Memoization caches evaluated thunks to avoid recomputation
- No explicit iteration sequence $F^0, F^1, F^2, \ldots$ is constructed

**Demand-driven termination**: The chain $F^0(\bot) \sqsubseteq F^1(\bot) \sqsubseteq \ldots$ need not stabilise globally; a configuration can have infinitely many attributes (lazily generated `attrsOf` names, nested submodules).
What evaluation needs is stabilisation on the demanded slice: when forcing a finite set $A$ of demanded attributes terminates, it unfolds `config` only finitely often, so
$$
\exists n.\, F^n(\bot)|_A = F^{n+1}(\bot)|_A = \mu F|_A
$$

meaning the demanded values are reached in finitely many steps, while the rest of the configuration stays unevaluated.

**Thunk semantics**: A thunk is a suspended computation—an unevaluated expression whose value lies in the domain $\mathcal{D}$. An unevaluated thunk is not $\bot$: its value may be $\bot$ or defined, and forcing it either produces a value or another thunk (in case of lazy chains). The partiality aspect comes from non-termination: a thunk that loops forever never produces a value, and its value is $\bot$.

**Infinite recursion as non-termination**: A strict cycle is still a continuous function; its least fixpoint is $\bot$:
$$
F(\bot) = \bot, \quad F(F(\bot)) = \bot, \quad \ldots
$$

The option is undefined, and Nix's evaluator detects this by blackholing: a thunk under evaluation that is demanded again raises infinite recursion.

**What this means for modular reasoning**: For a given list of modules, the least fixpoint is unique, and the order in which Nix forces thunks does not change it.
Module order still matters where merges are order-dependent: list, string-concatenation and module-valued options follow collection order unless `mkOrder` fixes it.
Adding a module is not monotone in the resulting configuration: an `mkForce` definition filters out the definitions it outranks, unequal definitions of a `mergeEqualOption` option conflict and throw, and `disabledModules` removes modules from collection.
Local reasoning is sound for options with semilattice merges: each module's contribution can be read in isolation and combined by the fixpoint.

## Summary

The module system's primitives fit together as follows:

1. **Deferred modules** are constant attrsets or paths, or functions of the module arguments, Reader-like over those arguments; deferredModule values combine as a monoid under imports list concatenation
2. **evalModules** collects modules as a keyed set and binds `config` lazily to the merge of all module outputs; that binding denotes Kleene's least fixpoint in the definedness order, computed on demand
3. **Merging primitives** discharge `mkIf`/`mkMerge`, filter to the minimum priority, sort by `mkOrder` when present, and fold with the type's merge, which is a semilattice for some types and an order-dependent monoid for others
4. **Types** carry the check and merge functions, and type merging is a partial operation on type functors
5. **Lazy evaluation** forces only the demanded parts of the fixpoint, and reports strict cycles as infinite recursion

Together, these primitives give:
- Results independent of module order for options with commutative merges, and order-dependent results for list, string-concatenation and module options
- Single inclusion of keyed modules, however many times they are imported
- Nested configurations through submodules (recursive fixpoints)
- Predictable overrides through priorities
- Automatic resolution of non-strict circular references (lazy fixpoint)

Understanding these foundations explains why the module system supports complex patterns (conditional imports, priority overrides, recursive submodules), and which of them depend on module order.

## Further reading

### Related documentation

- [Flake-parts and the module system](/concepts/flake-parts-module-system/) — How flake-parts wraps evalModules for flake composition
- [Deferred module composition](/concepts/deferred-module-composition/) — Aspect-based organizational patterns using these primitives

### External resources

- [nix.dev module system tutorial](https://nix.dev/tutorials/module-system/index.html) — Official introduction to module system concepts
- [nixpkgs lib/modules.nix](https://github.com/NixOS/nixpkgs/blob/nixos-25.11/lib/modules.nix) — evalModules implementation
- [nixpkgs lib/types.nix](https://github.com/NixOS/nixpkgs/blob/nixos-25.11/lib/types.nix) — Type system implementation including deferredModule
