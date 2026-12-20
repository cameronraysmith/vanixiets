#!/usr/bin/env bash
# shellcheck shell=bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: classify-ready

Run from the repository root. Prints every gated check declared
`measured = false` in this working copy (flake.lib.checkSizeDeclarations),
with its runs from the telemetry store on magnetite, read as obs-query does:
this repository's uncached successful runs of at least 1 s in the 30 whole
UTC days before today, the runs fleet-alert's ChecksReadyToClassify judges.

Columns: the check's attribute; its declared class; its run count; the
median of those runs, the median of its newest five and its slowest run, in
seconds; the class the median gives, once it has three runs; whether it is
ready to classify (three runs); and the file and line of its testSizes.checks
entry. Applying a ready row: set the entry's class to the class the median
gives and remove `measured = false`, with the measurement in the commit
message (modules/README.md, Size classes).

Exit status: 0 on a table, 1 when evaluation or the store fails.
EOF
}

case ${1-} in
  -h | --help)
    usage
    exit 0
    ;;
  "") ;;
  *)
    usage >&2
    exit 2
    ;;
esac

# Stock Nix where `nix` may be iets' classic mode, as the justfile's nix_stock.
nix_bin="nix"
if command -v nix-stock >/dev/null; then
  nix_bin="nix-stock"
fi
declared=$("$nix_bin" eval --json --no-warn-dirty .#lib.checkSizeDeclarations)
limits=$("$nix_bin" eval --json --no-warn-dirty .#lib.testSizeLimits)

# The names become an SQL IN list quoted without escaping, as the rule's are.
in_list=$(jq -r '
  [to_entries[] | select(.value.measured == false) | .key]
  | if all(test("^[A-Za-z0-9._+-]+$")) then map("'"'"'\(.)'"'"'") | join(", ")
    else error("a check name needs escaping") end' <<<"$declared")
if [ -z "$in_list" ]; then
  echo "No gated check is declared measured = false."
  exit 0
fi

# The filters of modules/nixos/fleet-alert/rules.nix's sizeRuns.
sql="SELECT attr, count(*) AS runs, median(d) AS median_s, median(CASE WHEN rn <= 5 THEN d END) AS newest_s, max(d) AS slowest_s FROM (SELECT attr, d, row_number() OVER (PARTITION BY attr ORDER BY finished_at DESC) AS rn FROM (SELECT CAST(attr AS STRING) AS attr, CAST(finished_at - started_at AS BIGINT) / 1000000.0 AS d, finished_at FROM ci_attribute WHERE attr IN ($in_list) AND project = 'cameronraysmith/vanixiets' AND status = 'succeeded' AND NOT cached AND finished_at >= date_trunc('day', now()) - INTERVAL '30 days' AND finished_at < date_trunc('day', now()) AND finished_at - started_at >= INTERVAL '1 second') AS runs) AS ranked GROUP BY attr"
answer=$("$OBS_QUERY" sql devloop "$sql")

jq -r --argjson declared "$declared" --argjson limits "$limits" '
  def seconds: if . == null then "-" else (. * 10 | round) / 10 | tostring end;
  def gives($limits):
    if . <= $limits.small then "small" elif . <= $limits.medium then "medium"
    elif . <= $limits.large then "large" elif . <= $limits.enormous then "enormous"
    else "over enormous" end;
  (.output[0].records as $r
   | [$r.rows[] | [$r.schema.column_schemas, .] | transpose | map({key: .[0].name, value: .[1]}) | from_entries]
   | map({key: .attr, value: .}) | from_entries) as $runs
  | ["check", "declared", "runs", "median_s", "newest5_s", "slowest_s", "gives", "ready", "entry"],
    ( $declared | to_entries[] | select(.value.measured == false)
      | .key as $attr | .value as $e | ($runs[$attr] // {runs: 0}) as $m
      | [ $attr, $e.class, ($m.runs | tostring), ($m.median_s | seconds), ($m.newest_s | seconds),
          ($m.slowest_s | seconds),
          (if $m.runs >= 3 then ($m.median_s | gives($limits)) else "-" end),
          (if $m.runs >= 3 then "yes" else "no" end),
          (if $e.line == null then $e.file else "\($e.file):\($e.line)" end) ] )
  | @tsv' <<<"$answer" |
  awk -F '\t' '
    { rows[NR] = $0; for (i = 1; i <= NF; i++) if (length($i) > width[i]) width[i] = length($i) }
    END {
      for (r = 1; r <= NR; r++) {
        n = split(rows[r], cell, "\t")
        line = ""
        for (i = 1; i <= n; i++) line = line (i < n ? sprintf("%-" width[i] "s  ", cell[i]) : cell[i])
        print line
      }
    }'
