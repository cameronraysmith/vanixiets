set working-directory := '..'

import 'common.just'

[default]
[private]
list:
    @just --list ci

# The credential (`gh auth token`, else sops GITHUB_TOKEN) is checked against the GitHub API
# first: a bad token makes lookups return no updates rather than fail. Keep GITHUB_COM_TOKEN
# (lookups) and RENOVATE_TOKEN (platform) apart; renovate deletes a bare GITHUB_TOKEN
# (lib/workers/global/config/parse/env.ts). The token never goes on argv.
# The default uses the local platform, which cannot write a branch, PR or issue
# (lib/modules/platform/local/index.ts); `false` runs against the real repository and
# mutates it. Cache: .direnv/renovate. LOG_LEVEL set streams renovate's own log
# instead of the summary table.
# Preview renovate's decisions: dry run by default, `just ci renovate false` is real.
renovate dry_run="true":
    #!/usr/bin/env bash
    set -euo pipefail

    repo="cameronraysmith/vanixiets"
    cache_dir="{{ justfile_directory() }}/.direnv/renovate"

    # Credential, in order: the live gh session, then the sops fallback. Neither
    # branch ever emits the value; sops expands it only inside its own shell.
    token=""
    token_source=""
    if command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1; then
      token="$(gh auth token 2>/dev/null || true)"
      token_source="gh auth token"
    fi
    if [ -z "${token}" ]; then
      token="$(sops exec-env secrets/shared.yaml 'printf %s "${GITHUB_TOKEN:-}"' 2>/dev/null || true)"
      token_source="GITHUB_TOKEN from secrets/shared.yaml"
    fi
    if [ -z "${token}" ]; then
      echo "error: no GitHub credential available." >&2
      echo "       Tried 'gh auth token', then GITHUB_TOKEN in secrets/shared.yaml." >&2
      echo "       Fix either one: run 'gh auth login', or restore sops access --" >&2
      echo "       sops cannot decrypt the file (no age key on this machine) or the" >&2
      echo "       key is missing from it; verify with 'just secrets check'." >&2
      echo "       renovate was not started and nothing was written." >&2
      exit 1
    fi

    # Verify before handing it to renovate: a rejected credential must fail here,
    # with its status, not as a warning buried in renovate's JSON output. The
    # header is passed on stdin so the value never appears in any argv.
    status="$(printf 'header = "Authorization: Bearer %s"\n' "${token}" |
      curl --silent --show-error --config - --output /dev/null \
        --write-out '%{http_code}' https://api.github.com/user || true)"
    if [ "${status}" != "200" ]; then
      echo "error: this credential is rejected by GitHub (HTTP ${status:-none})." >&2
      echo "       Source: ${token_source}." >&2
      echo "       Remedies: run 'gh auth login' to refresh the gh session, or fix" >&2
      echo "       GITHUB_TOKEN in secrets/shared.yaml -- its stored value is a gho_" >&2
      echo "       OAuth App token, which dies when gh re-authenticates or revokes." >&2
      echo "       renovate was not started and nothing was written." >&2
      exit 1
    fi
    echo "Credential: ${token_source}; accepted by GitHub (HTTP 200). Value not shown." >&2

    mkdir -p "${cache_dir}"

    if [ "{{ dry_run }}" = "true" ]; then
      echo "Dry run: renovate --platform=local -- lookups only; this platform cannot" >&2
      echo "create branches, commits, PRs or issues. Token is read authority only." >&2
      echo "Cache: ${cache_dir} (gitignored)." >&2

      if [ -n "${LOG_LEVEL:-}" ]; then
        echo "LOG_LEVEL=${LOG_LEVEL} is set: streaming renovate's raw log." >&2
        GITHUB_COM_TOKEN="${token}" \
        RENOVATE_CACHE_DIR="${cache_dir}" \
        LOG_LEVEL="${LOG_LEVEL}" \
          renovate --platform=local
        exit 0
      fi

      json="$(just bun _json-cmd)"
      raw="$(mktemp -t renovate-run.XXXXXX)"
      echo "Raw log: ${raw} (re-run with LOG_LEVEL=debug to stream it instead)." >&2
      GITHUB_COM_TOKEN="${token}" \
      RENOVATE_CACHE_DIR="${cache_dir}" \
      LOG_LEVEL=debug \
      LOG_FORMAT=json \
        renovate --platform=local > "${raw}"

      rows="$(mktemp -t renovate-rows.XXXXXX)"
      "${json}" -r '
        select(.msg == "packageFiles with updates")
        | .config
        | to_entries[]
        | .key as $manager
        | .value[]
        | .deps[]
        | select(.skipReason == null)
        | [ $manager,
            (.depName // .packageName // "?"),
            (.currentValue // .currentDigest // "-"),
            ( if (.updates | length) == 0 then "-"
              else [ .updates[]
                     | ((.newValue // .newDigest // "?") + " (" + (.updateType // "?") + ")") ]
                   | join(", ")
              end )
          ]
        | @tsv
      ' "${raw}" > "${rows}"

      if [ ! -s "${rows}" ]; then
        echo "error: renovate produced no 'packageFiles with updates' record." >&2
        echo "       The run may have failed; inspect ${raw}." >&2
        exit 1
      fi

      echo ""
      echo "== renovate dry run: dependencies seen and updates proposed =="
      awk -F'\t' '
        {
          mgr[NR] = $1; dep[NR] = $2; cur[NR] = $3; prop[NR] = $4; n = NR
          if (length($2) > w1) w1 = length($2)
          if (length($3) > w2) w2 = length($3)
          if ($4 != "-") upd++
          if (!($1 in seen)) { seen[$1] = 1; order[++groups] = $1 }
        }
        END {
          fmt = "  %-" w1 "s  %-" w2 "s  %s\n"
          for (g = 1; g <= groups; g++) {
            printf "\n-- %s --\n", order[g]
            printf fmt, "depName", "currentValue", "proposed"
            for (i = 1; i <= n; i++) if (mgr[i] == order[g]) printf fmt, dep[i], cur[i], prop[i]
          }
          printf "\n%d versioned dependencies, %d with a proposed update.\n", n, upd
        }
      ' "${rows}"
      echo "Nothing was written to the repository."
    else
      if [ ! -t 0 ]; then
        echo "error: a real run requires an interactive terminal for confirmation." >&2
        echo "       Refusing to run non-interactively. Nothing was done." >&2
        exit 1
      fi
      echo "REAL RUN against ${repo} as the owner of the credential above." >&2
      echo "This PUSHES BRANCHES, opens/updates/closes PULL REQUESTS and edits the" >&2
      echo "dependency dashboard issue on the real repository. The hosted Renovate" >&2
      echo "app normally owns this; a local run competes with it." >&2
      printf 'Type the repository slug to proceed (anything else aborts): ' >&2
      read -r confirmation
      if [ "${confirmation}" != "${repo}" ]; then
        echo "Aborted; renovate was not started and nothing was written." >&2
        exit 1
      fi
      RENOVATE_TOKEN="${token}" \
      RENOVATE_CACHE_DIR="${cache_dir}" \
        renovate --platform=github "${repo}"
    fi

# Examples:
#   just ci release --help
#   just ci release info packages/docs
# just ci release packages/docs -- --dry-run
[doc('Run the release flake app with passthrough arguments (modules/apps/release/release.{nix,sh})')]
release *args:
    {{ nix_cmd }} run --no-warn-dirty .#release -- {{ args }}

[arg('dry_run', long='dry-run', value='-- --dry-run')]
[doc("Release a package with semantic-release; --dry-run runs semantic-release's own --dry-run with the production plugins, so GITHUB_TOKEN is still required. Releases otherwise run only in the release-packages effect on pushes to main, which calls the release flake app directly")]
release-package package dry_run="":
    nix run --accept-flake-config .#release -- packages/{{ package }} {{ dry_run }}

# Body lives in modules/apps/cluster/list-packages-json.{nix,sh}.
[doc('List packages in JSON format, as the release-packages effect enumerates them')]
list-packages-json *ARGS:
    @{{ nix_cmd }} run --no-warn-dirty .#list-packages-json -- {{ ARGS }}
