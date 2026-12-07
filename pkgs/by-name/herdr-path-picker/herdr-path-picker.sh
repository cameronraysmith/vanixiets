# Usage: herdr-path-picker relative
#        herdr-path-picker absolute [root]
#
# Runs as a herdr popup command: lists files and directories under the
# focused pane's directory (or root), lets fzf pick one or more, types them at
# the focused pane's cursor with no newline, and copies the same text to the
# clipboard. A shell in the foreground gets each path quoted for a POSIX shell
# or fish; any other program, an agent prompt included, gets bare paths.
#
# Filenames are untrusted input: a path holding any control character is
# refused, since a carriage return would submit the pane's line or prompt, and
# a relative path starting with `-` or `~` is sent as `./-x` or `./~x`, so it
# is read as neither an option nor a home directory.
#
# The foreground test compares the pane's foreground process group with its
# shell's pid, so a pane whose root process is the program itself, with no
# shell under it, counts as a shell and gets unusual names quoted.

usage() {
  echo "usage: herdr-path-picker relative | herdr-path-picker absolute [root]" >&2
  exit 2
}

pause_on_error() {
  printf 'herdr-path-picker: %s\npress any key to close\n' "$1" >&2
  read -rsn1 || true
  exit 1
}

case "${1:-}" in
  relative)
    [ $# -eq 1 ] || usage
    fd_args=(--strip-cwd-prefix=always)
    ;;
  absolute)
    [ $# -le 2 ] || usage
    root="${2:-.}"
    [ -d "$root" ] || pause_on_error "not a directory: $root"
    fd_args=(--absolute-path . "$root")
    ;;
  *) usage ;;
esac

pane="${HERDR_ACTIVE_PANE_ID:?run from a herdr keybinding of type popup}"
herdr="${HERDR_BIN_PATH:?run from a herdr keybinding of type popup}"

process_info="$("$herdr" pane process-info --pane "$pane")"
shell_in_foreground="$(jq -r '.result.process_info | .foreground_process_group_id == .shell_pid' <<<"$process_info")"

if [ "$shell_in_foreground" = true ]; then
  header="insert into the shell, quoted"
else
  header="insert as typed, unquoted"
fi

mapfile -d '' -t picked < <(
  fd --type f --type d --hidden --exclude .git --exclude .jj --print0 "${fd_args[@]}" |
    fzf --read0 --print0 --multi --scheme=path --layout=reverse \
      --header "$header; tab selects several" \
      --with-shell 'bash -c' \
      --preview 'if [ -d {} ]; then ls -A --color=always {}; else bat --color=always --style=numbers --line-range=:500 {}; fi'
)
[ "${#picked[@]}" -gt 0 ] || exit 0

quote_for_shell() {
  if [[ "$1" =~ ^[A-Za-z0-9_./+=:@%,-]+$ ]]; then
    printf '%s' "$1"
  else
    printf "'%s'" "${1//\'/\'\\\'\'}"
  fi
}

text=""
for path in "${picked[@]}"; do
  [[ "$path" != *[[:cntrl:]]* ]] || pause_on_error "refusing a path that contains a control character"
  case "$path" in
    [-~]*) path="./$path" ;;
  esac
  if [ "$shell_in_foreground" = true ]; then
    path="$(quote_for_shell "$path")"
  fi
  text="${text:+$text }$path"
done

"$herdr" pane send-text "$pane" "$text"

# The clipboard copy is best effort: the path is already in the pane.
case "$(uname -s)" in
  Darwin)
    printf '%s' "$text" | cb copy >/dev/null 2>&1 || true
    ;;
  Linux)
    # herdr forwards OSC 52 written to a pane's terminal to the attached
    # client, which may be on another host; the popup's own terminal is not
    # that pane, so the sequence goes to the focused pane's shell terminal.
    shell_pid="$(jq -r '.result.process_info.shell_pid' <<<"$process_info")"
    if pane_tty="$(readlink "/proc/$shell_pid/fd/0")"; then
      printf '\033]52;c;%s\a' "$(printf '%s' "$text" | base64 -w0)" >"$pane_tty" 2>/dev/null || true
    fi
    ;;
esac
