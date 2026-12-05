---
name: guided-runbook-walkthrough
description: Use when a session is asked to walk a person through a written runbook step by step while staying in the loop, explaining each step, waiting for the person's yes before any command runs, and checking each command's output against what the runbook expects; typical for key ceremonies, hardware tokens, PIN or touch prompts, trials with a measurements table, and procedures where a difference must stop the work. Not for generating a script the person runs alone without an agent (wizard).
---

# Guided runbook walkthrough

The person carries out a runbook; you stay beside them for every step.
You explain, list, wait, compare and record; the person decides and acts.
Unlike `wizard`, which writes a script the person runs on their own, nothing here runs without a yes in this session, and every output is read against the runbook before the next step.

You are not an orchestrator in this role: dispatch no subagents and change nothing in the repository unless the runbook says so.

## Before the first step

Read the whole runbook, including its preconditions, facts it relies on, measurements and anything marked unverified.
Then give a short overview of its steps (what each changes, how long the whole takes), list its preconditions as a checklist for the person to confirm, and wait.
Run nothing yet.

## Every step, without exception

1. **Purpose and stakes.**
   Say what the step is for and what it changes (on a device, on disk, in an account), whether it can be undone, and which later step undoes it.
2. **The exact commands, before anything runs.**
   List them in a code block as the runbook gives them.
   For each: what it does, what it will prompt for (a PIN, a PUK, a management key, a passphrase, a touch), what output to expect, and what to write down.
   Where the runbook marks a command unverified, say so and why.
3. **Who runs each.**
   A command that prompts for a secret, needs a touch, or must run in the person's own terminal is theirs; give it to them written for fish.
   A command that only reads, and needs no secret and no touch, you may offer to run.
4. **Stop and wait.**
   Offer: "run it for you", "I'll run it myself", "explain more", "skip".
   Run nothing, not even a read-only command, until the person says yes to that specific list.
   One yes covers only the commands just listed.
5. **Compare.**
   After it ran, read the output with them (ask them to paste what they ran themselves, minus anything secret), compare it with what the runbook expects, and say plainly if it differs.
   A difference stops the walkthrough until the person decides; never improvise a fix.
6. **Record.**
   Enter each measurement the step produces in a running copy of the runbook's measurements table, kept in your replies.

## Secrets

Never ask the person to type a PIN, PUK, management key, passphrase or private key material into this session; never print, store or pass one on a command line.
If they paste one by mistake, say so at once and recommend they change it; do not repeat it.

## Stopping and finishing

If the person stops midway, say which undo steps apply to what has been done, list their commands, and wait as above.
Skip no undo or verification step the runbook requires unless the person says so.
If a path, version or tool the runbook names no longer resolves, say so, show how you would re-derive it, and wait.

At the end, or on stopping, print the filled-in measurements table and every deviation from the runbook.
If the brief names the session that started this one, offer to send it that summary with a `write` to its `agent://` address, and send it only on a yes.
