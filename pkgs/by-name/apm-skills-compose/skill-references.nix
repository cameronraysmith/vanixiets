# skill-references MODE NAMES EXCEPTIONS TREE DIR...: the names by which the
# first-party skills refer to other skills. NAMES holds every composed skill's
# name, one per line; the DIRs are relative to TREE, and all other paths
# absolute. Prints every error as `<path under TREE>:<line>: ...`, then exits 1
# if there was one.
#
# needs, run in the build of apm-skills-compose: a skill that cannot be followed
# without another skill's text lists it in its SKILL.md under `## Needs`, one
# "- `skill-name`: reason" per line. Each name must be in NAMES and not be the
# skill itself, and the needs must form no circle. The DIRs are skill
# directories; a remote skill can be needed, its own needs are not read.
# EXCEPTIONS is /dev/null.
#
# The mode prose is run by checks.x86_64-linux.skill-references, so that an
# unfinished rename blocks a merge and not a home activation. In every Markdown
# file under the DIRs, a name in backticks must be in NAMES when it either
# starts with a prefix only skills carry (skillPrefixes) or is hyphenated and
# stands directly before or after the word "skill". EXCEPTIONS lists the names
# allowed to dangle, one "name: reason" per line; an entry that excuses nothing
# is an error.
#
# Neither mode reads fenced code blocks, which hold examples.
#
# Not caught in prose:
#   - a name in a fenced block;
#   - a name without backticks;
#   - a name with neither a prefix nor the word "skill" beside it on the same
#     line, which covers most names starting with jj-, git-, nix-, session- or
#     openspec-, prefixes that commands and packages carry too;
#   - a one-word name;
#   - a name that is only part of a path;
#   - a reference to a section or file that the named skill no longer has.
#
# The build runs the cases below, so a program that fails them is never used.
{
  lib,
  runCommandLocal,
  runtimeShell,
  writeText,
}:
let
  skillPrefixes = [
    "bdd"
    "event-modeling"
    "issues-beads"
    "meta"
    "preferences"
  ];

  program = writeText "skill-references.awk" ''
    function fail(where, message) {
      print "skill-references: " where ": " message > "/dev/stderr"
      failed = 1
    }

    # Depth-first; path holds the needs followed so far as " a -> b -> ".
    function visit(name, path,    i, next_name) {
      state[name] = "open"
      path = path name " -> "
      for (i = 1; i <= needs[name]; i++) {
        next_name = need[name, i]
        if (state[next_name] == "open")
          fail(need_at[name, i], "the needs form a circle: " \
            substr(path, index(path, " " next_name " -> ") + 1) next_name)
        else if (state[next_name] == "")
          visit(next_name, path)
      }
      state[name] = "done"
    }

    phase == "names" { is_skill[$0] = 1; next }
    phase == "exceptions" {
      colon = index($0, ": ")
      excused[substr($0, 1, colon - 1)] = substr($0, colon + 2)
      next
    }

    FNR == 1 {
      fence = ""
      in_needs = 0
      path = substr(FILENAME, length(tree) + 2)
      self = path
      sub(/\/SKILL\.md$/, "", self)
      sub(/.*\//, "", self)
    }
    { at = path ":" FNR }

    # A run of backticks opens a fence only when no other backtick follows it.
    match($0, /^ *(````*|~~~~*)/) {
      marker = substr($0, 1, RLENGTH)
      gsub(/ /, "", marker)
      info = substr($0, RLENGTH + 1)
      if (fence == "" && !(marker ~ /`/ && info ~ /`/)) {
        fence = marker
        next
      }
      if (fence != "" && index(marker, fence) == 1 && info ~ /^ *$/) {
        fence = ""
        next
      }
    }
    fence != "" { next }

    mode == "needs" && /^#/ {
      if (/^##? /)
        in_needs = ($0 == "## Needs")
      if (!in_needs && tolower($0) ~ /^#+ *needs[ :]*$/)
        fail(at, "write the heading as \"## Needs\", not \"" $0 "\"")
      if (in_needs && $0 == "## Needs")
        next
    }

    in_needs && !/^ *$/ {
      if (!match($0, /^- `[^`]+`/)) {
        fail(at, "under \"## Needs\" every line is \"- `skill-name`: reason\", not \"" $0 "\"")
        next
      }
      name = substr($0, 4, RLENGTH - 4)
      if (substr($0, RLENGTH + 1) !~ /^: *[^ ]/)
        fail(at, "the need `" name "` has no reason")
      if (name == self)
        fail(at, "the skill `" name "` needs itself")
      else if (!(name in is_skill))
        fail(at, "needs `" name "`, which is not a composed skill")
      else {
        if (!(self in needs))
          order[++ordered] = self
        need[self, ++needs[self]] = name
        need_at[self, needs[self]] = at
      }
      next
    }

    mode == "prose" {
      rest = $0
      gsub(/``+/, "`", rest)
      while (match(rest, /`[^`]+`/)) {
        before = substr(rest, 1, RSTART - 1)
        quoted = substr(rest, RSTART + 1, RLENGTH - 2)
        rest = substr(rest, RSTART + RLENGTH)
        sub(/^\//, "", quoted)
        if (!match(quoted, /^[a-z0-9]+(-[a-z0-9]+)+/))
          continue
        name = substr(quoted, 1, RLENGTH)
        tail = substr(quoted, RLENGTH + 1)
        if (name in is_skill)
          continue
        if (!(name ~ /^(${lib.concatStringsSep "|" skillPrefixes})-/ && tail ~ /^([\/ ]|$)/) &&
            !(tail == "" && (rest ~ /^ skill([^a-z-]|$)/ || before ~ /(^|[^a-z-])[Ss]kill $/)))
          continue
        if (name in excused)
          excuses[name] = 1
        else
          fail(at, "names `" name "`, which is not a composed skill")
      }
    }

    END {
      for (i = 1; i <= ordered; i++)
        if (state[order[i]] == "")
          visit(order[i], " ")
      for (name in excused)
        if (!(name in excuses))
          fail("exceptions", "`" name "` (" excused[name] ") excuses no dangling name; remove it")
      exit failed
    }
  '';
in
runCommandLocal "skill-references"
  {
    meta.mainProgram = "skill-references";
    script = ''
      #!${runtimeShell}
      set -euo pipefail
      mode=$1 names=$2 exceptions=$3 tree=$4
      shift 4
      cd "$tree"
      if [ "$mode" = needs ]; then
        files=("''${@/%//SKILL.md}")
      else
        mapfile -d "" -t files < <(find "$@" -type f -name '*.md' -print0 | LC_ALL=C sort -z)
      fi
      LC_ALL=C awk -v mode="$mode" -v tree="$tree" -f ${program} phase=names "$names" \
        phase=exceptions "$exceptions" phase=text "''${files[@]/#/$tree/}"
    '';
    passAsFile = [ "script" ];
  }
  ''
    mkdir -p "$out/bin"
    install -m 755 "$scriptPath" "$out/bin/skill-references"

    printf '%s\n' one two three far > names

    # Each case starts from this tree, which passes in both modes: `far` is
    # remote, so its dangling name is not read.
    reset() {
      rm -rf tree
      mkdir -p tree/{one,two,three,far}
      printf '%s\n' '# One' '`preferences-gone`, `bdd-*`, `jj-tool` and `/two`.' > tree/one/SKILL.md
      printf '%s\n' '# Two' '```markdown' '## Needs' '- `nowhere`: an example' \
        'The `my-thing` skill and `preferences-mine`.' '```' '## End' > tree/two/SKILL.md
      printf '%s\n' '# Three' '## Needs' "" '- `far`: a remote skill' "" '## Next' '- free text' > tree/three/SKILL.md
      printf '%s\n' '`preferences-far-away`' > tree/far/SKILL.md
      echo 'preferences-gone: a retired skill' > exceptions
    }
    needs() {
      printf '%s\n' '## Needs' "''${@:2}" > "tree/$1/SKILL.md"
    }
    # expect MODE LABEL LINE...: MODE prints exactly the LINEs, and fails if any.
    expect() {
      local mode=$1 label=$2 status=0 exceptions=/dev/null
      shift 2
      [ "$mode" = needs ] || exceptions=$PWD/exceptions
      "$out/bin/skill-references" "$mode" "$PWD/names" "$exceptions" "$PWD/tree" one three two 2> actual || status=$?
      printf '%s' "''${@/%/$'\n'}" | sed 's/^/skill-references: /' > expected
      if ! diff -u expected actual || [ "$status" != "$(($# > 0))" ]; then
        echo "skill-references: case '$label' failed (exit status $status)" >&2
        exit 1
      fi
    }

    reset
    expect needs "sound needs"
    expect prose "sound prose"

    reset
    needs two '- `nowhere`: why'
    expect needs "a missing need" 'two/SKILL.md:2: needs `nowhere`, which is not a composed skill'

    reset
    needs two '- `two`: why'
    expect needs "a skill that needs itself" 'two/SKILL.md:2: the skill `two` needs itself'

    reset
    needs one '- `two`: why'
    needs two '- `three`: why'
    needs three '- `one`: why'
    expect needs "a circle of three" 'three/SKILL.md:2: the needs form a circle: one -> two -> three -> one'

    reset
    needs two '- `far`' '- `three`: '
    expect needs "a missing reason" \
      'two/SKILL.md:2: the need `far` has no reason' \
      'two/SKILL.md:3: the need `three` has no reason'

    reset
    needs two '* `far`: why'
    printf '%s\n' '### Needs' '- `far`: why' > tree/three/SKILL.md
    expect needs "a malformed section" \
      'three/SKILL.md:1: write the heading as "## Needs", not "### Needs"' \
      'two/SKILL.md:2: under "## Needs" every line is "- `skill-name`: reason", not "* `far`: why"'

    reset
    mkdir tree/two/references
    printf '%s\n' '```sh``` opens no fence; see `two` and `meta-lost/references/a.md`.' \
      '~~~' 'The `my-thing` skill.' '```' '~~~' \
      'The `old-name` skill, the skill `older-name`.' > tree/two/references/a.md
    expect prose "dangling names around a fence" \
      'two/references/a.md:1: names `meta-lost`, which is not a composed skill' \
      'two/references/a.md:6: names `old-name`, which is not a composed skill' \
      'two/references/a.md:6: names `older-name`, which is not a composed skill'

    reset
    echo '# One' > tree/one/SKILL.md
    expect prose "a stale exception" 'exceptions: `preferences-gone` (a retired skill) excuses no dangling name; remove it'
  ''
