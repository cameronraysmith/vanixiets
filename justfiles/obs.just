set working-directory := '..'

import 'common.just'

[default]
[private]
list:
    @just --list obs

# PromQL against magnetite's telemetry store: just obs promql [--table] '<query>' [--start T --end T --step D]
[positional-arguments]
promql *args:
    @{{ nix_cmd }} run --no-warn-dirty .#obs-query -- promql "$@"

# SQL against a database of magnetite's telemetry store: just obs sql <db> [--table] '<sql>'
[positional-arguments]
sql db *args:
    @{{ nix_cmd }} run --no-warn-dirty .#obs-query -- sql "$@"

# List the fleet alerts meant for agents: the open ones, and those that ended in the last day
agent-alerts:
    @{{ nix_cmd }} run --no-warn-dirty .#obs-query -- sql devloop --table "$(cat modules/nixos/fleet-alert/agent-alerts.sql)"

# Read agent traces from Langfuse Cloud, read-only: just obs langfuse [--table] traces|trace|session|search|api ...
[positional-arguments]
langfuse *args:
    @{{ nix_cmd }} run --no-warn-dirty .#langfuse-query -- "$@"
