# sign-in-refusals <output file> <since> <name=kind:unit>...
# Counts in the journal of each sign-in server how many sign-ins on its page
# worked and how many sign-ins it refused since then, and writes both numbers as
# node_exporter series. Neither names, addresses nor lines leave the journal.
#
# Kanidm signs in a program as well, such as the one that provisions its
# accounts at each start, and calls that a token session. Only a cookie session
# comes from its page, so only that counts as one that worked. The instances of
# Rauthy allow passkeys alone.
output=$1 since=$2
shift 2
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

count() { { grep -E -- "$1" "$scratch/journal" || [ $? = 1 ]; } | { grep -cvE -- "$2" || [ $? = 1 ]; }; }

for server in "$@"; do
  name=${server%%=*} unit=${server#*:} kind=${server#*=}
  kind=${kind%%:*}
  case $kind in
  kanidm)
    # One line for each step of a sign-in. What does not go on was refused: a
    # wrong key, an account locked after one, an unknown name or a fault.
    refused='Auth result: ' goes_on='Auth result: (Choose|Continue|Success)'
    worked='Issuing Cookie session '
    ;;
  rauthy)
    refused='Webauthn Auth (Start|Finish) error|POST /authorize Error' goes_on='^$'
    worked='Webauthn Authentication successful'
    ;;
  *)
    echo "sign-in-refusals: $kind is no kind of sign-in server" >&2
    exit 2
    ;;
  esac
  # A journal that cannot be read fails the run and is not taken for an empty one.
  journalctl --quiet --unit "$unit" --since "$since" --output cat >"$scratch/colored"
  sed 's/\x1b\[[0-9;]*m//g' "$scratch/colored" >"$scratch/journal"
  echo "vanixiets_sign_in_last_hour{server=\"$name\",outcome=\"refused\"} $(count "$refused" "$goes_on")"
  echo "vanixiets_sign_in_last_hour{server=\"$name\",outcome=\"worked\"} $(count "$worked" '^$')"
done >"$scratch/series"

{
  echo '# HELP vanixiets_sign_in_last_hour Sign-ins on the page of a sign-in server within the last hour, by outcome.'
  echo '# TYPE vanixiets_sign_in_last_hour gauge'
  cat "$scratch/series"
} >"$output.tmp"
mv -f "$output.tmp" "$output"
