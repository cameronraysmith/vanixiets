#!/usr/bin/env bash
# shellcheck shell=bash
# Docs browser-evidence publisher invoked via `nix run .#publish-evidence`;
# see usage() for the interface. It turns the report nixbot already built
# into an inert bundle plus a receipt, in a local directory, the evidence
# bucket, or both. The report and its metadata are untrusted data: nothing
# from them is evaluated, executed or expanded by a shell, and a missing or
# rejected report never falls back to building one.
#
# Set by publish-evidence.nix: validator (this program's own copy of
# packages/docs/tests/report/validate-report.ts, never the report's).
# Test seams: PUBLISH_EVIDENCE_DEBUG (keep the tmpdir),
# PUBLISH_EVIDENCE_S3_ENDPOINT (the S3 API origin, optionally with a path
# prefix), PUBLISH_EVIDENCE_GITHUB_API_URL (the GitHub API origin). nix-store
# honours NIX_REMOTE, so a rehearsal realises reports
# against a chroot store.

set -euo pipefail

usage() {
  cat <<'EOF'
usage: publish-evidence event [--out <dir>] [--upload]
       publish-evidence main --rev <commit> [--out <dir>] [--upload]
       publish-evidence --help

Publish the docs browser report nixbot built for a build as an inert
evidence bundle and receipt, into a local directory, the evidence bucket,
or both.

Subcommands:
  event           nixbot event of kind build_finished or pull_request
                  (NIXBOT_EVENT_KIND; any other kind is an error): look up
                  the event's build through nixbot's build API, select the
                  checks.x86_64-linux.package-vanixiets-docs-test-e2e-report
                  attribute, realise its recorded output, validate it, and
                  publish run.json, playwright-report/completion.json, the
                  attachments its attempts reference (PNG screenshots, WebM
                  videos, error-context Markdown and trace ZIPs, each only
                  when its bytes are of that type), and receipt.json.
                  A report whose assertions failed is published with
                  passed=false. The aggregate build may have failed.
                  An event without a pull request publishes as main does.
                  A pull_request event may name a build nixbot reused for
                  the pull request's head (an identical tree): the build's
                  commit then differs from pullRequest.headRev, and the
                  comment says so.
                  With --upload, an event carrying a pull request first
                  probes tier ttl-90d, read-only, for this report:
                    present  unaffected: the identical report is already
                             published from main; nothing is uploaded and
                             no comment is posted, except that a comment
                             this program left on the pull request is
                             replaced once by a note that it is superseded
                    absent   affected: the report uploads to tier ttl-30d,
                             then one comment on the pull request tabulates
                             its failed attempts with links to their
                             screenshot, video, error context and trace (in
                             Playwright's hosted trace viewer), shows its
                             view screenshots under Rendered views (below),
                             and links its receipt
                  A failed build that stopped before producing the report
                  declines: its evaluation failed (an error and no
                  attributes), or the report attribute is failed or
                  dependency_failed. Nothing is published, and with
                  --upload a current comment of this program on the pull
                  request is replaced once by a note that the build, naming
                  its rev and the superseded evidence's, produced no report.
                  Any other absent report is evidence unavailable.
  main            default-branch push: resolve the newest nixbot build of
                  --rev through the build API or, when nixbot reused a
                  build of the same tree (none of --rev itself), the newest
                  non-cancelled build of --rev's tree, read from the GitHub
                  API, among the newest 200 builds; then publish as event
                  does without a pull request, to tier ttl-90d, without
                  probe or comment.

Flags:
  --out <dir>     publication directory; it must not exist, be empty, or
                  hold this report's identical publication.
  --upload        upload the bundle to the R2 bucket sciexp under
                  projects/vanixiets/browser-evidence/<tier>/v1/<obs>/,
                  receipt.json last and only where none exists, served at
                  https://evidence.vanixiets.net/vanixiets/browser-evidence/<tier>/v1/<obs>/
                  (the key without its projects/ segment).
                  <obs> hashes only the report's identity, its attribute
                  and store path, and the receipt holds nothing per build,
                  so every build carrying the same report targets the same
                  keys with a byte-identical receipt.
  --rev <commit>  main only, required: the 40-hex commit whose build to
                  publish.
  --help, -h      print this usage and exit 0
At least one of --out and --upload is required.

Pull request marker: the comment's state is recorded at
projects/vanixiets/browser-evidence/ttl-30d/pr/<pr>.json as
{"schemaVersion":1,"pr":N,"state":"current"|"superseded","obs","build","rev","head"},
where obs is the report's <obs>, rev is the build's commit and head the
pull request head it settled for (pullRequest.headRev, or rev when the
event names none); the two differ when nixbot reused a build of an
identical tree. obs is null only in a superseded marker written by a
build that produced no report. It is written current after each affected
comment and superseded after the superseding comment. Two builds of one
pull request finishing out of order race on it: the run that finishes
last wins.

Rendered views: when passing attempts of the report reference bundled
attachments named view-*.png (the fleet-topology spec's Chromium
screenshots), the affected comment adds a section "Rendered views" after
the failed attempts, one row per view name: the base revision's view of
the same name, or "unavailable: <reason>", beside the head's, both as
images. A view's name is its file name without the -<40 hex> hash
Playwright appends when it copies an attachment (a SHA-1 of the source
path, not of the image), so attachments/view-fleet-<sha1>.png is
view-fleet.png and base and head match by name whatever the hash.
The base revision is, in order: a base revision of nixbot's event
(its payload names none, only pullRequest.baseRef); the merge base of the
head (pullRequest.headRev, else the build's rev) with
pullRequest.baseRef, from the GitHub compare API, since the effect has no
checkout to run git in; else the newest of main's 5 newest commits whose
report ttl-90d holds. The base report is the one nixbot built for that
revision, found as main finds its build; its receipt and completion.json
are read from ttl-90d with the read-only credential. A report without
view-*.png gets no section and makes none of these requests.

Output:
  PUBLISH-EVIDENCE: published (report <obs>, passed=<bool>)
  PUBLISH-EVIDENCE: unchanged (report <obs>, passed=<bool>)
                  every destination already held this exact publication;
                  not printed for an unaffected run without --out
  PUBLISH-EVIDENCE: uploaded <url>     this run wrote the bucket's receipt
  PUBLISH-EVIDENCE: unaffected (report <obs> already published from main)
  PUBLISH-EVIDENCE: commented #<pr>    the pull request comment is current
  PUBLISH-EVIDENCE: superseded #<pr>   the comment now says it is superseded
  PUBLISH-EVIDENCE: no report (build <n>: <status>)
                  event: the failed build produced no report; <status> is
                  "evaluation failed", "failed" or "dependency_failed"

Exit status: 0 published, unchanged, unaffected or no report; 1 evidence
unavailable or rejected, a destination holding a different publication,
or a failed probe, upload, comment or marker update (a retry is
idempotent); 2 usage error.

Environment:
  NIXBOT_EVENT_KIND, NIXBOT_EVENT_JSON  event; set by nixbot
  NIXBOT_API_URL                        set by nixbot
  NIXBOT_API_TOKEN                      set by nixbot; pull request comment
  R2_EVIDENCE_ACCESS_KEY_ID, R2_EVIDENCE_SECRET_ACCESS_KEY,
  CLOUDFLARE_ACCOUNT_ID                 --upload: the parent R2 token, which
                                        only signs local 15-minute
                                        credentials: read-write on the
                                        run's own tier, and for a pull
                                        request read-only on ttl-90d
  PUBLISH_EVIDENCE_S3_ENDPOINT          optional, default
                                        https://<account>.r2.cloudflarestorage.com
  PUBLISH_EVIDENCE_DEBUG                optional
  PUBLISH_EVIDENCE_GITHUB_API_URL       optional, default https://api.github.com

Examples:
  nix run .#publish-evidence -- event --out ./evidence
  nix run .#publish-evidence -- main --rev <commit> --upload
EOF
}

usage_error() {
  echo "error: $*" >&2
  echo "(run publish-evidence --help for usage)" >&2
  exit 2
}

die() {
  echo "error: $*" >&2
  exit 1
}

mode="${1:-}"
case "$mode" in
  -h | --help)
    usage
    exit 0
    ;;
  event | main) ;;
  "") usage_error "missing subcommand" ;;
  *) usage_error "unknown subcommand '$mode'" ;;
esac
shift

# Only the flag sets the destination: a builder's or caller's exported
# `out` must not choose where evidence lands.
out=""
upload=false
main_rev=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    -h | --help)
      usage
      exit 0
      ;;
    --out)
      [[ $# -ge 2 ]] || usage_error "$1 requires a value"
      out="$2"
      shift 2
      ;;
    --upload)
      upload=true
      shift
      ;;
    --rev)
      [[ "$mode" == main ]] || usage_error "--rev is only valid for main"
      [[ $# -ge 2 ]] || usage_error "$1 requires a value"
      main_rev="$2"
      shift 2
      ;;
    *) usage_error "unexpected argument '$1'" ;;
  esac
done
if [[ "$mode" == main ]]; then
  [[ -n "$main_rev" ]] || usage_error "main requires --rev"
  [[ "$main_rev" =~ ^[0-9a-f]{40}$ ]] || usage_error "--rev must be a 40-hex commit, got '$main_rev'"
fi
[[ -n "$out" || "$upload" == true ]] || usage_error "one of --out or --upload is required"
: "${validator:?validator not set; publish-evidence.nix must interpolate validate-report.ts}"

# The x86_64-linux report is the CI evidence (W1); its provenance must name
# the same system and the default suite, so another platform's or a negative
# control's report cannot be published under this attribute.
readonly repo=cameronraysmith/vanixiets
readonly report_attr=checks.x86_64-linux.package-vanixiets-docs-test-e2e-report
readonly report_system=x86_64-linux
readonly report_config=playwright.config.ts
# The evidence bucket's layout, shared with the vanixiets-evidence Worker
# and the bucket lifecycle rules in modules/terranix/cloudflare.nix.
readonly bucket=sciexp
readonly key_root=projects/vanixiets/browser-evidence
# The Worker serves key projects/<path> at <evidence_host>/<path>. The host
# is dedicated to untrusted CI content: nothing on vanixiets.net carries
# authentication, sessions or cookies.
readonly evidence_host=https://evidence.vanixiets.net
readonly github_api="${PUBLISH_EVIDENCE_GITHUB_API_URL:-https://api.github.com}"
readonly comment_marker=vanixiets-browser-evidence

if [[ -n "$out" ]]; then
  out_parent="$(dirname -- "$out")"
  [[ -d "$out_parent" ]] || die "the parent of --out $out is not a directory"
fi

# --- upload credentials, checked before any request. The parent secret
# leaves the environment at once, so no child process inherits it; only the
# signing step below sees it.
if [[ "$upload" == true ]]; then
  for var in R2_EVIDENCE_ACCESS_KEY_ID R2_EVIDENCE_SECRET_ACCESS_KEY CLOUDFLARE_ACCOUNT_ID; do
    [[ -n "${!var:-}" ]] || die "$var is not set (required by --upload)"
  done
  [[ "$R2_EVIDENCE_ACCESS_KEY_ID" =~ ^[A-Za-z0-9]+$ ]] || die "malformed R2_EVIDENCE_ACCESS_KEY_ID"
  [[ "$CLOUDFLARE_ACCOUNT_ID" =~ ^[0-9a-f]{32}$ ]] || die "malformed CLOUDFLARE_ACCOUNT_ID"
  s3_endpoint="${PUBLISH_EVIDENCE_S3_ENDPOINT:-https://$CLOUDFLARE_ACCOUNT_ID.r2.cloudflarestorage.com}"
  s3_endpoint="${s3_endpoint%/}"
  [[ "$s3_endpoint" =~ ^https?://[A-Za-z0-9.:-]+(/[A-Za-z0-9._/-]*)?$ ]] ||
    die "malformed S3 endpoint $s3_endpoint"
  parent_secret="$R2_EVIDENCE_SECRET_ACCESS_KEY"
  unset R2_EVIDENCE_SECRET_ACCESS_KEY
fi

tmpdir=$(mktemp -d -t publish-evidence.XXXXXX)
stage=""
on_exit() {
  local rc=$?
  trap - EXIT
  [[ -z "$stage" ]] || rm -rf "$stage"
  if [[ -n "${PUBLISH_EVIDENCE_DEBUG:-}" ]]; then
    echo "[publish-evidence] DEBUG: tmpdir preserved at '$tmpdir'" >&2
  else
    rm -rf "$tmpdir"
  fi
  exit "$rc"
}
trap on_exit EXIT

unavailable() {
  die "evidence unavailable: $*"
}
rejected() {
  die "evidence rejected: $*"
}

# build_of <rev>: the nixbot build of <rev>, as JSON {number, status, key,
# label, identity}: the newest build of exactly <rev> or, when nixbot
# reused a build of the same tree (none of <rev> itself), the newest
# non-cancelled build of <rev>'s tree, read from the GitHub API, among the
# newest 200 builds. key is the build field naming <rev> (commit_sha or
# tree_hash), label its name in messages (rev or tree), identity its
# value. Evidence unavailable when there is none.
build_of() {
  local rev=$1 key=commit_sha label=rev identity=$1 tree_pages=4
  local builds_url builds_json selected commit_url tree page page_url page_json number status
  builds_url="$NIXBOT_API_URL/api/repos/github/$repo/builds?commit=$rev"
  builds_json="$(curl -fsS --retry 3 "$builds_url")" ||
    unavailable "cannot list nixbot builds of $rev from $builds_url"
  # The filter matches a commit prefix: keep exact commits, newest build.
  selected="$(jq -c --arg rev "$rev" '[.items[]? | select(.commit_sha == $rev)] | max_by(.number) // empty' <<<"$builds_json")" ||
    unavailable "nixbot builds of $rev response is not JSON"
  if [[ -z "$selected" ]]; then
    # nixbot builds a tree once: a push whose tree an earlier build built,
    # such as a merge-queue batch reusing its pull request's build, has no
    # build of its own commit. Select what nixbot reused, by its own rule:
    # the newest non-cancelled build of the same tree (FindReusableBuild).
    commit_url="$github_api/repos/$repo/commits/$rev"
    tree="$(curl -fsS --retry 3 -H 'Accept: application/vnd.github+json' "$commit_url" | jq -r '.commit.tree.sha // empty')" ||
      unavailable "cannot read the tree of $rev from $commit_url"
    [[ "$tree" =~ ^[0-9a-f]{40}$ ]] || unavailable "no tree for $rev from $commit_url"
    for ((page = 1; page <= tree_pages; page++)); do
      page_url="$NIXBOT_API_URL/api/repos/github/$repo/builds?page=$page"
      page_json="$(curl -fsS --retry 3 "$page_url")" ||
        unavailable "cannot list nixbot builds from $page_url"
      selected="$(jq -c --arg tree "$tree" '[.items[]? | select(.tree_hash == $tree and .status != "cancelled")] | max_by(.number) // empty' <<<"$page_json")" ||
        unavailable "nixbot builds page $page response is not JSON"
      [[ -z "$selected" && "$(jq -r '.has_next' <<<"$page_json")" == true ]] || break
    done
    [[ -n "$selected" ]] ||
      unavailable "nixbot has no build of $rev, nor of its tree $tree in the newest $tree_pages pages of builds"
    key=tree_hash label=tree identity="$tree"
  fi
  number="$(jq -r '.number | if type == "number" then tostring else "" end' <<<"$selected")"
  status="$(jq -r '.status | if type == "string" then . else "" end' <<<"$selected")"
  [[ "$number" =~ ^[0-9]+$ && "$status" =~ ^[a-z_]+$ ]] ||
    unavailable "malformed nixbot build of $rev: $selected"
  jq -nc --argjson number "$number" --arg status "$status" --arg key "$key" --arg label "$label" --arg identity "$identity" \
    '{number: $number, status: $status, key: $key, label: $label, identity: $identity}'
}

# obs_of <report>: the report's <obs>, which hashes only its attribute and
# store path, so every build carrying it, on any branch, maps to the same
# keys.
obs_of() {
  jq -nj --arg attribute "$report_attr" --arg outPath "$1" \
    '[$attribute, $outPath] | tojson' | sha256sum | cut -c1-32
}

# --- the build: from the event (data only, validated before use) or, for
# main, from nixbot's builds of --rev.

pr_number=""
pr_head=""
pr_base=""
if [[ "$mode" == event ]]; then
  # build_finished: any build, though the effect subscribes to failed ones
  # only; pull_request: a pull request's build settled green, fresh or
  # reused for its head. Both carry the build; a pull request's also its
  # head.
  case "${NIXBOT_EVENT_KIND:-}" in
    build_finished | pull_request) ;;
    *) die "expected a build_finished or pull_request event, got ${NIXBOT_EVENT_KIND:-none}" ;;
  esac
  for var in NIXBOT_API_URL NIXBOT_EVENT_JSON; do
    [[ -n "${!var:-}" ]] || die "$var is not set"
  done
  [[ "$NIXBOT_API_URL" =~ ^https?://[^[:space:]]+$ ]] || die "malformed NIXBOT_API_URL"
  event_field() {
    jq -r --arg key "$1" '.build[$key] | if type == "string" or type == "number" then tostring else "" end' \
      "$NIXBOT_EVENT_JSON"
  }
  build_number="$(event_field number)" || die "cannot read the build from $NIXBOT_EVENT_JSON"
  rev="$(event_field rev)" || die "cannot read the build from $NIXBOT_EVENT_JSON"
  build_status="$(event_field status)" || die "cannot read the build from $NIXBOT_EVENT_JSON"
  build_event_url="$(event_field url)" || die "cannot read the build from $NIXBOT_EVENT_JSON"
  if ! [[ "$build_number" =~ ^[0-9]+$ && "$rev" =~ ^[0-9a-f]{40}$ && "$build_status" =~ ^[a-z_]+$ &&
    "$build_event_url" =~ ^https?://[^[:space:]]+$ ]]; then
    die "malformed event (build=$(jq -c '.build.number' "$NIXBOT_EVENT_JSON") rev=$(jq -c '.build.rev' "$NIXBOT_EVENT_JSON"))"
  fi
  # A pull request build's evidence is short-lived (ttl-30d) and linked
  # from the pull request; anything else is kept for ttl-90d.
  pr_type="$(jq -r '.pullRequest | type' "$NIXBOT_EVENT_JSON")" ||
    die "cannot read the pull request from $NIXBOT_EVENT_JSON"
  if [[ "$pr_type" == object ]]; then
    pr_number="$(jq -r '.pullRequest.number | if type == "number" then tostring else "" end' "$NIXBOT_EVENT_JSON")"
    [[ "$pr_number" =~ ^[0-9]+$ ]] ||
      die "malformed event (pullRequest.number=$(jq -c '.pullRequest.number' "$NIXBOT_EVENT_JSON"))"
    # The head this build settled for: nixbot reuses a terminal build for
    # a new commit with an identical tree, so it may differ from the
    # build's commit. Absent or null names none.
    pr_head="$(jq -r '.pullRequest.headRev // "" | if type == "string" then . else tojson end' "$NIXBOT_EVENT_JSON")"
    [[ -z "$pr_head" || "$pr_head" =~ ^[0-9a-f]{40}$ ]] ||
      die "malformed event (pullRequest.headRev=$(jq -c '.pullRequest.headRev' "$NIXBOT_EVENT_JSON"))"
    # The branch the pull request merges into, used only for the base of
    # its rendered views; a name outside plain branch-name characters
    # counts as none.
    pr_base="$(jq -r '.pullRequest.baseRef | if type == "string" then . else "" end' "$NIXBOT_EVENT_JSON")"
    [[ "$pr_base" =~ ^[A-Za-z0-9_-][A-Za-z0-9._-]*(/[A-Za-z0-9_-][A-Za-z0-9._-]*)*$ && "$pr_base" != *..* ]] || pr_base=""
    tier=ttl-30d
  else
    tier=ttl-90d
  fi
  build_source="the event's build"
  identity_key=commit_sha identity_label=rev identity="$rev"
else
  [[ -n "${NIXBOT_API_URL:-}" ]] ||
    die "NIXBOT_API_URL is not set: main resolves the build of --rev through nixbot's build API, which nixbot exposes to an effect only with its task token"
  [[ "$NIXBOT_API_URL" =~ ^https?://[^[:space:]]+$ ]] || die "malformed NIXBOT_API_URL"
  rev="$main_rev"
  found="$(build_of "$rev")" || exit 1
  read -r build_number build_status identity_key identity_label identity < <(
    jq -r '"\(.number) \(.status) \(.key) \(.label) \(.identity)"' <<<"$found"
  )
  # The URL nixbot's own events carry for this build.
  build_event_url="$NIXBOT_API_URL/repos/github/$repo/builds/$build_number"
  tier=ttl-90d
  build_source="build $build_number of --rev,"
fi

# --- temporary credentials, signed locally exactly as Cloudflare's
# r2/examples/authenticate-r2-temp-credentials: an HS256 JWT keyed by the
# parent secret, for one scope and prefix of this bucket for 15 minutes.
# Its secret is the JWT's SHA-256, its session token base64("jwt/" + JWT),
# its access key id the parent's. A run writes only its own tier (a pull
# request's ttl-30d also holds its marker), and a pull request reads ttl-90d
# read-only, so it can never write main's evidence.

# mint <scope> <prefix>: prints {secretAccessKey, sessionToken}. The parent
# secret reaches only this node process, through its own environment.
# shellcheck disable=SC2016 # JavaScript, not shell expansions
mint() {
  R2_PARENT_SECRET="$parent_secret" \
    MINT_ENDPOINT="$s3_endpoint" \
    MINT_ACCOUNT="$CLOUDFLARE_ACCOUNT_ID" \
    MINT_ACCESS_KEY_ID="$R2_EVIDENCE_ACCESS_KEY_ID" \
    MINT_BUCKET="$bucket" \
    MINT_SCOPE="$1" \
    MINT_PREFIX="$2" \
    node -e '
      const crypto = require("node:crypto");
      const env = process.env;
      const b64url = (data) => Buffer.from(data).toString("base64url");
      const iat = Math.floor(Date.now() / 1000);
      const claims = {
        bucket: env.MINT_BUCKET,
        scope: env.MINT_SCOPE,
        paths: { prefixPaths: [env.MINT_PREFIX], objectPaths: [] },
        sub: env.MINT_ACCOUNT,
        iss: env.MINT_ACCESS_KEY_ID,
        aud: new URL(env.MINT_ENDPOINT).host,
        iat,
        exp: iat + 900,
      };
      const input = b64url(JSON.stringify({ alg: "HS256", typ: "JWT" })) + "." + b64url(JSON.stringify(claims));
      const jwt = input + "." +
        crypto.createHmac("sha256", Buffer.from(env.R2_PARENT_SECRET, "utf8")).update(input).digest("base64url");
      process.stdout.write(JSON.stringify({
        secretAccessKey: crypto.createHash("sha256").update(jwt).digest("hex"),
        sessionToken: Buffer.from("jwt/" + jwt).toString("base64"),
      }));
    '
}

# s3 <rw|ro> <response file> <key> <curl args...>: one request for <key>,
# SigV4 signed with that temporary credential, which reaches curl through
# its config on stdin rather than argv. Prints the HTTP status (000: none).
s3() {
  local secret token response=$2 key=$3
  case "$1" in
    rw) secret="$rw_secret" token="$rw_token" ;;
    ro) secret="$ro_secret" token="$ro_token" ;;
  esac
  shift 3
  curl -sS --config - --aws-sigv4 aws:amz:auto:s3 -o "$response" -w '%{http_code}' \
    "$@" "$s3_endpoint/$bucket/$key" <<EOF || :
user = "$R2_EVIDENCE_ACCESS_KEY_ID:$secret"
header = "x-amz-security-token: $token"
EOF
}

# --- the pull request comment, upserted by marker through nixbot's task
# API (nixbot-pr-comment's protocol), so a retry edits the same comment.
# The API can only upsert, so the marker object records whether this
# program's comment is current. An affected run writes the marker as current
# after commenting. An unaffected run, or a failed build that produced no
# report, replaces a current comment once with a superseded body. Two builds
# of one pull request finishing out of order race on the comment and marker;
# the run that finishes last wins.

marker_key=""
[[ -z "$pr_number" ]] || marker_key="$key_root/ttl-30d/pr/$pr_number.json"

# exit_unless_comment_current: exits 0 unless the marker records this
# program's comment as current: none was ever posted, or it is already
# superseded. A current marker names its report (obs) and rev, which it
# leaves in marker_rev; only a superseded one may have a null obs, written
# when a build produced no report.
marker_rev=""
exit_unless_comment_current() {
  local code state
  code="$(s3 rw "$tmpdir/marker.json" "$marker_key")"
  case "$code" in
    200) ;;
    404) exit 0 ;;
    *) die "cannot read $bucket/$marker_key: HTTP $code" ;;
  esac
  state="$(jq -r '
    def hex40: type == "string" and test("^[0-9a-f]{40}$");
    if type == "object" and (.rev | hex40) and (
      (.state == "current" and (.obs | type == "string"))
      or (.state == "superseded" and (.obs == null or (.obs | type == "string"))))
    then .state else error("bad marker") end' \
    "$tmpdir/marker.json" 2>/dev/null)" || die "malformed marker $bucket/$marker_key"
  [[ "$state" == current ]] || exit 0
  marker_rev="$(jq -r '.rev' "$tmpdir/marker.json")"
}

# exit_without_comment_token: exits 0 with a note when nixbot gave no task
# token to comment with.
exit_without_comment_token() {
  if [[ -z "${NIXBOT_API_TOKEN:-}" ]]; then
    echo "PUBLISH-EVIDENCE: no comment on #$pr_number: NIXBOT_API_TOKEN is not set" >&2
    exit 0
  fi
  [[ "$NIXBOT_API_TOKEN" =~ ^[A-Za-z0-9._~+/=-]+$ ]] || die "malformed NIXBOT_API_TOKEN"
}

# comment_and_mark <current|superseded> <obs>: upserts $tmpdir/comment.md
# as this program's comment, then records the marker. <obs> is empty, and
# the marker's obs null, for a build that produced no report.
comment_and_mark() {
  local state=$1 code
  jq -n --rawfile body "$tmpdir/comment.md" --arg marker "$comment_marker" \
    '{body: $body, marker: $marker}' >"$tmpdir/comment.json"
  code="$(curl -sS --config - -o "$tmpdir/comment.out" -w '%{http_code}' \
    -H "Content-Type: application/json" --data-binary "@$tmpdir/comment.json" \
    "$NIXBOT_API_URL/api/v1/pr-comment" <<EOF || :
header = "Authorization: Bearer $NIXBOT_API_TOKEN"
EOF
  )"
  [[ "$code" == 2?? ]] || die "comment on #$pr_number failed: HTTP $code"
  if [[ "$state" == superseded ]]; then
    echo "PUBLISH-EVIDENCE: superseded #$pr_number"
  else
    echo "PUBLISH-EVIDENCE: commented #$pr_number"
  fi
  jq -nc --argjson pr "$pr_number" --arg state "$state" --arg obs "$2" \
    --argjson build "$build_number" --arg rev "$rev" --arg head "${pr_head:-$rev}" \
    '{schemaVersion: 1, pr: $pr, state: $state, obs: (if $obs == "" then null else $obs end),
      build: $build, rev: $rev, head: $head}' >"$tmpdir/marker.json"
  code="$(s3 rw /dev/null "$marker_key" --upload-file "$tmpdir/marker.json" -H "Content-Type: application/json")"
  [[ "$code" == 2?? ]] || die "marker update failed: PUT $bucket/$marker_key returned HTTP $code"
}

# --- the rendered views (see usage): each view-*.png that a passing attempt
# references and the bundle holds, beside the base report's same-named one.

# views_filter, over completion.json with $files the bundle's receipt
# entries: [{name, path}] by name, the first path of each name. The name
# is the view's key: the file name without the -<sha1> Playwright appends
# when it copies an attachment (attachments/view-fleet-<40 hex>.png is
# view-fleet.png), so a changed image still matches its base. Only
# servable paths, so a path from a base report in the bucket cannot leave
# its markdown link either.
# shellcheck disable=SC2016 # jq, not shell expansions
readonly views_filter='
  [$files[] | objects | .path | strings] as $bundled
  | [.tests[]?.attempts[]? | select(.status == "passed") | .attachments[]? | strings
      | select(test("^[A-Za-z0-9._-]+(/[A-Za-z0-9._-]+)*$") and IN($bundled[]))
      | {name: (split("/") | last | sub("-[0-9a-f]{40}\\.png$"; ".png")), path: .}
      | select(.name | test("^view-[A-Za-z0-9._-]+\\.png$"))]
  | group_by(.name) | map(min_by(.path))'
readonly base_candidates=5

# base_published <rev>: when ttl-90d holds the publication of the report
# nixbot built for <rev>, sets base_obs to its <obs> and leaves its receipt
# in $tmpdir/base-receipt.json; otherwise sets base_reason and returns 1.
# A failed probe fails the run, as the baseline probe does.
base_published() {
  local found number key identity build_json path receipt_key code
  base_obs=""
  if ! found="$(build_of "$1" 2>/dev/null)"; then
    base_reason="nixbot has no build of the base"
    return 1
  fi
  read -r number key identity < <(jq -r '"\(.number) \(.key) \(.identity)"' <<<"$found")
  build_json="$(curl -fsS --retry 3 "$NIXBOT_API_URL/api/repos/github/$repo/builds/$number")" || build_json=null
  path="$(jq -r --argjson number "$number" --arg key "$key" --arg identity "$identity" --arg attr "$report_attr" '
    if .build.number == $number and (.build[$key] | tostring) == $identity
    then first(.attributes[]? | select(.attr == $attr and (.status == "succeeded" or .status == "skipped_local"))
      | .outputs.out | strings) // ""
    else "" end' <<<"$build_json" 2>/dev/null)" || path=""
  if ! [[ "$path" =~ ^/nix/store/[0-9a-z]{32}-[A-Za-z0-9+._?=-]+$ ]]; then
    base_reason="nixbot build $number of the base has no docs report"
    return 1
  fi
  base_obs="$(obs_of "$path")"
  receipt_key="$key_root/ttl-90d/v1/$base_obs/receipt.json"
  code="$(s3 ro "$tmpdir/base-receipt.json" "$receipt_key")"
  case "$code" in
    200) ;;
    404)
      base_obs=""
      base_reason="the base report is not published in the last 90 days"
      return 1
      ;;
    *) die "base probe failed: GET $bucket/$receipt_key returned HTTP $code" ;;
  esac
}

# resolve_base: sets base_note (empty when no base revision is known), and
# base_obs or base_reason, in the order operator decision Q21 settles:
# 1. a base revision of nixbot's event: none exists; nixbot's pullRequest
#    payload is number, title, url, draft, isFork, headRev, headRef,
#    baseRef, labels, author, merged (nixbot forge_pr.py,
#    PullRequestInfo.payload);
# 2. the merge base of the head with pullRequest.baseRef: the effect runs
#    without a checkout (nixbot mounts its clone only for
#    __nixbot_effect_checkout, which only scheduled effects set here), so
#    GitHub's compare API computes it;
# 3. else the newest of main's newest commits whose report ttl-90d holds.
# A merge base whose report is unpublished is reported as such: the newest
# report of main would be another revision's.
resolve_base() {
  local merge_base="" candidates="" candidate
  base_note="" base_obs="" base_reason=""
  if [[ -n "$pr_base" ]]; then
    merge_base="$(curl -fsS --retry 3 -H 'Accept: application/vnd.github+json' \
      "$github_api/repos/$repo/compare/$pr_base...${pr_head:-$rev}" |
      jq -r '.merge_base_commit.sha | strings')" || merge_base=""
    [[ "$merge_base" =~ ^[0-9a-f]{40}$ ]] || merge_base=""
  fi
  if [[ -n "$merge_base" ]]; then
    base_note="\`${merge_base:0:12}\`, the merge base with \`$pr_base\`"
    base_published "$merge_base" || :
    return 0
  fi
  candidates="$(curl -fsS --retry 3 -H 'Accept: application/vnd.github+json' \
    "$github_api/repos/$repo/commits?sha=main&per_page=$base_candidates" |
    jq -r '.[]? | objects | .sha | strings | select(test("^[0-9a-f]{40}$"))')" || candidates=""
  while IFS= read -r candidate; do
    [[ -n "$candidate" ]] || continue
    if base_published "$candidate"; then
      base_note="\`${candidate:0:12}\`, the newest commit of \`main\` whose report is published"
      return 0
    fi
  done <<<"$candidates"
  base_reason="no report published from \`main\` among its $base_candidates newest commits"
}

# rendered_views: the Rendered views section of the affected comment, or
# nothing when the report has no views.
rendered_views() {
  local head_views base_views=null completion_key code
  head_views="$(jq -c --slurpfile files "$tmpdir/files.jsonl" "$views_filter" "$report/playwright-report/completion.json")"
  [[ "$head_views" != "[]" ]] || return 0
  resolve_base
  if [[ -n "$base_obs" ]]; then
    completion_key="$key_root/ttl-90d/v1/$base_obs/playwright-report/completion.json"
    code="$(s3 ro "$tmpdir/base-completion.json" "$completion_key")"
    [[ "$code" == 200 ]] || die "base probe failed: GET $bucket/$completion_key returned HTTP $code"
    if ! jq -c '.files[]? | objects' "$tmpdir/base-receipt.json" >"$tmpdir/base-files.jsonl" 2>/dev/null ||
      ! base_views="$(jq -c --slurpfile files "$tmpdir/base-files.jsonl" "$views_filter" \
        "$tmpdir/base-completion.json" 2>/dev/null)"; then
      base_views=null
      base_reason="the base report is unreadable"
    fi
  fi
  # Names are confined by views_filter and reach the markdown only from jq.
  jq -rn --argjson head "$head_views" --argjson base "$base_views" \
    --arg head_url "$evidence_url" --arg base_url "$evidence_host/${key_root#projects/}/ttl-90d/v1/$base_obs/" \
    --arg note "$base_note" --arg reason "$base_reason" '
    "#### Rendered views", "",
    (if $note == "" then empty else "Base: \($note).", "" end),
    "| View | Base | Head |", "|---|---|---|",
    ($head[] as $view
      | "| `\($view.name)` | "
        + (if $base == null then "unavailable: \($reason)"
          else (first($base[] | select(.name == $view.name)) // null) as $match
            | if $match == null then "unavailable: the base report has no `\($view.name)`"
              else "![base \($view.name)](\($base_url + $match.path))" end
          end)
        + " | ![head \($view.name)](\($head_url + $view.path)) |"),
    ""'
}

echo "=== publish-evidence (build $build_number at ${rev:0:12}, $build_status) ==="

# --- the recorded report output, by build number: nothing is evaluated, and
# an absent output is reported rather than rebuilt (S5, S7).

build_url="$NIXBOT_API_URL/api/repos/github/$repo/builds/$build_number"
build_json="$(curl -fsS --retry 3 "$build_url")" ||
  unavailable "cannot fetch nixbot build $build_number from $build_url"
api_identity="$(jq -r --arg key "$identity_key" '[.build.number, .build[$key]] | map(tostring) | join(" ")' <<<"$build_json")" ||
  unavailable "nixbot build $build_number response is not JSON"
[[ "$api_identity" == "$build_number $identity" ]] ||
  rejected "nixbot build $build_number is $(jq -c --arg key "$identity_key" --arg label "$identity_label" '{number: .build.number, ($label): .build[$key]}' <<<"$build_json"), not $build_source $build_number at $identity"
attribute="$(jq -c --arg attr "$report_attr" 'first(.attributes[]? | select(.attr == $attr)) // empty' <<<"$build_json")"
attr_status="$(jq -c '.status' <<<"$attribute")"

# A failed build that stopped before producing the report has no evidence
# to publish, and its own status already reports why: its evaluation failed
# (an error and no attributes), or the report derivation or one of its
# dependencies failed. The run declines, publishing nothing, and supersedes
# a current pull request comment, which no longer describes the pull
# request. Any other absent report is a fault (exit 1 below).
no_report=""
if [[ "$mode" == event ]] && jq -e '.build.status == "failed"' <<<"$build_json" >/dev/null; then
  if jq -e '.attributes == [] and (.build.error | type == "string" and length > 0)' <<<"$build_json" >/dev/null; then
    no_report="evaluation failed"
  else
    case "$attr_status" in
      '"dependency_failed"' | '"failed"') no_report="$(jq -r '.status' <<<"$attribute")" ;;
    esac
  fi
fi
if [[ -n "$no_report" ]]; then
  echo "PUBLISH-EVIDENCE: no report (build $build_number: $no_report)"
  if [[ "$upload" == true && -n "$pr_number" ]]; then
    credential="$(mint object-read-write "$key_root/$tier/")" || die "cannot sign a temporary R2 credential"
    rw_secret="$(jq -r '.secretAccessKey' <<<"$credential")"
    rw_token="$(jq -r '.sessionToken' <<<"$credential")"
    unset credential parent_secret
    exit_unless_comment_current
    exit_without_comment_token
    {
      echo "### Browser evidence: superseded"
      echo
      echo "Build $build_number of this pull request, rev \`${rev:0:12}\`, failed before producing the docs report (\`$no_report\`), so the evidence previously linked here (rev \`${marker_rev:0:12}\`) no longer describes this pull request."
    } >"$tmpdir/comment.md"
    comment_and_mark superseded ""
  fi
  exit 0
fi

[[ -n "$attribute" ]] ||
  unavailable "nixbot build $build_number has no attribute $report_attr"
case "$attr_status" in
  '"succeeded"' | '"skipped_local"') ;;
  *) unavailable "nixbot build $build_number attribute $report_attr is $attr_status" ;;
esac
report="$(jq -r '.outputs.out | if type == "string" then . else "" end' <<<"$attribute")"
[[ "$report" =~ ^/nix/store/[0-9a-z]{32}-[A-Za-z0-9+._?=-]+$ ]] ||
  unavailable "nixbot build $build_number attribute $report_attr has no store path output: $(jq -c '.outputs.out' <<<"$attribute")"
nix-store --realise "$report" >/dev/null ||
  unavailable "cannot realise $report"

# --- the inert bundle: only regular, non-symlinked files at normalised
# relative paths. Attachments are taken only by extension and only when their
# bytes are of that type: .png a PNG signature, .webm an EBML header, .zip a
# ZIP local file header, .md UTF-8 text without NUL. Every other extension is
# left out. No size cap.

[[ ! -L "$report" && -d "$report" ]] || rejected "$report is not a directory"

# no_symlink <relative path>: refuses a symlink at any component, so a link
# cannot substitute bytes from elsewhere, even inside the report.
no_symlink() {
  local prefix="$report" part parts
  IFS=/ read -ra parts <<<"$1"
  for part in "${parts[@]}"; do
    prefix+="/$part"
    [[ ! -L "$prefix" ]] || rejected "symlink in the report: $1"
  done
  [[ -f "$prefix" ]] || rejected "not a regular file in the report: $1"
}

no_symlink run.json
no_symlink playwright-report/completion.json

# Each attachment as one JSON-encoded line, so a path's bytes reach error
# messages escaped and never split a line.
attachments="$(jq -c '
  [.tests[]?.attempts[]?.attachments[]?]
  | if all(type == "string") then .[] else error("non-string attachment") end
' "$report/playwright-report/completion.json")" ||
  rejected "playwright-report/completion.json attachments are not strings in JSON"
selected=()
while IFS= read -r encoded; do
  [[ -n "$encoded" ]] || continue
  # The sentinel keeps a trailing newline in the decoded path.
  path="$(jq -j '., "."' <<<"$encoded")"
  path="${path%.}"
  [[ "$path" != /* ]] || rejected "absolute attachment path $encoded"
  [[ "$path" =~ ^[A-Za-z0-9._@+/-]+$ ]] || rejected "unexpected characters in attachment path $encoded"
  case "/$path/" in
    */../* | */./* | *//*) rejected "attachment path is not normalised $encoded" ;;
  esac
  case "$path" in
    *.png) magic=89504e470d0a1a0a type=PNG ;;
    *.webm) magic=1a45dfa3 type=WebM ;;
    *.zip) magic=504b0304 type=ZIP ;;
    *.md) magic="" type="UTF-8 text" ;;
    *) continue ;;
  esac
  # The Worker serves only these segments, and they need no escaping in
  # an S3 key or a signed request.
  [[ "$upload" == false || "$path" =~ ^[A-Za-z0-9._-]+(/[A-Za-z0-9._-]+)*$ ]] ||
    rejected "attachment path is not servable from the evidence Worker $encoded"
  no_symlink "$path"
  if [[ -n "$magic" ]]; then
    [[ "$(od -An -tx1 -N$((${#magic} / 2)) "$report/$path" | tr -d ' \n')" == "$magic" ]] ||
      rejected "attachment is not $type data $encoded"
  elif ! iconv -f UTF-8 -t UTF-8 "$report/$path" >/dev/null 2>&1 ||
    (($(LC_ALL=C tr -cd '\000' <"$report/$path" | wc -c) != 0)); then
    rejected "attachment is not $type $encoded"
  fi
  selected+=("$path")
done <<<"$attachments"

provenance="$(jq -c '.provenance | if type == "object" then . else error("no provenance") end' "$report/run.json")" ||
  rejected "run.json has no provenance object"
report_identity="$(jq -c '{system, config}' <<<"$provenance")"
expected_identity="$(jq -nc --arg system "$report_system" --arg config "$report_config" '{system: $system, config: $config}')"
[[ "$report_identity" == "$expected_identity" ]] ||
  rejected "report provenance $report_identity does not match $report_attr $expected_identity"

# This program's validator judges the report; a negative report is valid
# evidence (exit 0, passed false), anything else is not publishable. It is
# main's validator and policy judging what may be a pull request's report,
# so `publish` requires main's cases as a subset and holds the cases the
# pull request adds to shape only; the in-tree verdict stays exact.
validator_status=0
verdict="$(node "$validator" publish "$report" 2>"$tmpdir/validator.err")" || validator_status=$?
case "$validator_status" in
  0) ;;
  2) rejected "invalid report: $(cat "$tmpdir/validator.err")" ;;
  *) die "validate-report.ts exited $validator_status: $(cat "$tmpdir/validator.err")" ;;
esac

# --- the identity (see obs_of).

identity='[.identity.attribute, .identity.outPath]'
obs="$(obs_of "$report")"

rw_secret="" rw_token="" ro_secret="" ro_token=""
if [[ "$upload" == true ]]; then
  credential="$(mint object-read-write "$key_root/$tier/")" || die "cannot sign a temporary R2 credential"
  rw_secret="$(jq -r '.secretAccessKey' <<<"$credential")"
  rw_token="$(jq -r '.sessionToken' <<<"$credential")"
  if [[ -n "$pr_number" ]]; then
    credential="$(mint object-read-only "$key_root/ttl-90d/")" || die "cannot sign a temporary R2 credential"
    ro_secret="$(jq -r '.secretAccessKey' <<<"$credential")"
    ro_token="$(jq -r '.sessionToken' <<<"$credential")"
  fi
  unset credential parent_secret
fi

# --- the baseline probe: a pull request's report already published from
# main (ttl-90d) is unaffected by the pull request and is not uploaded
# again; its destination is main's, where the report lives.

unaffected=false
if [[ "$upload" == true && -n "$pr_number" ]]; then
  baseline_key="$key_root/ttl-90d/v1/$obs/receipt.json"
  code="$(s3 ro /dev/null "$baseline_key" --head)"
  case "$code" in
    200)
      unaffected=true
      tier=ttl-90d
      ;;
    404) ;;
    *) die "baseline probe failed: HEAD $bucket/$baseline_key returned HTTP $code" ;;
  esac
fi

prefix="$key_root/$tier/v1/$obs/"
evidence_url="$evidence_host/${prefix#projects/}"
destination=null
if [[ "$upload" == true ]]; then
  destination="$(jq -nc --arg bucket "$bucket" --arg prefix "$prefix" --arg tier "$tier" --arg url "$evidence_url" \
    '{bucket: $bucket, prefix: $prefix, tier: $tier, url: $url}')"
fi

# --- the bundle: staged next to --out and renamed into place, so --out
# never holds a partial bundle or a receipt for rejected evidence; without
# --out it stages in the tmpdir.

if [[ -n "$out" ]]; then
  stage="$(mktemp -d "$out_parent/.publish-evidence.XXXXXX")"
else
  stage="$tmpdir/bundle"
  mkdir "$stage"
fi
chmod 0755 "$stage"
files=()
while IFS= read -r path; do
  mkdir -p "$stage/$(dirname -- "$path")"
  install -m 0644 "$report/$path" "$stage/$path"
  files+=("$path")
done < <(printf '%s\n' run.json playwright-report/completion.json "${selected[@]}" | LC_ALL=C sort -u)

for path in "${files[@]}"; do
  jq -nc --arg path "$path" --arg sha256 "$(sha256sum "$stage/$path" | cut -d' ' -f1)" \
    --argjson bytes "$(wc -c <"$stage/$path")" '{path: $path, sha256: $sha256, bytes: $bytes}'
done >"$tmpdir/files.jsonl"

# Nothing per build and no timestamp: the receipt is a function of the
# report and its destination, so every build carrying this report
# reproduces it byte for byte.
jq -n \
  --arg obs "$obs" \
  --arg attribute "$report_attr" \
  --arg outPath "$report" \
  --argjson provenance "$provenance" \
  --argjson verdict "$verdict" \
  --slurpfile files "$tmpdir/files.jsonl" \
  --argjson destination "$destination" \
  '{
    schemaVersion: 3,
    identity: {attribute: $attribute, outPath: $outPath},
    obs: $obs,
    attribute: $attribute,
    outPath: $outPath,
    reportProvenance: $provenance,
    verdict: {passed: $verdict.passed, counts: $verdict.counts},
    files: $files
  } + if $destination == null then {} else {destination: $destination} end' >"$stage/receipt.json"
chmod 0644 "$stage/receipt.json"
passed="$(jq -r '.verdict.passed' "$stage/receipt.json")"

# --- the local destination, checked before anything is uploaded.

changed=false
out_unchanged=false
if [[ -n "$out" ]]; then
  if [[ -e "$out/receipt.json" || -L "$out/receipt.json" ]]; then
    existing="$(jq -c "$identity" "$out/receipt.json" 2>/dev/null)" ||
      die "--out $out holds an unreadable receipt; refusing to overwrite it"
    [[ "$existing" == "$(jq -c "$identity" "$stage/receipt.json")" ]] ||
      die "--out $out holds the receipt of another publication $existing; refusing to overwrite it"
    diff -r "$stage" "$out" >/dev/null ||
      die "--out $out holds a different publication of report $obs; refusing to overwrite it"
    out_unchanged=true
  elif [[ -e "$out" || -L "$out" ]]; then
    [[ -d "$out" && ! -L "$out" && -z "$(find "$out" -mindepth 1 -print -quit)" ]] ||
      die "--out $out is neither empty nor a publication; refusing to overwrite it"
  fi
fi

# --- the upload, once per report and tier.

# A receipt already in the bucket is this publication's only when it is
# byte-identical; anything else is never overwritten.
check_remote_receipt() {
  cmp -s "$tmpdir/remote-receipt.json" "$stage/receipt.json" ||
    die "conflict: $bucket/$receipt_key holds a different receipt than this publication's; refusing to overwrite it"
}

if [[ "$upload" == true && "$unaffected" == false ]]; then
  receipt_key="${prefix}receipt.json"
  code="$(s3 rw "$tmpdir/remote-receipt.json" "$receipt_key")"
  case "$code" in
    200)
      check_remote_receipt
      ;;
    404)
      # Every file before the receipt, so a receipt in the bucket implies
      # its complete bundle; the receipt only where none exists.
      for path in "${files[@]}"; do
        case "$path" in
          *.png) content_type=image/png ;;
          *.webm) content_type=video/webm ;;
          *.zip) content_type=application/zip ;;
          *.md) content_type="text/plain; charset=utf-8" ;;
          *) content_type=application/json ;;
        esac
        code="$(s3 rw /dev/null "$prefix$path" --upload-file "$stage/$path" -H "Content-Type: $content_type")"
        [[ "$code" == 2?? ]] || die "upload failed: PUT $bucket/$prefix$path returned HTTP $code"
      done
      code="$(s3 rw /dev/null "$receipt_key" --upload-file "$stage/receipt.json" \
        -H "Content-Type: application/json" -H "If-None-Match: *")"
      case "$code" in
        2??)
          changed=true
          echo "PUBLISH-EVIDENCE: uploaded $evidence_url"
          ;;
        412)
          # A concurrent run wrote the receipt first.
          code="$(s3 rw "$tmpdir/remote-receipt.json" "$receipt_key")"
          [[ "$code" == 200 ]] || die "cannot read $bucket/$receipt_key: HTTP $code"
          check_remote_receipt
          ;;
        *) die "upload failed: PUT $bucket/$receipt_key returned HTTP $code" ;;
      esac
      ;;
    *) die "cannot read $bucket/$receipt_key: HTTP $code" ;;
  esac
fi

# rename(2) replaces an empty directory; a concurrent publisher that filled
# --out meanwhile makes it fail rather than merge.
if [[ -n "$out" && "$out_unchanged" == false ]]; then
  mv -T "$stage" "$out" || die "cannot move the publication into $out"
  stage=""
  changed=true
fi
if [[ "$unaffected" == true ]]; then
  echo "PUBLISH-EVIDENCE: unaffected (report $obs already published from main)"
fi
# An unaffected run without --out wrote nowhere and reports only that.
if [[ "$unaffected" == false || -n "$out" ]]; then
  if [[ "$changed" == true ]]; then
    echo "PUBLISH-EVIDENCE: published (report $obs, passed=$passed)"
  else
    echo "PUBLISH-EVIDENCE: unchanged (report $obs, passed=$passed)"
  fi
fi

# --- the pull request comment (see comment_and_mark).

if [[ "$upload" == true && -n "$pr_number" ]]; then
  if [[ "$unaffected" == true ]]; then
    exit_unless_comment_current
    marker_state=superseded
  else
    marker_state=current
  fi
  exit_without_comment_token
  if [[ "$marker_state" == superseded ]]; then
    {
      echo "### Browser evidence: superseded"
      echo
      echo "The latest build of this pull request produces the same docs report as \`main\` (report \`$obs\`), so the evidence previously linked here no longer describes a change. Build $build_number, rev \`${rev:0:12}\`."
    } >"$tmpdir/comment.md"
  else
    retention="${tier#ttl-}"
    {
      if [[ "$passed" == true ]]; then
        echo "### Browser evidence: passed"
      else
        echo "### Browser evidence: failed"
      fi
      echo
      echo "This pull request changes the docs site's browser evidence."
      echo
      # A build reused for a later head of an identical tree names both.
      reused_head=""
      [[ -z "$pr_head" || "$pr_head" == "$rev" ]] || reused_head="${pr_head:0:12}"
      jq -r --arg number "$build_number" --arg url "$build_event_url" --arg rev "${rev:0:12}" \
        --arg head "$reused_head" '
        "[build \($number)](\($url)) at `\($rev)`" +
        (if $head == "" then "" else " (reused for head `\($head)`, same tree)" end) + ": " +
        (.verdict.counts | "\(.expected) expected, \(.unexpected) unexpected, \(.flaky) flaky, \(.skipped) skipped.")
      ' "$stage/receipt.json"
      echo
      # One row per failed attempt, built in jq from the report and the
      # bundled file set, so no test name passes through the shell. The
      # validator already confined case, project and failureKind; the
      # sanitisation keeps each name inside its code span, table cell, and
      # summary element. The table is collapsed under a summary stated only
      # from exact counts: per failing test, each browser's failed attempts
      # out of its attempts.
      jq -r --arg base "$evidence_url" --slurpfile files "$tmpdir/files.jsonl" '
        ([$files[].path]) as $bundled
        | ["screenshot", "video", "context", "trace"] as $labels
        | def kind: if endswith(".png") then 0 elif endswith(".webm") then 1
            elif endswith(".md") then 2 elif endswith(".zip") then 3 else null end;
          def link: if .kind == 3
            then "[trace](\(@uri "https://trace.playwright.dev/?trace=\($base + .path)"))"
            else "[\($labels[.kind])](\($base + .path))" end;
          def name: split("::") | last // "" | split("`") | join("") | .[:120];
          def project: gsub("[^A-Za-z0-9._-]"; "");
          def failed: [.attempts[] | select(.status != "passed")];
        [.tests[] | select(failed != [])] as $failing
        | ([$failing[] | failed[]] | length) as $count
        | (reduce $failing[].case as $c ([]; if index([$c]) then . else . + [$c] end)) as $cases
        | [ $cases[] as $c
            | "`" + ($c | name | gsub("[<>]"; "")) + "` in "
              + ([$failing[] | select(.case == $c) | "\(.project | project) \(failed | length)/\(.attempts | length)"] | join(", "))
          ] as $parts
        | [ $failing[] as $test
          | $test | failed[]
          | [.attachments[] | select(IN($bundled[])) | {path: ., kind: kind} | select(.kind != null)] as $evidence
          | [range(4) as $k | $evidence[] | select(.kind == $k) | link] as $links
          | "| `" + ($test.case | name | split("|") | join("\\|")) + "`"
            + " | " + ($test.project | project)
            + " | \(.retry + 1)"
            + " | " + (.failureKind // "unknown")
            + " | " + (if $links == [] then "—" else $links | join(" · ") end) + " |"
        ] as $rows
        | if $rows == [] then "No failed attempts."
          else
            "<details><summary>\($count) failed attempt\(if $count == 1 then "" else "s" end): "
              + ($parts[:3] | join("; "))
              + (if ($parts | length) > 3 then "; +\(($parts | length) - 3) more tests" else "" end)
              + "</summary>",
            "", "| Test | Browser | Attempt | Kind | Evidence |", "|---|---|---|---|---|", $rows[], "", "</details>"
          end
      ' "$report/playwright-report/completion.json"
      echo
      rendered_views
      echo "Receipt: [receipt.json](${evidence_url}receipt.json)"
      echo
      echo "No report identical to this one has been published from \`main\` in the last 90 days, so it is shown here."
      echo
      echo "Evidence kept ${retention%d} days."
    } >"$tmpdir/comment.md"
  fi
  comment_and_mark "$marker_state" "$obs"
fi
