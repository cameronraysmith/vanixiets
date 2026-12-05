# The head of `sandbox-setup` alone (sandbox-setup.nix places it before the
# profile `case`), so `claude-sandbox-setup` stays as it was.

# Puts $H/.nix-profile/bin and the default Nix profile on the last PATH= line
# of the file named, which an Antigravity environment reads for every agent
# command, and changes no other line. They go directly after a leading
# /opt/antigravity/bin, whose gh launcher supplies the platform's GitHub
# credentials and so must stay first, and first otherwise; an earlier copy of
# either directory elsewhere in the value moves to that place.
update_etc_environment() {
  local file=$1 line n value quote='' rest entry kept='' new tmp
  local home_bin=$H/.nix-profile/bin default_bin=/nix/var/nix/profiles/default/bin
  local platform_bin=/opt/antigravity/bin
  [ -f "$file" ] || { echo "sandbox-setup: no $file"; return; }
  line=$(awk '/^PATH=/ { n = NR; l = $0 } END { if (n) print n ":" l }' "$file")
  [ -n "$line" ] || { echo "sandbox-setup: no PATH= line in $file"; return; }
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
  tmp=$(mktemp) || { echo "sandbox-setup: mktemp failed; $file unchanged"; return; }
  # sudo is the system's: a setuid binary cannot come from the store.
  if LINE="PATH=$quote$new$quote" awk -v n="$n" 'NR == n { print ENVIRON["LINE"]; next } { print }' "$file" >"$tmp" &&
    if [ -w "$file" ]; then tee "$file"; else sudo -n tee "$file"; fi <"$tmp" >/dev/null; then
    echo "sandbox-setup: PATH in $file now begins ${new%%"$default_bin"*}$default_bin"
  else
    echo "sandbox-setup: could not rewrite $file"
  fi
  rm -f "$tmp"
}

# An Antigravity environment sets no SANDBOX_PROFILE, and /opt/antigravity/bin
# is its mark.
profile=${SANDBOX_PROFILE:-}
if [ -z "$profile" ] && [ -d /opt/antigravity/bin ]; then
  profile=antigravity
fi
profile=${profile:-$(id -un)}
