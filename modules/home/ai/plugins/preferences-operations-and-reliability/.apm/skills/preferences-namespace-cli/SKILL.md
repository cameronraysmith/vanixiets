---
name: preferences-namespace-cli
description: "Use when Namespace is to be reached through the nsc CLI and gh rather than its MCP server: working with Namespace (namespace.so) GitHub Actions runners, runner profiles, jobs, Remote Builders or workspace concurrency, including whenever the adopting-namespace-runners, debugging-github-actions-jobs or optimizing-namespace-ci skill is in use, or when one of those skills names a Namespace MCP tool or the Namespace MCP server."
---

# Namespace through `nsc` and `gh`

The upstream Namespace skills (`adopting-namespace-runners`, `debugging-github-actions-jobs`, `optimizing-namespace-ci`) collect most of their evidence through Namespace's hosted MCP server and fall back to `gh`, `nsc`, or asking the user.
This skill reaches Namespace through `nsc`, `gh` and the Namespace dashboard only.
Do not install, mount or connect the Namespace MCP server, even though those skills name it and give its URL.
Follow their method and their interpretation limits, and collect each piece of evidence with the command in the table below.

## MCP tool to command

Commands and flags are those of `nsc` 0.0.595; check `nsc <command> --help` when the installed version differs.
Pass `-o json` wherever the table shows it: without a terminal, the plain output of some commands, such as `nsc github profile list` and `nsc volume list`, fails with `open /dev/tty: device not configured`, which is not a permission error.
`<job-id>` is the `job_id` and `<run-id>` the `run_id` of an entry in `nsc github job list -o json`, the GitHub Actions job and workflow run IDs; `<instance-id>` is the runner instance that `nsc github job describe` reports.

| MCP tool | Command |
|---|---|
| `github_job_list` | `nsc github job list --repository <owner/repo> --since 168h --conclusion failure -o json`; also `--running`, `--pending`, `--sender_login`; at most `--max_entries` jobs (default 50), so a list is a sample, not a baseline |
| `github_job_describe` | `nsc github job describe <job-id> -o json`: repository, workflow, status, timestamps, profile and runner instance |
| `github_job_step_list` | No CLI equivalent. GitHub's step list and timings: `gh run view <run-id> --json jobs`, or `gh api --paginate 'repos/<owner>/<repo>/actions/runs/<run-id>/jobs?per_page=100&filter=all'` |
| `github_job_step_logs_fetch` | No CLI equivalent for Namespace's retained step logs. Use GitHub's logs: `gh run view <run-id> --job <job-id> --log-failed` or `--log`; if that prints nothing, `gh api repos/<owner>/<repo>/actions/jobs/<job-id>/logs`. `nsc logs <instance-id> --match_message_regex '<regex>'` returns the instance's logs, not split by step |
| `github_job_instance_describe` | `nsc describe <instance-id> -o json`. If its output names no shutdown reason, report the cause as unknown |
| `instance_oom_events_fetch` | No CLI equivalent. Out-of-memory warnings appear in the dashboard's job view; give the person the job and ask them to read it, or report exit code 137 as a possible, unconfirmed OOM kill |
| `github_job_resource_usage_fetch` | No CLI equivalent for historical CPU, I/O wait, memory and storage series. `nsc top <instance-id>` shows live usage only while the instance runs; the series for a finished job are in the dashboard's job view |
| `github_job_summarize`, `github_job_resource_usage_summarize` | No direct equivalent; the job summary ranking is not available. Approximate with `nsc instance report --start <RFC3339> --end <RFC3339> --repository <owner/repo> --out <file>` (CSV) and aggregate it yourself; `-o json` needs `nsc` 0.0.598 or later |
| `github_job_optimization_find` | No CLI equivalent; the downsizing finder is not available. Point the person to the dashboard's GitHub Actions insights, "Show optimization potential", or derive candidates from the instance report and say they were derived |
| `github_runner_profile_list` | `nsc github profile list -o json` |
| `github_runner_profile_get` | `nsc github profile describe --profile_id <id> -o json`; a field missing from its output does not mean the setting is off |
| `build_list_by_origin`, `build_describe` | `nsc build resolve --github_job <job-id> -o json` |
| `build_steps_get`, `build_step_logs_fetch` | `nsc build logs <build-ref> -o json` (BuildKit's raw JSON, one object per line, all steps); filter by step yourself |
| `workspace_concurrency_get` | `nsc workspace concurrency -o json`; a snapshot of current allocations, so it explains jobs waiting now, not an earlier wait |

The dashboard's job view (GitHub Actions, then the workflow, the run and the job) holds what has no command: Namespace's step logs, resource graphs, OOM warnings and comparison with previous runs.
When a conclusion needs one of these, name the job and the view, and label the conclusion as likely rather than confirmed until the person has read it.
Where a step of an upstream skill says to ask the user for runner profiles or recent jobs, run the `nsc` command above first and ask only for what it cannot return.

## Authentication

`nsc` reads its token from the file named by the `NSC_TOKEN_FILE` environment variable; `nsc auth check-login` exits non-zero when that token does not authenticate.
Do not run `nsc login`, `nsc token create` or any other command that obtains a new credential.
Treat the token as read-only: do not run commands that create, change or delete anything (profiles, instances, tokens, volumes, caches), or `nsc ssh`, `nsc exec-scoped` or `nsc run`; propose such a change to the person instead.
When a read is refused or fails, report the exact command and its error to the person, and do not retry it another way, such as another credential, another tool or scraping the dashboard.
A permission refusal prints `Failed: that's not allowed. You're missing the permission <resource>:<action>.` (for example `github/jobs:list`) and exits non-zero; it means the token lacks that grant, not that Namespace is down, so report it with the named permission.
