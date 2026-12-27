---
description: Long-running, streaming, or later-input-needing commands run as managed background processes captured with tee into logs/, never a bare blocking call; test runs carry a size class, and a run expected to exceed five minutes is announced before it starts.
---

## Long-running commands

A command that will run for a long time, stream output, or need input later belongs in a managed background process, not a blocking foreground call that ties up the turn waiting on it.

The capture itself is absolute and the numeric thresholds are advisory.
Any command expected to run longer than roughly thirty seconds or produce more than roughly ten lines is run as:

    mkdir -p logs/<category> && <command> 2>&1 | tee logs/<category>/<lower-kebab-identifier>-$(date +%Y%m%d-%H%M%S).log

A `tail` or filter may follow the `tee`, never replace it.
A pipeline reports the exit status of its last stage, so piping straight to `tail` has already reported a real lint failure as success in this fleet.
Output exists once, so a discarded portion is unrecoverable and every later question costs a re-run.
A state-mutating command cannot be re-run at all, so the output you discarded is simply gone.
A human cannot `tail -f` a pipeline, so skipping capture silently removes their ability to watch work they delegated.

The `preferences-style-and-conventions` skill's "Log capture and scratch output" section owns where the log files live, how the directory is verified, and which files are kept, archived or deleted.

## Test sizes

What a test's size class allows, and how one is chosen, is in the `preferences-nix-checks-architecture` skill §Test sizes.
Before starting any run expected to exceed 5 minutes, state its expected duration, what it proves that a cheaper run cannot, and what waits on its result.
A subagent returns to its orchestrator with that notice instead of starting the run; an orchestrator gives the notice to the operator before starting it.
