# Usage: test-mutants.sh <check-model.sh> <Pending.lean>, with `veil` on PATH.
#
# Damages the model file in one place at a time and demands that
# check-model.sh refuses it for that reason.
set -euo pipefail

check=$1
model=$2

# mutant <name> <old line> <new line> <fixed string of the refusal>
mutant() {
  local name=$1 old=$2 new=$3 reason=$4 file
  file=$name.lean
  # From the last such line on, so that a line that recurs is changed once.
  OLD=$old NEW=$new awk '
    { line[NR] = $0; if ($0 == ENVIRON["OLD"]) at = NR }
    END {
      if (!at) exit 1
      for (i = 1; i <= NR; i++) print i == at ? ENVIRON["NEW"] : line[i]
    }
  ' "$model" >"$file" || { echo "FAIL: $name: the model has no line: $old" >&2; exit 1; }
  if bash "$check" "$file" >"$name.out" 2>&1; then
    echo "FAIL: $name was accepted" >&2
    exit 1
  fi
  grep -qF -- "$reason" "$name.out" || {
    cat "$name.out" >&2
    echo "FAIL: $name was refused, but not with: $reason" >&2
    exit 1
  }
  echo "$name refused"
}

planted='#model_check interpreted { proc := Fin 2 } { design := doneFirst, maxCrash := 2, withIdle := false }'
expected='/-- error: ❌ Violation: safety_failure (violates: DoneMeansSent) -/'
guard='#guard_msgs (error, substring := true) in'
passing='#model_check interpreted { proc := Fin 2 } { design := guarded, maxCrash := 2, withIdle := false }'
passes='/-- info: ✅ No violation (explored 144 states) -/'

mutant wrong-number "$passes" "${passes/144/145}" \
  'No violation (explored 144 states)'

mutant fault-not-found "$planted" "${planted/doneFirst/guarded}" \
  'No violation (explored 144 states)'

mutant pass-with-warning "$passing" "${passing/maxCrash := 2/maxCrash := (have spare := 0; 2)}" \
  'is not explicitly referenced'

mutant unguarded-run "$guard" '' \
  'the line above this run is not'

mutant guard-of-another-kind "$guard" '#guard_msgs (substring := true) in' \
  'the only lines with #guard_msgs are'

mutant dropped-last-run 'end Pending' "#guard_msgs (drop all) in $planted" \
  'the only lines with #guard_msgs are'

mutant pass-without-number "$passes" '/-- info: ✅ No violation -/' \
  'neither a violation with its name nor a pass with its number'

mutant temporal-pass-without-number \
  '/-- info: ✅ No liveness violation (checked 1 properties, explored 247 product states) -/' \
  '/-- info: ✅ No liveness violation (checked 1 properties -/' \
  'neither a violation with its name nor a pass with its number'

mutant unstated-depth "$passing" "$passing (maxDepth := 100)" \
  'this run has the depth bound "100", and the line that says what it finds has ""'

mutant wrong-depth \
  '/-- info: ✅ No violation (explored 25 states) -/ -- to depth 5' \
  '/-- info: ✅ No violation (explored 25 states) -/ -- to depth 6' \
  'this run has the depth bound "5", and the line that says what it finds has "6"'

mutant depth-in-second-line "$passing" "$passing"$'\n  (maxDepth := 100)' \
  'a depth bound is written in the first line of its run'

mutant depth-in-config "$passing" "$passing (config := { maxDepth := 100 })" \
  'a depth bound is written in the first line of its run'

mutant exit-before-run "$expected" $'#exit\n'"$expected" \
  'may not hold the command #exit'

mutant simulation "$expected" \
  '#simulate interpreted { proc := Fin 1 } { design := guarded, maxCrash := 0, withIdle := false }'$'\n'"$expected" \
  'may not hold the command #simulate'

mutant build-without-run "$expected" \
  '#mc_config Pending { proc := Fin 1 } { design := guarded, maxCrash := 0, withIdle := false }'$'\n'"$expected" \
  'may not hold the command #mc_config'

mutant command-before-bracket "$expected" $'#guard[1] == [1]\n'"$expected" \
  'may not hold the command #guard'

for option in warnHybridFields:false modelChecker.buildOnly:true modelChecker.irOnly:true; do
  mutant "option-${option%:*}" '#gen_state' "set_option veil.${option/:/ }"$'\n#gen_state' \
    'may set only the limits'
done

(
  OPTION='set_option veil.deferVCGeneration true' awk '
    /^veil module / { print ENVIRON["OPTION"] }
    { print }
  ' "$model" >deferred.lean
  model=deferred.lean

  mutant deferred-fault-still-found "$expected" "${expected/DoneMeansSent/AtMostOnce}" \
    '+ error: ❌ Violation: safety_failure (violates: DoneMeansSent)'

  mutant deferred-with-assert 'action Read (p : proc) {' $'action Read (p : proc) {\n  assert effects ≤ 100' \
    'veil.deferVCGeneration leaves out the warning that an assert can fail'
)

mutant state-constraint '#gen_spec' $'state_constraint [few] effects ≤ 100\n#gen_spec' \
  'can hide or merge states, and the run would not say so: state_constraint'

mutant other-fingerprint "$passing" "$passing (fingerprintType := UInt64)" \
  'can hide or merge states, and the run would not say so: fingerprintType'

mutant own-hash '#gen_state' $'instance : Hashable (Fin 1 → record) := ⟨fun _ => 0⟩\n#gen_state' \
  'can hide or merge states, and the run would not say so: Hashable'

mutant own-hash-in-second-line '#gen_state' \
  $'instance :\n    Hashable (Fin 1 → record) := ⟨fun _ => 0⟩\n#gen_state' \
  'can hide or merge states, and the run would not say so: Hashable'

mutant promise-never-checked '#gen_spec' '#gen_spec
temporal (only := verify) [NeverChecked] □ ⌜ effects > 5 ⌝
/-- info: ✅ No liveness violation (checked 3 properties, explored 16 product states) -/
#guard_msgs in
#temporal_check interpreted { proc := Fin 1 } { design := guarded, maxCrash := 0, withIdle := true }' \
  'this run does not name its promise'

mutant process-ended-before-run "$expected" $'run_cmd (IO.Process.exit 0 : IO Unit)\n'"$expected" \
  'it did not reach the end of the file'

mutant run-commented-out "$planted" "/- $planted -/" \
  '#guard_msgs without a run'

mutant opening-in-line-comment "$expected" $'-- /-\n'"$expected" \
  'this run stands in a comment, or a line comment or string above it holds /-'

mutant closing-in-line-comment "$expected" \
  $'-- -/\n/-\n'"$expected"$'\n'"$guard"$'\n'"$planted"$'\n-/\n'"$expected" \
  '-/ closes no comment here'

(
  awk '/^action Idles / { skip = 3 } skip-- <= 0 { print }' "$model" >no-idles.lean
  model=no-idles.lean
  mutant no-idle-step 'end Pending' 'end Pending' \
    'needs the step that changes nothing'
)

mutant idle-step-under-a-condition '  require withIdle = true' \
  '  require withIdle = true ∧ entry ≠ done' \
  'needs the step that changes nothing'

mutant idle-step-that-changes-a-field '  require withIdle = true' \
  $'  require withIdle = true\n  crashes := maxCrash' \
  'needs the step that changes nothing'

promise='#temporal_check [Finishes] interpreted { proc := Fin 2 } { design := guarded, maxCrash := 2, withIdle := true }'
mutant promise-without-idle-step "$promise" "${promise/true/false}" \
  'this run must have withIdle := true'

mutant deadlock-search-with-idle-step "$passing" "${passing/false/true}" \
  'this run must have withIdle := false'

awk '
  { line[NR] = $0 }
  /^\/-- error: / { fault[NR] = fault[NR + 1] = fault[NR + 2] = 1 }
  END { for (i = 1; i <= NR; i++) if (!(i in fault)) print line[i] }
' "$model" >passes.lean
(
  model=passes.lean
  mutant no-violation 'end Pending' 'end Pending' 'no run expects a violation'
)

printf 'module\n\npublic import Veil\n' >no-module.lean
if bash "$check" no-module.lean passes.lean >no-module.out 2>&1; then
  echo "FAIL: steps without a module were accepted" >&2
  exit 1
fi
grep -qF 'the steps need one line' no-module.out
echo "no-module refused"

awk '/^\/-! ## The runs/ { exit } { print }' "$model" >steps.lean
awk '/^\/-! ## The runs/ { on = 1 } /^end Pending/ { exit } on { print }' "$model" >runs.lean

# Each addition stands after the last run. The first two are what Veil accepts
# and what it refuses itself; the others try to hide a command from the check.
list_mutant() {
  { cat runs.lean && printf '%s\n' "$guard" "$2"; } >"$1.lean"
  if bash "$check" steps.lean "$1.lean" >"$1.out" 2>&1; then
    echo "FAIL: $1 was accepted" >&2
    exit 1
  fi
  grep -qF "but not: $3" "$1.out" || {
    cat "$1.out" >&2
    echo "FAIL: $1 was refused, but not for: $3" >&2
    exit 1
  }
  echo "$1 refused"
}

list_mutant list-with-second-module "$planted"$'\n\nend Pending\nveil module Other' 'end Pending veil module Other'
list_mutant list-with-step "$planted"$'\n\naction Sneaks {\n}' 'action Sneaks {'
list_mutant list-with-command-in-a-run "$planted end Pending" 'end Pending'
list_mutant list-with-command-between-comments "$planted"$'\n/- a -/ end Pending /- b -/' 'end Pending'
list_mutant list-with-command-after-line-comment "$planted"$'\n-- /-\nend Pending\n-- -/' 'end Pending'

mkdir idle
printf '#!%s\n' "$BASH" >idle/veil
chmod +x idle/veil
if PATH=$PWD/idle:$PATH bash "$check" "$model" >idle.out 2>&1; then
  echo "FAIL: a Lean that does nothing was accepted" >&2
  exit 1
fi
grep -qF 'it did not reach the end of the file' idle.out
echo "idle-lean refused"
