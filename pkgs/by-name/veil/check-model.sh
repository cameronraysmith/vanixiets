# Usage: check-model.sh <model.lean> [<runs.lean> [<partner>]], with `veil` on
# PATH; `checkModel` in package.nix says what the last two are.
#
# Every #model_check and #temporal_check must state in the two lines above it
# what it finds (README.md). Then Lean must accept the file and print one line
# alone, that of a command added at its end: a Lean that did not run, or stopped
# early, prints none, and a warning is a line more. Both guards let a warning
# through: that of a pass compares every message, the other only errors.
set -euo pipefail

model=$1
runs=${2:-}
partner=${3:-}
work=$(mktemp -d)

if [ -n "$runs" ]; then
  module=$(awk '$1 == "veil" && $2 == "module" { print $3 }' "$model")
  if [ "$(wc -w <<<"$module")" -ne 1 ]; then
    echo "FAIL: the steps need one line that starts with \`veil module\`" >&2
    exit 1
  fi

  # Two checks on the same steps must search the same model. Veil refuses a
  # step or a promise after #gen_spec, but not a second module with others.
  # So the comments go out as Lean reads them, and only runs may be left.
  awk '
    {
      rest = $0
      while (rest != "")
        if (depth == 0) {
          if (!match(rest, /--|\/-/)) {
            code = code rest
            break
          }
          code = code substr(rest, 1, RSTART - 1)
          if (substr(rest, RSTART, 2) == "--") break
          code = code " "
          rest = substr(rest, RSTART + (substr(rest, RSTART + 2, 1) ~ /[-!]/ ? 3 : 2))
          depth = 1
        } else if (match(rest, /\/-|-\//)) {
          depth += substr(rest, RSTART, 1) == "/" ? 1 : -1
          rest = substr(rest, RSTART + 2)
        } else
          break
      code = code " "
    }
    END {
      guard = "#guard_msgs (\\(error, substring := true\\) )?in"
      braces = " *[{][^{}\"«»]*[}]"
      run = "#(model_check|temporal_check \\[[^]]+\\]) interpreted" braces braces
      option = "( *\\([A-Za-z]+ := [^(){}\"«»]*\\))*"
      while (match(code, "^ *" guard " +" run option " +"))
        code = substr(code, RLENGTH + 1)
      sub(/^ +/, "", code)
      if (code != "" || depth != 0) {
        print "FAIL: a list may hold only runs, what they must find, and comments, but not: " substr(code, 1, 80) > "/dev/stderr"
        exit 1
      }
    }
  ' "$runs"

  joined=$work/$(basename "$model")
  { cat "$model" && echo && cat "$runs" && printf '\nend %s\n' "$module"; } >"$joined"
  model=$joined
fi

awk -v partner="$partner" '
  BEGIN {
    pass_guard = "#guard_msgs in"
    fault_guard = "#guard_msgs (error, substring := true) in"
  }
  function refuse(message, at) {
    print FILENAME ":" (at ? at : FNR) ": " message > "/dev/stderr"
    failed = 1
  }
  # Reads a run that ends here, because it may take several lines. Lean refuses
  # a run without the setting, so one mention with the right value is enough.
  function read_idle(value) {
    if (run_text == "") return
    value = run_text ~ /^#temporal/ ? "true" : "false"
    if (gsub(/withIdle/, "&", run_text) != 1 || run_text !~ ("withIdle := " value " *[,}]"))
      wrong_idle[run_at] = value
    run_text = ""
  }
  {
    text = $0
    sub(/^[ \t]+/, "", text)
    line = text
    run = text ~ /^#(model|temporal)_check([^A-Za-z_]|$)/

    if (run || text ~ /^($|#|\/-)/)
      read_idle()
    if (run) {
      run_text = text
      run_at = FNR
    } else if (run_text != "")
      run_text = run_text " " text
    if (text ~ /^#temporal_check/ || text ~ /withIdle|action Idles/)
      needs_idle = 1
    if (depth == 0 && $0 == "action Idles {")
      idle_line = 1
    else if (idle_line == 1 && $0 == "  require withIdle = true")
      idle_line = 2
    else {
      if (idle_line == 2 && $0 == "}") idles = 1
      idle_line = 0
    }

    rest = text
    while (match(rest, /#[A-Za-z_]+/)) {
      command = substr(rest, RSTART, RLENGTH)
      rest = substr(rest, RSTART + RLENGTH)
      # The bracket is for #v[...], a literal and no command.
      if (!(command == "#v" && rest ~ /^\[/) && command !~ /^#(gen_state|gen_spec|guard_msgs|model_check|temporal_check)$/)
        refuse("a model file may not hold the command " command)
    }
    rest = text
    gsub(/set_option (synthInstance\.)?max(Heartbeats|RecDepth|Size) [0-9]/, "", rest)
    if (gsub(/set_option veil\.deferVCGeneration true/, "", rest))
      deferred = 1
    if (rest ~ /set_option/)
      refuse("a model file may set only the limits maxHeartbeats, maxRecDepth and maxSize, and veil.deferVCGeneration true")
    if (text ~ /(^|[^A-Za-z0-9_])assert([^A-Za-z0-9_]|$)/)
      asserted = FNR
    if (match(text, /state_constraint|fingerprintType|StateFingerprint|CanonicalFieldWrapper/) || (text !~ /deriving/ && match(text, /Hashable/)))
      refuse("this can hide or merge states, and the run would not say so: " substr(text, RSTART, RLENGTH))
    if (run && text ~ /^#temporal/ && text !~ /^#temporal_check \[[^]]+\]/)
      refuse("this run does not name its promise, as in #temporal_check [Name]")

    if (guard != "" && !run)
      refuse("#guard_msgs without a run in the next line")

    bound = ""
    rest = text
    if (run && match(text, /\(maxDepth := [1-9][0-9]*\)/)) {
      bound = substr(text, RSTART + 13, RLENGTH - 14)
      rest = substr(text, 1, RSTART - 1) substr(text, RSTART + RLENGTH)
    }
    if (rest ~ /(^|[^A-Za-z0-9_])maxDepth([^A-Za-z0-9_]|$)/ || rest ~ /\(config[ \t]*:=/)
      refuse("a depth bound is written in the first line of its run, as (maxDepth := N) with N above 0")

    if (run) {
      runs++
      stated = ""
      if (match(expected, / -- to depth [0-9]+$/)) {
        stated = substr(expected, RSTART + 13)
        expected = substr(expected, 1, RSTART - 1)
      }
      wanted = pass_guard
      if (expected ~ /^\/-- error: ❌ Violation: (deadlock|[a-z_]+ \(violates: [^()]+\)) -\/$/) {
        faults++
        wanted = fault_guard
      } else if (text ~ /^#model/ && expected ~ /^\/-- info: ✅ No violation \(explored [0-9]+ states\) -\/$/)
        counts++
      else if (text ~ /^#temporal/ && expected ~ /^\/-- info: ✅ No liveness violation \(checked [1-9][0-9]* properties, explored [0-9]+ product states\) -\/$/)
        counts++
      else
        refuse("this run states neither a violation with its name nor a pass with its number: " expected)
      if (guard != wanted)
        refuse("the line above this run is not: " wanted)
      if (stated != bound)
        refuse("this run has the depth bound \"" bound "\", and the line that says what it finds has \"" stated "\"")
      if (depth != 0)
        refuse("this run stands in a comment, or a line comment or string above it holds /-")
    }

    guard = ""
    if (text ~ /#guard_msgs/) {
      if (text == pass_guard || text == fault_guard)
        guard = text
      else
        refuse("the only lines with #guard_msgs are: " pass_guard ", and: " fault_guard)
    }

    # Lean reads /--/ as an opened comment, so the opening goes out whole.
    depth += gsub(/\/-[-!]?/, " ", text)
    depth -= gsub(/-\//, " ", text)
    if (depth < 0) {
      refuse("-/ closes no comment here")
      depth = 0
    }
    expected = previous
    previous = line
  }
  END {
    read_idle()
    if (needs_idle && !idles)
      refuse("a model with a #temporal_check needs the step that changes nothing, in these three lines: action Idles {, then   require withIdle = true, then }")
    if (needs_idle)
      for (at in wrong_idle)
        refuse("this run must have withIdle := " wrong_idle[at] ", once", at)
    if (!counts) refuse("no run expects a number of states")
    if (!faults && partner == "") refuse("no run expects a violation")
    if (deferred && asserted)
      refuse("veil.deferVCGeneration leaves out the warning that an assert can fail, and line " asserted " has one")
    if (failed) exit 1
    printf "%d runs, of which %d must find a violation and %d a number of states\n", runs, faults, counts
    if (partner != "") printf "that a run on these steps can fail is shown by %s, not here\n", partner
  }
' "$model"

copy=$work/read-$(basename "$model")
last='"Lean read the file to its end"'
{
  cat "$model"
  printf '\n#check %s\n' "$last"
} >"$copy"

status=0
output=$(veil "$copy" 2>&1) || status=$?
if [ "$status" -ne 0 ] || [ "$output" != "$last : String" ]; then
  printf '%s\n' "$output" >&2
  echo "FAIL: exit status $status; a run found something else than the line above it says, Lean had something else to say, or it did not reach the end of the file" >&2
  exit 1
fi
echo "every run found what it must"
