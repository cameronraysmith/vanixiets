#!/usr/bin/env bash
# shellcheck shell=bash
# Docs deployment invoked via `nix run .#deploy-docs` and the `docs` effect;
# see usage() for the interface. The program owns every derived value (short
# SHAs, messages, Preview name sanitisation) so callers pass only the commit,
# the Preview name and, for a manual preview, a payload. Secrets come only
# from the environment.
#
# Set by deploy.nix: builtin_payload (config.packages.vanixiets-docs-payload),
# DOCS_NODE_MODULES (vanixiets-docs-deps node_modules tree),
# DEPLOY_DOCS_CHECK_RUN (the github-check-run program) and
# DEPLOY_DOCS_PULL_REQUEST (the github-pull-request program).
# Test seams: CF (cf JS entrypoint run under node),
# DEPLOY_DOCS_MAIN_SHA_URL (main's head as JSON `.sha`), GITHUB_API_URL
# (GitHub API base, read by github-check-run and github-pull-request),
# DEPLOY_DOCS_DEBUG (keep the tmpdir). nix-store honours NIX_REMOTE, so a
# rehearsal realises payloads against a chroot store.

set -euo pipefail

usage() {
  cat <<'EOF'
usage: deploy-docs production --rev <sha> [--deployed-by <name>]
       deploy-docs preview --rev <sha> --name <name> [--payload <dir>] [--deployed-by <name>]
       deploy-docs pull-request
       deploy-docs pull-request-closed
       deploy-docs versions [--limit <n>]
       deploy-docs deployments [--limit <n>]
       deploy-docs tail
       deploy-docs --help

Deploy the nix-built vanixiets-docs-payload to the infra-docs Cloudflare Worker.

Subcommands:
  production           Deploy the built-in payload to 100% of production
                       traffic. Exits 0 without deploying, printing
                       `DEPLOY-DOCS-ACTION: superseded (main is <sha>)`, when
                       main's head is not --rev: the run for the newer main
                       deploys it.
  preview              Deploy a Cloudflare Preview named after --name and
                       print `DEPLOY-DOCS-PREVIEW-URL: <url>`.
  pull-request         nixbot pull_request event: preview the docs nixbot
                       built for the pull request as Preview pr-<number>,
                       reported as the `docs-preview` check run on its head.
                       Prints `DEPLOY-DOCS-PREVIEW: skipped (<state>)` and
                       deploys nothing unless the pull request is open at
                       that head, and deletes the Preview again, printing
                       `DEPLOY-DOCS-PREVIEW: withdrawn (closed during
                       upload)`, when it closed during the upload.
  pull-request-closed  nixbot pull_request_closed event: delete Preview
                       pr-<number>, printing
                       `DEPLOY-DOCS-PREVIEW: deleted (pr-<number>)`, or
                       `DEPLOY-DOCS-PREVIEW: absent (pr-<number>)` when none
                       exists.
  versions             List the newest Worker versions.
  deployments          List the newest Worker deployments.
  tail                 Stream the Worker's live logs.

Flags:
  --rev <sha>          full 40-hex commit the payload was built from
                       (production and preview, required)
  --name <name>        Preview name, sanitized to lowercase [a-z0-9-] and at
                       most 40 characters (preview only, required)
  --payload <dir>      vanixiets-docs-payload build to preview instead of the
                       built-in one; treated as untrusted (preview only)
  --deployed-by <name> deployer recorded in production's deployment message
                       and printed by a preview (default: nixbot)
  --limit <n>          rows to list, newest first (default: 10)
  --help, -h           print this usage and exit 0

Environment:
  CLOUDFLARE_API_TOKEN, CLOUDFLARE_ACCOUNT_ID   required
  NIXBOT_EVENT_KIND, NIXBOT_EVENT_JSON, NIXBOT_PR_NUMBER, NIXBOT_PR_HEAD,
  NIXBOT_API_URL, GITHUB_FORGE_TOKEN   set by nixbot for the event modes
  CF, DEPLOY_DOCS_MAIN_SHA_URL, GITHUB_API_URL, DEPLOY_DOCS_DEBUG
                                                optional overrides

Examples:
  nix run .#deploy-docs -- production --rev "$(git rev-parse HEAD)"
  nix run .#deploy-docs -- preview --rev "$(git rev-parse HEAD)" --name my-branch
  nix run .#deploy-docs -- versions --limit 5
EOF
}

usage_error() {
  echo "error: $*" >&2
  echo "(run deploy-docs --help for usage)" >&2
  exit 2
}

# `error` becomes the failure summary of the pull-request check run.
error=""
die() {
  error="$*"
  echo "error: $*" >&2
  exit 1
}

mode="${1:-}"
case "$mode" in
  -h | --help)
    usage
    exit 0
    ;;
  production | preview | pull-request | pull-request-closed | versions | deployments | tail) ;;
  "") usage_error "missing subcommand" ;;
  *) usage_error "unknown subcommand '$mode'" ;;
esac
shift

deployed_by=nixbot
limit=10
while [[ $# -gt 0 ]]; do
  case "$1" in
    -h | --help)
      usage
      exit 0
      ;;
    --rev | --name | --payload | --deployed-by | --limit)
      [[ $# -ge 2 ]] || usage_error "$1 requires a value"
      case "$mode:$1" in
        production:--rev | preview:--rev) rev="$2" ;;
        preview:--name) preview_name="$2" ;;
        preview:--payload) payload="$2" ;;
        production:--deployed-by | preview:--deployed-by) deployed_by="$2" ;;
        versions:--limit | deployments:--limit) limit="$2" ;;
        *) usage_error "$1 is not valid for $mode" ;;
      esac
      shift 2
      ;;
    *) usage_error "unexpected argument '$1'" ;;
  esac
done

sanitize_preview_name() {
  printf '%s' "$1" \
    | tr '[:upper:]' '[:lower:]' \
    | tr -c 'a-z0-9-' '-' \
    | sed 's/--*/-/g; s/^-//' \
    | cut -c1-40 \
    | sed 's/-$//'
}

case "$mode" in
  production | preview)
    [[ -v rev ]] || usage_error "--rev is required"
    [[ "$rev" =~ ^[0-9a-f]{40}$ ]] || usage_error "--rev must be a full 40-hex commit SHA, got '$rev'"
    [[ -n "$deployed_by" ]] || usage_error "--deployed-by must not be empty"
    ;;
  versions | deployments)
    [[ "$limit" =~ ^[1-9][0-9]*$ ]] || usage_error "--limit must be a positive integer, got '$limit'"
    ;;
esac
if [[ "$mode" == preview ]]; then
  [[ -n "${preview_name:-}" ]] || usage_error "preview requires a non-empty --name"
  safe_name="$(sanitize_preview_name "$preview_name")"
  [[ -n "$safe_name" ]] || usage_error "--name '$preview_name' has no [a-z0-9] characters"
  payload="${payload:-$builtin_payload}"
fi

# Secret guards precede every filesystem and network step.
: "${CLOUDFLARE_API_TOKEN:?CLOUDFLARE_API_TOKEN is required}"
: "${CLOUDFLARE_ACCOUNT_ID:?CLOUDFLARE_ACCOUNT_ID is required}"
: "${DOCS_NODE_MODULES:?DOCS_NODE_MODULES not set; deploy.nix must expose vanixiets-docs-deps via runtimeEnv}"
: "${DEPLOY_DOCS_CHECK_RUN:?DEPLOY_DOCS_CHECK_RUN not set; deploy.nix must expose github-check-run via runtimeEnv}"
: "${DEPLOY_DOCS_PULL_REQUEST:?DEPLOY_DOCS_PULL_REQUEST not set; deploy.nix must expose github-pull-request via runtimeEnv}"

# The only Worker and custom domain this script may touch. Payload configs are
# build output of whatever tree was built, including an untrusted pull
# request's, so their name and domains are checked or replaced rather than
# trusted. packages/docs/cloudflare.config.ts names the same two.
readonly worker_name="infra-docs"
readonly worker_domain="infra.cameronraysmith.net"
readonly repo=sciexp/vanixiets

# Hermetic cf via bun-managed node_modules (vanixiets-docs-deps derivation).
# The `${CF:-...}` fallback lets a test harness substitute a stub cf
# entrypoint (run under node like the real one) without rewriting this
# script; every invocation below goes through `run_cf`, which runs from
# another directory, hence the absolute path.
CF="$(realpath "${CF:-$DOCS_NODE_MODULES/.bin/cf}")"
export CF

# Reporting is best effort, so neither a failed check-run PATCH nor this
# trap's own commands may change the exit status the run produced.
check_run_id=""
on_exit() {
  local rc=$?
  trap - EXIT
  if [[ -n "$check_run_id" ]]; then
    report_check_run "$rc" || echo "warning: could not complete check run $check_run_id" >&2
  fi
  if [[ -n "${DEPLOY_DOCS_DEBUG:-}" ]]; then
    echo "[deploy-docs] DEBUG: tmpdir preserved at '$tmpdir'" >&2
  else
    rm -rf "$tmpdir"
  fi
  exit "$rc"
}

tmpdir=$(mktemp -d -t deploy-docs.XXXXXX)
[[ -z "${DEPLOY_DOCS_DEBUG:-}" ]] || echo "[deploy-docs] DEBUG: preserving tmpdir at $tmpdir" >&2
trap on_exit EXIT

# cf executes the first cloudflare.config.ts it finds in its working
# directory or any parent, and reads credentials from `.env` and
# `.env.local` in its working directory. It therefore runs from a directory
# this script created, always holding a config write_config wrote there, so
# no config above it is reached.
cf_cwd="$tmpdir/cwd"
mkdir "$cf_cwd"

# Invoke cf via real node, not the .bin/cf shebang, because bun's .bin wrappers
# point at bun-with-fake-node/bin/node (bun in node-compat mode). Under that
# bun, cf refuses to load cloudflare.config.ts, and bun's own fetch() on
# linux-x64 hung wrangler's keep-alive connections to api.cloudflare.com.
run_cf() {
  (
    cd "$cf_cwd" &&
      node "$CF" "$@"
  )
}

# write_config <worker settings as JSON>: the cloudflare.config.ts cf reads,
# a default export of data only.
write_config() {
  { printf 'export default '; jq '{worker: .}' <<<"$1"; printf ';\n'; } > "$cf_cwd/cloudflare.config.ts"
}
write_config "$(jq -n --arg name "$worker_name" '{name: $name}')"

# copy_assets <payload>: a writable copy of the payload's static assets, so
# nothing cf writes while deploying can touch the payload.
copy_assets() {
  assets_dir="$tmpdir/assets"
  cp -RP "$1/dist/client" "$assets_dir" ||
    die "cannot copy the assets of $1/dist/client"
  chmod -R u+w "$assets_dir"
}

# The Worker settings @cloudflare/vite-plugin wrote from
# packages/docs/cloudflare.config.ts, kept beside the payload's assets.
payload_worker_config=.cloudflare/output/v1/workers/default/worker.config.json

# The asset upload stats files through symlinks, so a payload link to a
# secret on the runner would be published as an asset; devices and fifos
# have no place in a static site either. Refuse before cf reads the payload.
check_payload() {
  local payload=$1 unexpected_entry
  [[ -d "$payload" ]] || die "payload $payload is not a directory"
  unexpected_entry="$(find "$payload" ! -type f ! -type d -print -quit)"
  [[ -z "$unexpected_entry" ]] ||
    die "payload entry is neither a regular file nor a directory: $unexpected_entry"
}

# A preview payload may be an untrusted pull request's build output. cf
# executes the cloudflare.config.ts of its working directory, and a
# payload's Worker settings could name an entrypoint, domains or bindings.
# So only the static assets and the shape-checked compatibility settings
# are taken from the payload, and the config is written here from a fixed
# shape. cf applies the Worker's Previews base configuration to the
# Preview and cannot skip it, so a preview deploys only while the Worker
# reports that configuration empty and refuses when it cannot read it
# (ADR-0013). Sets preview_url.
deploy_preview() {
  local name=$1 payload=$2 settings result worker_json
  check_payload "$payload"

  settings="$(jq -ce --arg name "$worker_name" '
    if (.compatibilityDate | type == "string" and test("^[0-9]{4}-[0-9]{2}-[0-9]{2}$"))
      and (.compatibilityFlags | type == "array" and all(type == "string" and test("^[a-z0-9_]+$")))
    then
      {
        name: $name,
        compatibilityDate,
        compatibilityFlags,
        workersDev: false,
        previewUrls: true
      }
    else
      error("unexpected compatibility settings")
    end
  ' "$payload/$payload_worker_config")" ||
    die "cannot derive a preview config from $payload/$payload_worker_config"

  worker_json="$tmpdir/cf-worker.json"
  if ! run_cf workers get --worker "$worker_name" > "$worker_json" ||
    ! jq -e 'type == "object"' "$worker_json" > /dev/null 2>&1; then
    die "cannot read the Previews base configuration of $worker_name"
  fi
  echo "Previews base configuration: $(jq -r '
    if has("previews_base_config")
    then "present, \(.previews_base_config | if type == "object" then "keys \(keys | tojson)" else type end)"
    else "absent"
    end
  ' "$worker_json")"
  # Empty: absent, or holding only nulls, false and empty objects or lists.
  # The API omits previews_base_config for a Worker that never set one, and
  # the schema marks it optional, so an absent field is read as unset.
  jq -e '
    def empty_config: . == null or . == false or . == [] or (type == "object" and all(.[]; empty_config));
    .previews_base_config | empty_config
  ' "$worker_json" > /dev/null ||
    die "$worker_name has a Previews base configuration ($(jq -c '.previews_base_config | if type == "object" then keys else type end' "$worker_json")), which cf would apply to this Preview"

  write_config "$settings"
  copy_assets "$payload"

  echo "Deploying Preview: ${name}"
  echo "Commit: ${rev}"
  echo "Deployed by: ${deployed_by}"
  echo "Payload: ${payload}"
  echo ""

  # `cf previews deploy` prints the Preview it deployed as one JSON object
  # with `type == "preview"` on stdout, its progress on stderr.
  result="$tmpdir/cf-preview.json"
  run_cf previews deploy "$assets_dir" --preview-name "$name" > "$result" ||
    die "cf previews deploy failed for $payload"

  preview_url="$(jq -r 'select(type == "object" and .type == "preview") | .preview_urls[0]? // empty' "$result")" ||
    die "cf previews deploy output $result is not JSON"
  [[ "$preview_url" =~ ^https://[^[:space:]]+$ ]] ||
    die "cf previews deploy reported no Preview URL in $result"
  echo "DEPLOY-DOCS-PREVIEW-URL: ${preview_url}"
}

deploy_production() {
  # Production deploys main's own build with the Worker settings it was
  # built with, so only main's own build may reach it.
  local payload="$builtin_payload" settings
  check_payload "$payload"
  local commit_short="${rev:0:7}"
  local commit_tag="${rev:0:12}"

  # The settings must name this Worker and its domain and bind nothing but
  # the static assets: a cloudflare.config.ts that drifted from this script
  # fails here rather than deploying another Worker or binding.
  #
  # The domain is left out of what cf gets. Given one, cf sets it anew at every
  # deployment, taking it from whatever holds it, which needs a token that may
  # change the addresses of the whole zone; refused, it fails after the new
  # version is live. Given none, it leaves the Worker's domain as it is. Without a
  # domain cf would switch the workers.dev address on unless told not to.
  settings="$(jq -ce --arg name "$worker_name" --arg domain "$worker_domain" '
    if .name == $name and .domains == [$domain] and .workersDev == false
      and (keys - ["name", "compatibilityDate", "compatibilityFlags", "domains",
        "observability", "workersDev", "previewUrls", "env"]) == []
      and ((.env // {}) | all(.[]; . == {type: "assets"}))
    then del(.env, .domains)
    else error("unexpected Worker settings")
    end
  ' "$payload/$payload_worker_config")" ||
    die "$payload/$payload_worker_config does not deploy $worker_name to $worker_domain with static assets only"

  write_config "$settings"

  # gitea-mq lands batches by fast-forwarding main, possibly several in
  # quick succession, and each landing runs this effect under a shared
  # lock. A run whose commit is no longer main's head must not overwrite a
  # newer deploy; the run for main's head deploys the newer tree. The
  # effect sandbox has no checkout, so main's head comes from the forge.
  main_sha_url="${DEPLOY_DOCS_MAIN_SHA_URL:-https://api.github.com/repos/$repo/commits/main}"
  if ! main_sha="$(curl -fsS -H 'Accept: application/vnd.github+json' "$main_sha_url" | jq -re .sha)"; then
    echo "error: could not resolve main's head commit from ${main_sha_url}" >&2
    exit 1
  fi
  if [[ "$main_sha" != "$rev" ]]; then
    echo "DEPLOY-DOCS-ACTION: superseded (main is ${main_sha})"
    exit 0
  fi

  deploy_msg="Deployed by ${deployed_by} from main at ${commit_short}"
  echo "Deploying to production: ${rev}"
  echo "Deployment message: ${deploy_msg}"
  echo ""

  # `cf deploy` writes a `type == "deploy"` event carrying `version_id` to
  # the file WRANGLER_OUTPUT_FILE_PATH names, the machine-readable channel,
  # with the stdout version line as fallback.
  deploy_ndjson="$tmpdir/cf-deploy.ndjson"
  deploy_stdout="$tmpdir/cf-deploy.stdout"
  : > "$deploy_ndjson"
  : > "$deploy_stdout"
  export WRANGLER_OUTPUT_FILE_PATH="$deploy_ndjson"

  copy_assets "$payload"
  run_cf deploy "$assets_dir" \
      --message "$deploy_msg" \
    | tee "$deploy_stdout"

  unset WRANGLER_OUTPUT_FILE_PATH

  deploy_version_id=""
  if [[ -s "$deploy_ndjson" ]]; then
    deploy_version_id=$(
      jq -rs '
        map(select(type == "object" and (.type // "") == "deploy"))
        | .[0].version_id // empty
      ' "$deploy_ndjson" 2>/dev/null || true
    )
  fi
  if [[ -z "$deploy_version_id" ]]; then
    deploy_version_id=$(
      grep -oiE '(Current Version ID|Worker Version ID|version_id)[[:space:]]*:[[:space:]]*[a-f0-9-]+' \
        "$deploy_stdout" 2>/dev/null \
        | awk '{print $NF}' \
        | head -1 || true
    )
  fi
  if [[ -z "$deploy_version_id" ]]; then
    echo "" >&2
    echo "error: cf exited 0 but produced no Worker Version ID" >&2
    echo "  neither the WRANGLER_OUTPUT_FILE_PATH event log nor cf's stdout" >&2
    echo "  contained a recognizable version_id" >&2
    echo "  raw cf event log: $deploy_ndjson" >&2
    echo "  raw cf stdout:    $deploy_stdout" >&2
    echo "  hints:" >&2
    echo "    - confirm CLOUDFLARE_API_TOKEN and CLOUDFLARE_ACCOUNT_ID are exported by" >&2
    echo "      the caller" >&2
    echo "    - confirm cf was invoked under real node and not bun-fake-node" >&2
    echo "      (see run_cf)" >&2
    exit 1
  fi

  # Cross-check server-side that the new version carries 100% of traffic.
  # The deployments list lags the deploy cf just reported, so a single
  # immediate read can miss a deployment that did persist; poll it within a
  # bounded budget. cf prints the API result, `{deployments: [...]}`, newest
  # first.
  deployments_list_json="$tmpdir/cf-deployments-list.json"
  verify_attempts="${DEPLOY_DOCS_VERIFY_ATTEMPTS:-12}"
  verify_interval="${DEPLOY_DOCS_VERIFY_INTERVAL:-5}"
  listed_percentage=""
  for ((attempt = 1; attempt <= verify_attempts; attempt++)); do
    run_cf workers deployments list --worker "$worker_name" > "$deployments_list_json"
    listed_percentage=$(jq -r --arg vid "$deploy_version_id" '
      [.deployments[]? | (.versions // [])[] | select(.version_id == $vid) | .percentage]
      | max // empty
    ' "$deployments_list_json" 2>/dev/null || true)
    if [[ "$listed_percentage" == 100 ]]; then
      break
    fi
    if ((attempt < verify_attempts)); then
      sleep "$verify_interval"
    fi
  done
  if [[ "$listed_percentage" != 100 ]]; then
    echo "" >&2
    if [[ -z "$listed_percentage" ]]; then
      echo "error: version ${deploy_version_id} is not in the deployments list after ${verify_attempts} reads" >&2
    else
      echo "error: version ${deploy_version_id} is at ${listed_percentage}% in the deployments list after ${verify_attempts} reads, expected 100%" >&2
    fi
    echo "  raw deployments list output: $deployments_list_json" >&2
    exit 1
  fi

  echo ""
  echo "deployed nix-built payload to production"
  echo "  Worker Version ID: ${deploy_version_id}"
  echo "  tag: ${commit_tag}"
  echo "  full SHA: ${rev}"
  echo "  message: ${deploy_msg}"
  echo "  production URL: https://infra.cameronraysmith.net"
  echo "DEPLOY-DOCS-ACTION: deploy (version ${deploy_version_id})"
}

# A run that ends without deploying sets both; the check run then completes
# neutral with them.
neutral_title=""
neutral_summary=""
preview_url=""
report_check_run() {
  local rc=$1
  if [[ "$rc" -eq 0 && -n "$neutral_title" ]]; then
    "$DEPLOY_DOCS_CHECK_RUN" complete --repo "$repo" --id "$check_run_id" \
      --conclusion neutral --title "$neutral_title" --summary "$neutral_summary"
  elif [[ "$rc" -eq 0 ]]; then
    "$DEPLOY_DOCS_CHECK_RUN" complete --repo "$repo" --id "$check_run_id" \
      --conclusion success --title "Docs preview deployed" \
      --summary "Docs preview of ${rev:0:12} for pull request #$pr: $preview_url" \
      --details-url "$preview_url"
  else
    "$DEPLOY_DOCS_CHECK_RUN" complete --repo "$repo" --id "$check_run_id" \
      --conclusion failure --title "Docs preview failed" \
      --summary "Docs preview of ${rev:0:12} failed: ${error:-deploy-docs pull-request exited with status $rc}"
  fi
}

# nixbot may deliver a pull request's events in any order, a merge's
# pull_request_closed before the pull_request of its last push among them,
# and the event payload is a snapshot from delivery time. So the pull
# request's state is read from GitHub itself into pr_state: current, closed
# or superseded (open at another head).
pr_state=""
read_pull_request_state() {
  pr_state="$("$DEPLOY_DOCS_PULL_REQUEST" state --repo "$repo" --number "$pr" --head-sha "$rev")" ||
    die "cannot read the state of pull request #$pr"
  case "$pr_state" in
    current | closed | superseded) ;;
    *) die "unexpected state '$pr_state' of pull request #$pr" ;;
  esac
}

# Runs from the default branch whatever pull request the event is about. The
# pull request contributes data only: its number, head rev, and the docs
# payload nixbot already built for it, located through nixbot's build API and
# realised by store path. Nothing from the pull request is evaluated or run
# while the Cloudflare token is readable; the payload's bytes are untrusted,
# which deploy_preview accounts for. Event effects post no commit status, so
# the outcome is the `docs-preview` check run on the head commit.
pull_request() {
  local docs_attr=checks.x86_64-linux.package-vanixiets-docs-payload
  local build_number is_fork writer who reason build_url build_json build_status attribute attr_status payload

  [[ "${NIXBOT_EVENT_KIND:-}" == pull_request ]] ||
    die "expected a pull_request event, got ${NIXBOT_EVENT_KIND:-none}"
  for var in NIXBOT_API_URL NIXBOT_EVENT_JSON GITHUB_FORGE_TOKEN; do
    [[ -n "${!var:-}" ]] || die "$var is not set"
  done
  pr="${NIXBOT_PR_NUMBER:-}"
  rev="${NIXBOT_PR_HEAD:-}"
  build_number="$(jq -r '.build.number // empty' "$NIXBOT_EVENT_JSON")" ||
    die "cannot read the build number from $NIXBOT_EVENT_JSON"
  if ! [[ "$pr" =~ ^[0-9]+$ && "$rev" =~ ^[0-9a-f]{40}$ && "$build_number" =~ ^[0-9]+$ ]]; then
    die "malformed event (pr=$pr head=$rev build=$build_number)"
  fi

  echo "=== docs-preview (pull request #$pr at ${rev:0:12}, build $build_number) ==="

  check_run_id="$("$DEPLOY_DOCS_CHECK_RUN" create --repo "$repo" --name docs-preview --head-sha "$rev")" || {
    check_run_id=""
    echo "warning: could not create the docs-preview check run" >&2
  }

  # Only a pull request still open at the event's head gets a Preview.
  read_pull_request_state
  if [[ "$pr_state" != current ]]; then
    neutral_title="Docs preview skipped"
    neutral_summary="pull request #$pr is $pr_state; no preview"
    echo "DEPLOY-DOCS-PREVIEW: skipped ($pr_state)"
    exit 0
  fi

  # A head branch in this repository took write access to push, which bots
  # hold without reporting it; a fork's content is previewed with our token
  # only once a writer has acted on or authored the pull request.
  is_fork="$(jq -r '.pullRequest.isFork | if type == "boolean" then . else "invalid" end' "$NIXBOT_EVENT_JSON")" ||
    die "cannot read pullRequest.isFork from $NIXBOT_EVENT_JSON"
  case "$is_fork" in
    false) ;;
    true)
      writer="$(jq -r '
        def level: {none: 0, read: 1, write: 2, admin: 3}[. // "none"] // 0;
        [.actor.permission, .pullRequest.author.permission] | map(level) | max >= 2
      ' "$NIXBOT_EVENT_JSON")" ||
        die "cannot read the actor and author permissions from $NIXBOT_EVENT_JSON"
      if [[ "$writer" != true ]]; then
        who="$(jq -r '
          [{role: "actor", s: .actor}, {role: "author", s: .pullRequest.author}]
          | map(select(.s.name) | "\(.role) \(.s.name): \(.s.permission // "none")")
          | if . == [] then "no actor or author reported" else join(", ") end
        ' "$NIXBOT_EVENT_JSON")" ||
          die "cannot read the actor and author from $NIXBOT_EVENT_JSON"
        reason="pull request #$pr comes from a fork and neither its actor nor its author has write access ($who)"
        neutral_title="Docs preview skipped"
        neutral_summary="Docs preview of ${rev:0:12} skipped: $reason. A maintainer can preview it by adding any label to the pull request."
        echo "skipped: $reason"
        exit 0
      fi
      ;;
    *) die "event has no boolean pullRequest.isFork" ;;
  esac

  # The store path nixbot built for this pull request, by build number from
  # the event: nothing from the pull request is evaluated.
  build_url="$NIXBOT_API_URL/api/repos/github/$repo/builds/$build_number"
  build_json="$(curl -fsS --retry 3 "$build_url")" ||
    die "cannot fetch nixbot build $build_number from $build_url"
  build_status="$(jq -r '.build.status // "missing"' <<<"$build_json")" ||
    die "nixbot build $build_number response is not JSON"
  [[ "$build_status" == succeeded ]] ||
    die "nixbot build $build_number is $build_status, not succeeded"
  attribute="$(jq -c --arg attr "$docs_attr" 'first(.attributes[]? | select(.attr == $attr)) // empty' <<<"$build_json")"
  [[ -n "$attribute" ]] ||
    die "nixbot build $build_number has no attribute $docs_attr"
  attr_status="$(jq -r '.status' <<<"$attribute")"
  case "$attr_status" in
    succeeded | skipped_local) ;;
    *) die "nixbot build $build_number attribute $docs_attr is $attr_status" ;;
  esac
  payload="$(jq -r '.outputs.out // empty' <<<"$attribute")"
  [[ "$payload" =~ ^/nix/store/[0-9a-z]{32}-[^/]+$ ]] ||
    die "nixbot build $build_number attribute $docs_attr has no store path output: $payload"
  nix-store --realise "$payload" >/dev/null ||
    die "cannot realise $payload"

  deploy_preview "pr-$pr" "$payload"

  # A close delivered during the upload has already run its delete, so the
  # Preview just deployed would outlive the pull request. A newer head's run
  # replaces a superseded one under the same name.
  read_pull_request_state
  if [[ "$pr_state" == closed ]]; then
    delete_preview "pr-$pr"
    neutral_title="Docs preview withdrawn"
    neutral_summary="pull request #$pr closed during the upload; Preview pr-$pr deleted"
    echo "DEPLOY-DOCS-PREVIEW: withdrawn (closed during upload)"
  fi
}

# Every pull request's Preview is deleted on close, whether or not one was
# deployed: a fork skip or failed build leaves none, which the API answers
# with error 10025, "Preview not found".
pull_request_closed() {
  [[ "${NIXBOT_EVENT_KIND:-}" == pull_request_closed ]] ||
    die "expected a pull_request_closed event, got ${NIXBOT_EVENT_KIND:-none}"
  pr="${NIXBOT_PR_NUMBER:-}"
  [[ "$pr" =~ ^[0-9]+$ ]] || die "malformed event (pr=$pr)"
  delete_preview "pr-$pr"
}

# With stderr redirected cf is non-interactive, so it reports a failure as
# a JSON line `{"error": {..., "errors": [{"code": ...}]}}` on stderr,
# possibly among plain-text lines. Without --force it asks for confirmation
# and, with no terminal, aborts.
delete_preview() {
  local name=$1 stderr
  stderr="$tmpdir/cf-preview-delete.stderr"
  if run_cf previews delete "$name" --worker "$worker_name" --force 2> "$stderr"; then
    echo "DEPLOY-DOCS-PREVIEW: deleted ($name)"
    return
  fi
  cat "$stderr" >&2
  jq -Rne '[inputs | fromjson? | .error?.errors?[]?.code] | any(. == 10025)' \
    "$stderr" > /dev/null || die "cf previews delete failed for $name"
  echo "DEPLOY-DOCS-PREVIEW: absent ($name)"
}

# cf prints the API results: the versions as an array, the deployments as
# `{deployments: [...]}`. Both are sorted newest first here.
list_versions() {
  local json="$tmpdir/cf-versions-list.json"
  run_cf workers versions list --worker "$worker_name" > "$json"
  jq -r --argjson n "$limit" '
    ["VERSION", "CREATED", "TAG", "MESSAGE"],
    (sort_by(.created_on) | reverse | .[:$n][] | [
      .id,
      .created_on,
      (.annotations["workers/tag"] // "-"),
      (.annotations["workers/message"] // "-")
    ])
    | @tsv
  ' "$json"
}

list_deployments() {
  local json="$tmpdir/cf-deployments-list.json"
  run_cf workers deployments list --worker "$worker_name" > "$json"
  jq -r --argjson n "$limit" '
    ["CREATED", "DEPLOYMENT", "VERSIONS", "MESSAGE"],
    (.deployments | sort_by(.created_on) | reverse | .[:$n][] | [
      .created_on,
      .id,
      ([.versions[]? | "\(.version_id) \(.percentage)%"] | join(", ")),
      (.annotations["workers/message"] // "-")
    ])
    | @tsv
  ' "$json"
}

case "$mode" in
  production) deploy_production ;;
  preview) deploy_preview "$safe_name" "$payload" ;;
  pull-request) pull_request ;;
  pull-request-closed) pull_request_closed ;;
  versions) list_versions ;;
  deployments) list_deployments ;;
  tail)
    run_cf observability tail --worker "$worker_name"
    ;;
esac
