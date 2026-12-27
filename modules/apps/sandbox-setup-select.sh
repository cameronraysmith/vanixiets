# The head of `sandbox-setup` alone (sandbox-setup.nix places it before the
# profile `case`), so `claude-sandbox-setup` stays as it was.

# The order every rewritten PATH value takes:
# 1. the platform's directory, when the value begins with it (its gh launcher
#    supplies the platform's GitHub credentials);
# 2. $H/.nix-profile/bin;
# 3. the default Nix profile;
# 4. the rest of the value as it was, less any other copy of the two Nix
#    directories.

# Puts the two Nix directories in that order on the last PATH= line of one
# file, keeping its quoting and every other line. A file that does not exist
# is skipped, and none is ever created; a file without a PATH= line is a
# shape this does not know, so it is left alone and reported as a failure.
put_profiles_on_path() {
  local file=$1 line n value quote='' rest entry kept='' new tmp
  local home_bin=$H/.nix-profile/bin default_bin=/nix/var/nix/profiles/default/bin
  local platform_bin=/opt/antigravity/bin
  [ -e "$file" ] || { echo "sandbox-setup: no $file; skipped"; return 0; }
  line=$(awk '/^PATH=/ { n = NR; l = $0 } END { if (n) print n ":" l }' "$file")
  [ -n "$line" ] || { echo "sandbox-setup: $file has no PATH= line, a shape not recognised; unchanged"; return 1; }
  n=${line%%:*}
  value=${line#*:PATH=}
  case $value in
    \"*\") quote='"' ;;
    \'*\') quote="'" ;;
  esac
  if [ -n "$quote" ]; then
    value=${value#"$quote"}
    value=${value%"$quote"}
  fi
  rest=$value:
  while [ -n "$rest" ]; do
    entry=${rest%%:*}
    rest=${rest#*:}
    case $entry in
      "$home_bin" | "$default_bin") ;;
      *) kept=$kept:$entry ;;
    esac
  done
  kept=${kept#:}
  case $kept in
    "$platform_bin" | "$platform_bin":*) new=$platform_bin:$home_bin:$default_bin${kept#"$platform_bin"} ;;
    *) new=$home_bin:$default_bin${kept:+:$kept} ;;
  esac
  if [ "$new" = "$value" ]; then
    echo "sandbox-setup: PATH in $file already names the Nix profiles in place"
    return
  fi
  tmp=$(mktemp) || { echo "sandbox-setup: mktemp failed; $file unchanged"; return 1; }
  # sudo is the system's: a setuid binary cannot come from the store.
  if LINE="PATH=$quote$new$quote" awk -v n="$n" 'NR == n { print ENVIRON["LINE"]; next } { print }' "$file" >"$tmp" &&
    if [ -w "$file" ]; then tee "$file"; else sudo -n tee "$file"; fi <"$tmp" >/dev/null; then
    echo "sandbox-setup: PATH in $file now begins ${new%%"$default_bin"*}$default_bin"
    rm -f "$tmp"
  else
    echo "sandbox-setup: could not rewrite $file"
    rm -f "$tmp"
    return 1
  fi
}

# Each file the platform takes PATH from, in turn; one file's failure does not
# stop the others, and the status says whether any failed.
put_profiles_on_paths() {
  local file status=0
  for file in "$@"; do
    put_profiles_on_path "$file" || status=1
  done
  return "$status"
}

# After an activation whose result is $1, composes AGENTS.md and CLAUDE.md in
# the checkout holding directory $2 with the activated home's composer. Then
# appends one line to setup.log: the composer's status and seconds and
# AGENTS.md's bytes against its budget $3, or why the composer did not run.
# Returns 0 whatever the composer did.
#
# It runs as the account that runs the install step. On Antigravity that is
# antigravity, which owns the checkout, so git accepts the checkout and the
# dev shell's hook can replace the files. An install step that runs as root
# would have to drop to the checkout's owner here.
compose_repository_context() {
  local clone name compile t rc size=none
  not_composed() { echo "$(date -u +%FT%TZ) repository-context=skipped reason=$1" >>"$L/setup.log"; }
  case $1 in
    0 | current) ;;
    *) not_composed "no successful activation (activate=$1)"; return 0 ;;
  esac
  if ! clone=$(git -C "$2" rev-parse --show-toplevel 2>&1); then
    not_composed "no checkout git accepts at $2 (${clone%%$'\n'*})"
    return 0
  fi
  name=$(awk '/^name:/ { print $2; exit }' "$clone/apm.yml" 2>/dev/null)
  if [ "$name" != vanixiets ]; then
    not_composed "another repository at $clone (apm.yml name: ${name:-none})"
    return 0
  fi
  # By store path: the composer records the path it ran as, and the dev
  # shell's hook composes again unless that is its own composer's store path.
  compile=$(readlink -f "$H/.nix-profile/bin/apm-context-compile")
  t=$(date +%s)
  (cd "$clone" && USER=$U HOME=$H timeout -k 5 30 "$compile" --auto --if-stale) </dev/null >>"$L/run.log" 2>&1
  rc=$?
  t=$(($(date +%s) - t))
  [ ! -e "$clone/AGENTS.md" ] || size=$(wc -c <"$clone/AGENTS.md")
  echo "$(date -u +%FT%TZ) repository-context=$rc/${t}s agents-md=$size/$3 clone=$clone" >>"$L/setup.log"
  return 0
}

# An Antigravity environment sets no SANDBOX_PROFILE, and /opt/antigravity/bin
# is its mark.
profile=${SANDBOX_PROFILE:-}
if [ -z "$profile" ] && [ -d /opt/antigravity/bin ]; then
  profile=antigravity
fi
profile=${profile:-$(id -un)}
