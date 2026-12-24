---
name: ci-log-verification
description: Verify CI results by downloading and analyzing complete workflow logs across both CI backends (GitHub Actions and the repository's Nix CI), rather than piecing together fragments via repeated API calls. Use when validating a branch or PR for merge, when a check fails and log evidence is needed, or when triaging which backend a failing check lives on from gh pr checks output.
---

# CI log verification

When validating changes for merge, verify CI results by downloading and analyzing complete workflow logs rather than piecing together fragments via repeated API calls.

## Wait and download

Wait for relevant workflows to complete:

```bash
gh run watch <run_id>
# or poll with: gh run list --branch <branch> --status completed
```

Download the complete logs archive into `logs/<category>/`; the `preferences-style-and-conventions` skill's "Log capture and scratch output" section says how `<category>` is chosen:

```bash
run_id=<run_id>
log_dir=logs/<category>
mkdir -p "$log_dir"
gh api "repos/<owner>/<repo>/actions/runs/${run_id}/logs" > "$log_dir/gha-${run_id}.zip"
unzip -d "$log_dir/gha-${run_id}" "$log_dir/gha-${run_id}.zip"
```

Survey available jobs and steps:

```bash
tree --du -ah "$log_dir/gha-${run_id}"
```

## Unified PR check log retrieval

Given only a pull request number, the unified entry point for discovering which checks ran and where their logs live is `PAGER=cat gh pr checks <N>`.
This command emits one row per check with a direct link, spanning the CI backends a repository uses.
GitHub Actions rows link to `https://github.com/<owner>/<repo>/actions/runs/<run_id>/job/<job_id>`.
Nix CI rows link to a build page on `<ci-host>` and correspond to the Nix CI's evaluation and build status checks, such as `<ci>/nix-eval` and `<ci>/nix-build`; `preferences-nix-ci-cd-integration` explains why evaluation and build report as separate checks.
`<ci>` is the prefix before `/` in the Nix CI's check names as `gh pr checks` shows them; substitute it in the filter below.

Use the JSON output to separate the two categories and drive automation:

```bash
gh pr checks <N> --json name,link \
  | jq -r '.[] | select(.name | test("^<ci>/")) | .link'
gh pr checks <N> --json name,link \
  | jq -r '.[] | select(.link | test("/actions/runs/")) | .link'
```

Route each link to its backend-specific log-download recipe, writing artifacts under one `logs/<category>/` directory (`logs/` is gitignored):

```bash
log_dir=logs/<category>
mkdir -p "$log_dir"

# GitHub Actions — extract <run_id> from the /runs/<run_id>/job/... URL path
run_id=<run_id>
gh api "repos/<owner>/<repo>/actions/runs/${run_id}/logs" > "$log_dir/gha-${run_id}.zip"
unzip -d "$log_dir/gha-${run_id}" "$log_dir/gha-${run_id}.zip"

# Nix CI — take the arguments that name the build from the <ci-host> link,
# and a build identifier to label the log file
build_id=<build_id>
<ci-log-fetch> <build-args> > "$log_dir/nix-ci-${build_id}.log"
```

`<ci-log-fetch> <build-args>` stands for the command the repository supplies to fetch a Nix CI build log, with the arguments that name the build; take the command and its arguments from the repository's documentation.

## Analyze

After download, survey each artifact before dispatching subagents for targeted analysis:

```bash
tree --du -ah "$log_dir/gha-${run_id}"
rg "error:" "$log_dir/nix-ci-${build_id}.log"
```

Dispatch subagent Tasks to analyze specific log files for the problem at hand rather than manually reading large logs inline.
This approach provides a complete, well-organized view of CI results and avoids the antipattern of fragmented API-based log retrieval that never yields a clear picture of what happened.
