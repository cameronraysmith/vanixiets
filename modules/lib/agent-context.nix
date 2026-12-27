# flake.lib.agentContext: the agent context files, each with its budget in
# bytes and its instruction fragments in order, each named <package>/<file
# name without .instructions.md>, the package by its key in `packages`. A
# commit that raises a budget says what was added and why every session must
# load it, rather than a README or a skill holding it.
{ lib, ... }:
let
  # Reviewable order: tier, then file name within each tier. Listing the
  # fragments rather than globbing makes adding one a deliberate act.
  fragments = [
    "core/010-context-composition"
    "core/020-session-protocol"
    "core/030-development-guidelines"
    "core/040-temporal-provenance-awareness"
    "core/050-operating-principles"
    "core/060-communication-head"
    "core/060-communication-tail"
    "core/070-compositional-architecture-and-type-discipline"
    "core/080-code-comments"
    "core/090-scope-discipline"
    "core/100-orchestrator-mode"
    "core/110-long-running-commands"
    "core/120-subagent-dispatch-contract"
    "core/140-agent-teams"
    "vcs/010-dispatch-unit-and-version-control-mode"
    "vcs/020-commit-behavior-override"
    "vcs/030-stacked-landing-protocol"
    "jj/010-dispatch-protocol-jj-mode"
    "jj/020-making-changes-in-jj-managed-or-colocated-repos"
    "jj/030-working-copy-hazards"
    "jj/040-worktree-interop-and-external-frameworks"
  ];

  jjFragments = lib.filter (lib.hasPrefix "jj/") fragments;

  # Whole fragments that fit under Antigravity's cap: those that protect
  # shared state, files or another person's decision, which come first, and the
  # dispatch contract. The version-control ones are never left out where
  # version control applies.
  geminiFragments =
    jj:
    [ "core/050-operating-principles" ]
    ++ lib.filter (lib.hasPrefix "vcs/") fragments
    ++ jj
    ++ [
      "core/030-development-guidelines"
      "core/120-subagent-dispatch-contract"
      "core/060-communication-head"
      "core/090-scope-discipline"
    ];

  # The user-level files programs.agents-md writes, and pi's `context`.
  surfaces = {
    claude = {
      budget = 36000;
      inherit fragments;
    };
    codex = {
      budget = 36000;
      inherit fragments;
    };
    crush = {
      budget = 36000;
      inherit fragments;
    };
    droid = {
      budget = 36000;
      inherit fragments;
    };
    gemini = {
      # Nearly full on workstations: an addition needs a removal, not a larger
      # budget. The first candidate is the two `inquiry-case:` sentences of
      # core/050, which are a rule: only its owner removes it.
      budget = 21600;
      # https://antigravity.google/docs/rules/
      cap = {
        harness = "Antigravity";
        bytes = 24000;
      };
      fragments = geminiFragments jjFragments;
    };
    hermes = {
      budget = 36000;
      inherit fragments;
    };
    omp = {
      budget = 36000;
      inherit fragments;
    };
    opencode = {
      budget = 36000;
      inherit fragments;
    };
    pi = {
      budget = 36000;
      inherit fragments;
    };
  };

  # The repository's AGENTS.md, as apm-context-compile composes it from the
  # fragments of the `repository` package alone.
  repository = {
    # Nearly full: an addition needs a removal, not a larger budget. First to
    # go: the lines of 10-repository-overview that describe the tree.
    budget = 20000;
  };

  withDeclaration =
    entry:
    let
      position = builtins.unsafeGetAttrPos "budget" entry;
    in
    entry
    // {
      declaredAt = "${lib.removePrefix "${toString ../..}/" position.file}:${toString position.line}";
    };
in
{
  flake.lib.agentContext = {
    inherit fragments;
    packages = {
      core = "agent-context-core";
      vcs = "agent-context-vcs";
      jj = "agent-context-vcs-jj";
      repository = "agent-context-vanixiets";
    };
    surfaces = lib.mapAttrs (_: withDeclaration) surfaces;
    # <profile>.<surface>: the list that replaces the surface's `fragments` in
    # a home whose programs.agents-md.profile is <profile>.
    profiles = {
      # Its checkout is a plain git clone, with no jj working copy to protect.
      antigravity.gemini = geminiFragments [ ];
    };
    repository = withDeclaration repository;
    # Each { head; tail; } divides one former fragment; a list that names the
    # tail names the head before it.
    splits = [
      {
        head = "core/060-communication-head";
        tail = "core/060-communication-tail";
      }
    ];
  };
}
