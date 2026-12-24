# Run the specification and the code on the same cases

Use this recipe to find where code and specification differ, and to leave a check that shows the next difference.
It needs no lift and no proof, and it sets no limit on the language or the style of the code.
The comparison says only that both sides agree on the cases that ran.
It does not notice when both are wrong in the same way, and it reaches no input that was not generated.
It is required from the first commit of a function on; the skill's section "Compare from the first commit" has that rule.

## Contents

- [The recipe](#the-recipe)
- [A complete example](#a-complete-example)
- [What the example finds, and what it does not compare](#what-the-example-finds-and-what-it-does-not-compare)
- [When a comparison fails](#when-a-comparison-fails)
- [A specification in prose](#a-specification-in-prose)
- [A larger example to copy from](#a-larger-example-to-copy-from)

## The recipe

1. **Make the specification run.** Write each rule as a Lean function that computes, and add a small program that prints one row for each case: the input and the decision.
2. **Print the inputs in the program's own format,** the text of a configuration file, a request or a command, so that the code reads them as it does in use.
3. **Send each input through the program's real loader** and the real function behind it. A second parser written for the test leaves the first one untested.
4. **Compare every outcome, refusals and their reasons included.** Give the loader typed refusals too, and let the row say which one it was, so that a refusal for the wrong reason shows. An error that no case expects must stop the run.
5. **Run a fixed table first.** Take the values on both sides of each boundary and combine them; where the possible cases are few, take them all. The ends of the number types belong in it as well, because Lean's `Nat` and `Int` have no largest value and the code's types do; an end that is not in the table goes on the list of what is not compared.
6. **Then run random cases.** Take the seed as an argument and print it, so that a failure can be repeated. Mix in inputs that must be refused. Choose the count from the rarest fault it should find, as reckoned [below](#what-the-example-finds-and-what-it-does-not-compare).
7. **Compare the two outputs with `diff`,** and fail when a kind of result never occurs, or when there are fewer rows than asked for. An empty table agrees with everything.
8. **Change the specification on purpose, one rule at a time,** in a copy. The comparison must then fail; a change that goes unnoticed names a case missing from the table.
9. **Run all of it before every merge.** A fixed seed there keeps an unrelated change from failing; run other seeds on a schedule or by hand.

For code that keeps state, make each case a sequence of commands, and print the result after every command.
Give the code only the inputs, never the expected results.

## A complete example

An account may pay out up to its limit and its balance, unless it is frozen, and no account may be loaded with a limit higher than 500.
Put the five files into one directory and run `sh check.sh`, or `sh check.sh SEED COUNT`.
Exit status 0 means that both sides agree and every deliberate change was noticed; any other status is a failure, with its cause above it.
It needs `lean` and `rustc`.
In a Cargo project, make `compare.rs` an example of the crate, replace `mod account;` by the crate's own module, and call it with `cargo run --example compare`.
It was run with Lean 4.36.0 and Rust 1.98.

`Spec.lean`, the specification:

```lean
set_option autoImplicit false

inductive Status where
  | active | frozen
  deriving Repr, DecidableEq

structure Account where
  status : Status
  balance : Nat
  limit : Nat
  deriving Repr, DecidableEq

inductive Refusal where
  | frozen | overLimit | insufficient
  deriving Repr, DecidableEq

/-- An account whose limit is higher than 500 must not be loaded. -/
def Account.valid (a : Account) : Bool := a.limit ≤ 500

/-- The new balance, or the first reason that applies. -/
def withdraw (a : Account) (amount : Nat) : Except Refusal Nat :=
  if a.status = .frozen then .error .frozen
  else if amount > a.limit then .error .overLimit
  else if amount > a.balance then .error .insufficient
  else .ok (a.balance - amount)
```

`Cases.lean`, which prints the cases with the specification's decisions:

```lean
import Spec
set_option autoImplicit false

def Status.text : Status → String
  | .active => "active" | .frozen => "frozen"

def Refusal.text : Refusal → String
  | .frozen => "frozen" | .overLimit => "over-limit" | .insufficient => "insufficient"

/-- One row: the account in the program's own file format, the amount, the result. -/
def row (a : Account) (amount : Nat) : String :=
  let result :=
    if !a.valid then "limit-too-high"
    else match withdraw a amount with
      | .ok balance => s!"ok {balance}"
      | .error refusal => refusal.text
  s!"status={a.status.text} balance={a.balance} limit={a.limit}\t{amount}\t{result}"

/-- Every combination of the values on both sides of each boundary. -/
def fixed : IO Unit := do
  for status in [Status.active, .frozen] do
    -- The last balance is the largest `u64`, the type the program uses.
    for balance in [0, 99, 100, 101, 18446744073709551615] do
      for limit in [0, 100, 500, 501] do
        for amount in [0, 99, 100, 101, 500, 501] do
          IO.println (row { status, balance, limit } amount)

def random (seed count : Nat) : IO Unit := do
  IO.setRandSeed seed
  for _ in [:count] do
    let status := if (← IO.rand 0 4) == 0 then Status.frozen else .active
    let balance ← IO.rand 0 600
    let limit ← IO.rand 0 550
    IO.println (row { status, balance, limit } (← IO.rand 0 600))

def main : List String → IO Unit
  | [] => fixed
  | [seed, count] => do
    let (some seed, some count) := (seed.toNat?, count.toNat?)
      | throw (IO.userError "SEED and COUNT must be natural numbers")
    random seed count
  | _ => throw (IO.userError "usage: Cases [SEED COUNT]")
```

`account.rs`, the program's own code:

```rust
#[derive(Debug)]
pub struct Account {
    frozen: bool,
    balance: u64,
    limit: u64,
}

#[derive(Debug, PartialEq)]
pub enum Refusal {
    Frozen,
    OverLimit,
    Insufficient,
}

#[derive(Debug, PartialEq)]
pub enum LoadError {
    LimitTooHigh,
    Malformed(String),
}

fn malformed(reason: impl Into<String>) -> LoadError {
    LoadError::Malformed(reason.into())
}

/// The loader the program uses for its account files.
pub fn load(text: &str) -> Result<Account, LoadError> {
    let (mut status, mut balance, mut limit) = (None, None, None);
    for field in text.split_whitespace() {
        let (name, value) = field.split_once('=').ok_or_else(|| malformed("expected name=value"))?;
        let number = || value.parse::<u64>().map_err(|e| malformed(format!("{name}: {e}")));
        match name {
            "status" => status = Some(value),
            "balance" => balance = Some(number()?),
            "limit" => limit = Some(number()?),
            _ => return Err(malformed(format!("unknown field {name}"))),
        }
    }
    let frozen = match status {
        Some("active") => false,
        Some("frozen") => true,
        _ => return Err(malformed("status must be active or frozen")),
    };
    let balance = balance.ok_or_else(|| malformed("balance is missing"))?;
    let limit = limit.ok_or_else(|| malformed("limit is missing"))?;
    if limit > 500 {
        return Err(LoadError::LimitTooHigh);
    }
    Ok(Account { frozen, balance, limit })
}

impl Account {
    pub fn withdraw(&self, amount: u64) -> Result<u64, Refusal> {
        if self.frozen {
            return Err(Refusal::Frozen);
        }
        if amount > self.limit {
            return Err(Refusal::OverLimit);
        }
        self.balance.checked_sub(amount).ok_or(Refusal::Insufficient)
    }
}
```

`compare.rs`, which runs the program's code on the inputs it is given:

```rust
//! Reads `account<TAB>amount` rows and prints each with the program's own result.
mod account;

use account::{LoadError, Refusal};
use std::io::BufRead;

fn main() -> Result<(), Box<dyn std::error::Error>> {
    for line in std::io::stdin().lock().lines() {
        let line = line?;
        let (text, amount) = line.split_once('\t').ok_or("expected two columns")?;
        let amount: u64 = amount.parse()?;
        let result = match account::load(text) {
            Err(LoadError::LimitTooHigh) => "limit-too-high".to_owned(),
            // No case expects this one, so it stops the run.
            Err(LoadError::Malformed(reason)) => return Err(format!("{text}: {reason}").into()),
            Ok(account) => match account.withdraw(amount) {
                Ok(balance) => format!("ok {balance}"),
                Err(Refusal::Frozen) => "frozen".to_owned(),
                Err(Refusal::OverLimit) => "over-limit".to_owned(),
                Err(Refusal::Insufficient) => "insufficient".to_owned(),
            },
        };
        println!("{line}\t{result}");
    }
    Ok(())
}
```

`check.sh`, which runs both and compares them:

```sh
#!/bin/sh
# usage: check.sh [SEED [COUNT]]
set -eu
cd "$(dirname "$0")"
seed=${1-1}
count=${2-5000}
[ "$count" -gt 0 ] || { echo "COUNT must be positive" >&2; exit 2; }
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT

# spec DIR TABLE [SEED COUNT]: compile DIR/Spec.lean and write its table.
# Lean reports errors on stdout, so show the table when the run fails.
spec() {
    dir=$1 table=$2
    shift 2
    lean -DwarningAsError=true --root="$dir" -o "$dir/Spec.olean" "$dir/Spec.lean"
    LEAN_PATH=$dir lean -DwarningAsError=true --run Cases.lean "$@" > "$table" ||
        { cat "$table" >&2; exit 1; }
}

# code TABLE RESULT: run the program on the inputs of TABLE, without its results.
code() {
    cut -f1,2 "$1" > "$out/inputs"
    "$out/compare" < "$out/inputs" > "$2"
}

rustc --edition 2021 -D warnings -o "$out/compare" compare.rs
cp Spec.lean "$out/Spec.lean"

spec "$out" "$out/fixed.lean"
code "$out/fixed.lean" "$out/fixed.rust"
diff -u "$out/fixed.lean" "$out/fixed.rust"
tab=$(printf "\t")
for result in 'ok [0-9]*' frozen over-limit insufficient limit-too-high; do
    printf "%s: " "$result"
    grep -c "$tab$result\$" "$out/fixed.lean" # fails when no row has this result
done

echo "random cases: seed $seed, count $count"
spec "$out" "$out/random.lean" "$seed" "$count"
[ "$(wc -l < "$out/random.lean")" -eq "$count" ]
code "$out/random.lean" "$out/random.rust"
diff -u "$out/random.lean" "$out/random.rust"

# Change one rule of the specification at a time: the fixed table must differ.
changed() {
    mkdir -p "$out/changed"
    sed "$1" Spec.lean > "$out/changed/Spec.lean"
    if cmp -s Spec.lean "$out/changed/Spec.lean"; then
        echo "this change matches nothing: $1" >&2
        exit 1
    fi
    spec "$out/changed" "$out/changed.lean"
    if cmp -s "$out/changed.lean" "$out/fixed.rust"; then
        echo "change not noticed: $1" >&2
        exit 1
    fi
    echo "change noticed: $1"
}
changed 's/a.limit ≤ 500/a.limit ≤ 501/'
changed 's/a.status = .frozen/a.status = .active/'
changed 's/amount > a.limit/amount ≥ a.limit/'
changed 's/amount > a.balance/amount ≥ a.balance/'
changed 's/a.balance - amount/a.balance/'
changed 's/.error .overLimit/.error .insufficient/'
```

The run ends with one line for each change it noticed.

### What the example finds, and what it does not compare

Four trials show what each part is for:

- With `>=` instead of `>` at the limit in `account.rs`, or with 501 instead of 500 in `load`, the fixed table differs.
- With a loader that calls a limit of 501 malformed instead of too high, the run stops with that reason.
- With a wrong answer for the single balance 333, the fixed table agrees and the random cases find it.
- With only the balances 0 and 98 and the amounts 0, 99 and 501, code and specification still agree, but the changed subtraction is reported as not noticed: no case in that table pays out more than nothing.

**How many random cases.**
Multiply the count by the share of random cases that would show the fault.
The balance 333 comes up in one of 601 cases, and shows only when the account is active and loads, so in about one of 830.
The default of 5,000 cases therefore expects six hits, and misses the fault in about 1 of 400 seeds; with 500 cases more than half of the seeds would miss it.
In general a run that expects *n* hits misses with a chance of about e⁻ⁿ, so aim for at least five.
A fault that shows in one case of a million needs a row in the fixed table, not more random cases.

**Not compared.**
A project keeps such a list beside its comparison:

- Numbers of 2⁶⁴ and more. `Nat` has no largest value, so the specification accepts such a balance, while the code reads a `u64` and refuses it as malformed. The two really differ there; the fixed table goes up to the largest `u64` and no further. To settle it, give the specification that bound and add the case.
- Malformed text. The specification begins with an account that has been read, and says nothing about a missing or misspelled field; the loader's own tests cover that.

## When a comparison fails

1. Take one differing row, and reduce it to the smallest input that still differs.
2. Decide which side is wrong for that case, as the skill's opening says, and change that side.
3. Add the case to the fixed table if it was found by a random run.
4. Run the check again, the deliberate changes included.

Never copy the code's output into the specification to make the two agree.

## A specification in prose

A rule in a document cannot run, so a table of cases with their expected results takes its place.
Write that table from the document and not from the code: results copied from the code agree with it by construction.

1. Go through the document sentence by sentence, and write at least one case for each rule, with the sentence beside it.
2. Add the values on both sides of every boundary, and one case for every refusal.
3. Where the document gives no answer, ask whoever owns it and have the answer written into the document. Do not fill the gap with what the code does.
4. Let someone who has not read the code write or check the results, where that is possible.
5. Keep the table as a file beside the document, and have a test run the code on every row.
6. Change one expected result on purpose, and see the test fail.

For the account above, `cases.tsv` holds the input, the amount, the expected result and the sentence, separated by tabs:

```text
status=active balance=100 limit=100	100	ok 0	"may withdraw up to the limit"
status=active balance=200 limit=100	101	over-limit	"not more than the limit"
status=frozen balance=100 limit=100	1	frozen	"a frozen account pays nothing out"
status=active balance=100 limit=501	1	limit-too-high	"no limit is higher than 500"
```

`compare.rs` serves this table too:

```sh
rustc --edition 2021 -o compare compare.rs
cut -f1-3 cases.tsv > expected
cut -f1,2 cases.tsv | ./compare > actual
diff -u expected actual
```

Random cases still help where the document states something that holds for every input, such as "a withdrawal never exceeds the limit": test that sentence as a property.
When the table grows long, or its rules begin to depend on each other, write the rules as Lean functions and use the recipe above.
`bdd-gherkin-formulation` covers writing such cases as scenarios that stakeholders read.

## A larger example to copy from

The public repository [ModernRelay/omnigraph](https://github.com/ModernRelay/omnigraph/tree/68b7e7e8/verification/lean) compares its access policies in this way, at commit 68b7e7e8.
`verification/lean/check.sh` runs everything:

| File | What it does |
|---|---|
| `DecisionTable.lean` and `crates/omnigraph-policy/examples/decision_table.rs` | Print the same fixed table from the specification and from the real policy engine, for `diff` |
| `Generate.lean` | Writes random policies in the program's own file format, with the seed at the head and invalid ones mixed in; the Rust side sends them through its real loaders |
| `OperationTable.lean` | Prints what the running server must answer, compared with what its tests observed |
| `Mutations.lean` | Changes the specification in one place at a time and fails if the table stays the same |
