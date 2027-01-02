# test-sign-in-refusals.sh <sign-in-refusals.sh>: a stand-in for journalctl
# prints lines as both servers write them, colors included.
set -euo pipefail
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
journalctl() {
  [ "$3" != broken ] || return 1
  [ "$5" = -1h ] || return 1
  cat "$work/$3"
}
export -f journalctl
export work

kanidm() { printf '0aa11bb2-1111-4222-8333-444455556666 %s     ┝━ %s\n' "$1" "$2"; }
rauthy() { printf '\033[2m2027-01-01T22:54:33Z\033[0m \033[32m%s\033[0m \033[2m%s\033[0m\033[2m:\033[0m %s\n' "$1" "$2" "$3"; }
{
  kanidm INFO '🔐 [info]: Handler::Password -> Result::Success | event_tag_id: 10'
  kanidm INFO 'ｉ [info]: Issuing Token session (read_write) 0aa1 for provision 0bb2 | event_tag_id: 10'
  kanidm INFO 'ｉ [info]: Auth result: Choose(passkey) | event_tag_id: 10'
  kanidm INFO 'ｉ [info]: Auth result: Continue(passkey) | event_tag_id: 10'
  kanidm INFO 'ｉ [info]: Auth result: Success | event_tag_id: 10'
  kanidm ERROR '🚨 [error]: Handler::Webauthn -> Result::Denied - webauthn error | event_tag_id: 9'
  kanidm INFO 'ｉ [info]: Auth result: Denied: webauthn error | event_tag_id: 10'
  kanidm INFO 'ｉ [info]: Auth result: Denied: Account is temporarily locked | event_tag_id: 10'
  kanidm ERROR '🚨 [error]: Auth result: CryptographyError | event_tag_id: 9'
  kanidm ERROR '🚨 [error]: Invalid identity: NotAuthenticated'
} >"$work/refuses-all"
{
  kanidm INFO 'ｉ [info]: Issuing Cookie session (privilege_capable) 0aa1 for ada 0bb2 | event_tag_id: 10'
  kanidm INFO 'ｉ [info]: Auth result: Denied: incorrect password | event_tag_id: 10'
} >"$work/lets-in"
{
  rauthy ERROR rauthy_api::users 'Webauthn Auth Finish error: ErrorResponse { error: Unauthorized }'
  rauthy ERROR rauthy_api::users 'Webauthn Auth Start error: ErrorResponse { error: Unauthorized }'
  rauthy WARN rauthy_api::oidc 'POST /authorize Error: ErrorResponse { error: NotFound }'
  rauthy INFO rauthy_data::entity::webauthn::authenticate_rk 'Webauthn Authentication successful user.id="0aa1"'
  rauthy INFO rauthy_middlewares::logging 'fd00::1 HTTP/1.1 POST /auth/v1/oidc/token'
} >"$work/passkeys"
: >"$work/silent"

run() { bash -euo pipefail "$script" "$@"; }
script=$1
run "$work/out" -1h a.test=kanidm:refuses-all b.test=kanidm:lets-in c.test=rauthy:passkeys d.test=rauthy:silent
diff - <(grep -v '^#' "$work/out") <<'X'
vanixiets_sign_in_last_hour{server="a.test",outcome="refused"} 3
vanixiets_sign_in_last_hour{server="a.test",outcome="worked"} 0
vanixiets_sign_in_last_hour{server="b.test",outcome="refused"} 1
vanixiets_sign_in_last_hour{server="b.test",outcome="worked"} 1
vanixiets_sign_in_last_hour{server="c.test",outcome="refused"} 3
vanixiets_sign_in_last_hour{server="c.test",outcome="worked"} 1
vanixiets_sign_in_last_hour{server="d.test",outcome="refused"} 0
vanixiets_sign_in_last_hour{server="d.test",outcome="worked"} 0
X

# An unreadable journal is no quiet one: the run fails and the former numbers,
# which HostProbeStale then reports as old, stay.
cp "$work/out" "$work/before"
if run "$work/out" -1h a.test=kanidm:broken; then
  echo "an unreadable journal was taken for an empty one" >&2
  exit 1
fi
cmp "$work/before" "$work/out"
