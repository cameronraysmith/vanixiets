# shellcheck shell=bash
# Runs rows/*.sh: each row runs a target under `env -i` against stubs that
# log every call, its arguments and RECORDED_VARS, and writes <row>.rec.
# The caller sets MODE (new: SH runs the script; make: MAKE_BIN runs the
# tree's Makefile; old: OLD_MAKEFILE), SRC, BASE, STUB_SH, WORK, OUT and
# SCOPES. The caller may also set ONLY and BWRAP (with BWRAP_SH and
# BWRAP_BASH). BWRAP runs each row in a root of the store, SRC, WORK and its
# fixtures. Scope linux needs that root; any needs neither. A stub mktemp makes its
# directories in the row's tmp/, whose remains each recording lists.

RECORDED_VARS='CI CONFIRM'

recorder_template() {
  cat <<'EOF'
#!@STUB_SH@
label='@LABEL@'
rules='@RULES@'
{
  printf '%s' "$label"
  for a in "$@"; do printf ' [%s]' "$a"; done
  for v in @RECORDED_VARS@; do
    eval "if [ -n \"\${$v+x}\" ]; then printf ' %s=%s' \"$v\" \"\$$v\"; fi"
  done
  printf '\n'
} >>'@LOG@'
status=0
if [ -f "$rules" ]; then
  while IFS='|' read -r glob st action; do
    # shellcheck disable=SC2254
    case "$*" in
      $glob)
        status=$st
        case "$action" in
          '') ;;
          @mktemp)
            template=${!#}
            name=${template##*/}
            name=${name%%.X*}
            mkdir -p '@DIR@/tmp'
            n=1
            while [ -e "@DIR@/tmp/$name.$n" ]; do n=$((n + 1)); done
            mkdir "@DIR@/tmp/$name.$n"
            printf '%s\n' "@DIR@/tmp/$name.$n"
            ;;
          *) printf '%b\n' "$action" ;;
        esac
        break
        ;;
    esac
  done <"$rules"
fi
exit "$status"
EOF
}

# The template keeps @LABEL@ and @RULES@ for recorder to fill in.
write_template() {
  local t
  t=$(recorder_template)
  t=${t//@STUB_SH@/$STUB_SH}
  t=${t//@RECORDED_VARS@/$RECORDED_VARS}
  t=${t//@LOG@/$rowdir/calls}
  t=${t//@DIR@/$rowdir}
  printf '%s\n' "$t" >"$rowdir/template"
}

# recorder PATH LABEL
recorder() {
  local t
  t=$(cat "$rowdir/template")
  t=${t//@LABEL@/$2}
  printf '%s\n' "${t//@RULES@/$rowdir/rules/${2//\//_}}" >"$1"
  chmod +x "$1"
}

row() {
  name=$1 target=$2 scope=$3
  rowdir=$WORK/$name
  rm -rf "$rowdir"
  mkdir -p "$rowdir/stubs" "$rowdir/rules" "$rowdir/home"
  : >"$rowdir/calls"
  write_template
  envs=() vars=() binds=()
}

# rule LABEL GLOB STATUS [ACTION]: a call of LABEL whose arguments match
# GLOB exits STATUS after ACTION, which is text to print, or @mktemp to make
# a directory in the row's tmp/ and print it. Unmatched calls exit 0; the
# first match wins.
rule() {
  printf '%s|%s|%s\n' "$2" "$3" "${4:-}" >>"$rowdir/rules/${1//\//_}"
}

# stub NAME [GLOB STATUS [ACTION]]: NAME is on PATH, with the rule if given.
stub() {
  [ -x "$rowdir/stubs/$1" ] || recorder "$rowdir/stubs/$1" "$1"
  if [ $# -gt 1 ]; then rule "$@"; fi
}

platform() {
  stub uname '-s' 0 "$1"
  stub uname '-m' 0 "$2"
}

setenv() { envs+=("$1"); }

# A make command-line variable; a direct run passes it in the environment,
# which is what make does with a command-line variable.
makevar() { vars+=("$1"); }

agekey() {
  mkdir -p "$rowdir/home/.config/sops/age"
  echo AGE-SECRET-KEY-TEST >"$rowdir/home/.config/sops/age/keys.txt"
}

fixture() {
  case "$1" in
    receipt)
      echo '{}' >"$rowdir/receipt.json"
      binds+=(--ro-bind "$rowdir/receipt.json" /nix/receipt.json)
      ;;
    installer)
      recorder "$rowdir/nix-installer" /nix/nix-installer
      binds+=(--ro-bind "$rowdir/nix-installer" /nix/nix-installer)
      ;;
    nixconf)
      echo 'experimental-features = nix-command flakes' >"$rowdir/nix.conf"
      binds+=(--ro-bind "$rowdir/nix.conf" /etc/nix/nix.conf)
      ;;
    customconf)
      echo 'trusted-users = root' >"$rowdir/nix.custom.conf"
      binds+=(--ro-bind "$rowdir/nix.custom.conf" /etc/nix/nix.custom.conf)
      ;;
    *)
      echo "harness: unknown fixture $1" >&2
      exit 2
      ;;
  esac
}

run() {
  case " $SCOPES " in *" $scope "*) ;; *) return 0 ;; esac
  if [ -n "${ONLY:-}" ] && [ "$ONLY" != "$name" ]; then return 0; fi
  local cmd status=0
  case "$MODE" in
    new) cmd=(env -i "HOME=$rowdir/home" "PATH=$rowdir/stubs:$BASE" ${envs[@]+"${envs[@]}"} ${vars[@]+"${vars[@]}"} "$SH" "$SRC/scripts/bootstrap/$target.sh") ;;
    make) cmd=(env -i "HOME=$rowdir/home" "PATH=$rowdir/stubs:$BASE" ${envs[@]+"${envs[@]}"} "$MAKE_BIN" -s --no-print-directory -C "$SRC" SHELL=/bin/sh "$target" ${vars[@]+"${vars[@]}"}) ;;
    old) cmd=(env -i "HOME=$rowdir/home" "PATH=$rowdir/stubs:$BASE" ${envs[@]+"${envs[@]}"} "$MAKE_BIN" -s --no-print-directory -C "$SRC" -f "$OLD_MAKEFILE" SHELL=/bin/sh "$target" ${vars[@]+"${vars[@]}"}) ;;
  esac
  if [ -n "${BWRAP:-}" ]; then
    cmd=("$BWRAP" --die-with-parent --ro-bind /nix/store /nix/store --bind "$WORK" "$WORK" --ro-bind "$SRC" "$SRC"
      --dev /dev --proc /proc --tmpfs /tmp --ro-bind "$BWRAP_SH" /bin/sh --ro-bind "$BWRAP_BASH" /bin/bash
      ${binds[@]+"${binds[@]}"} --chdir "$rowdir" -- "${cmd[@]}")
  fi
  (cd "$rowdir" && "${cmd[@]}") >"$rowdir/stdout" 2>"$rowdir/stderr" </dev/null || status=$?
  {
    echo "status $status"
    echo "--- calls"
    cat "$rowdir/calls"
    echo "--- stdout"
    cat "$rowdir/stdout"
    if [ -d "$rowdir/tmp" ]; then
      echo "--- tmp"
      ls -A "$rowdir/tmp"
    fi
    # scripts/bootstrap.sh pins nixpkgs, and raising the pin changes no caller.
  } | sed -e "s|$WORK|@WORK@|g" -e 's|\(\[github:NixOS/nixpkgs/\)[^]#]*#|\1@PIN@#|' >"$OUT/$name.rec"
}
