set working-directory := '..'

import 'common.just'

[default]
[private]
list:
    @just --list agents

# Runs openspec init in a sandboxed temp dir; rerun after an llm-agents bump.
[doc('Regenerate the vendored openspec claude assets from the pinned llm-agents input')]
openspec-regen:
    {{ nix_cmd }} run .#openspec-refresh-vendored-artifacts

# Refuses where home-manager already delivers skills (the repo-local tree would
# shadow them); pass --shadow-user-skills to install anyway.
[doc("Materialize this repository's own apm skill packages from the committed lockfile; pass --shadow-user-skills where home-manager already delivers skills")]
install *args:
    {{ nix_cmd }} run .#apm-skills-install -- {{ args }}

# On a home-manager host pass --shadow-user-skills, then remove .agents/skills/.
[doc("Re-resolve the apm skill packages' `#main` pins and rewrite the committed lockfile")]
relock *args:
    {{ nix_cmd }} run .#apm-skills-install -- --relock {{ args }}

# Regenerate pkgs/by-name/apm-skills-compose/skills.json, the committed skill index
# (names, and a `nix hash path` per remote skill) that the compose's tree oracle
# checks. After a deliberate remote ref or apm bump the oracle names each remote
# skill whose hash moved: review those skills' content, run this, review the diff.
# New skill dirs must be git-tracked first. `nix run .#apm-skills-index` prints the
# index without writing it.
[doc("Regenerate pkgs/by-name/apm-skills-compose/skills.json, the committed skill index the compose's tree oracle checks; new skill directories must be git-tracked first")]
skills-index:
    {{ nix_stock }} run .#apm-skills-index -- --write

# Regenerate .claude-plugin/marketplace.json, .github/plugin/marketplace.json and
# skills.sh.json from the apm.yml manifests and the group directories;
# checks.x86_64-linux.skills-marketplace-drift fails
# until the regenerated files are committed. New group directories must be
# git-tracked first.
[doc('Regenerate the committed marketplace files from the apm.yml manifests and the group directories; skills-marketplace-drift fails until they are committed')]
marketplace:
    {{ nix_cmd }} run .#skills-marketplace-write

# Register cameronraysmith/vanixiets from GitHub (default ref main) with apm in an
# isolated HOME and install all 22 groups, remote dependencies included; needs the
# network. Options: --ref REF, --repo OWNER/REPO.
[doc('Install all marketplace groups from GitHub (default ref main) with apm in an isolated HOME; needs the network; options --ref REF, --repo OWNER/REPO')]
marketplace-remote *args:
    {{ nix_cmd }} run .#apm-marketplace-validate -- --remote {{ args }}

# Compose this repo's agent-context-* apm packages into the repo-root AGENTS.md (vanixiets tier only).
context:
    {{ nix_cmd }} run .#apm-context-compile

# Compose every agent-context-* tier (core + vcs + vcs-jj + vanixiets) into the repo-root AGENTS.md.
context-full:
    {{ nix_cmd }} run .#apm-context-compile -- --full

# modules/apps/agent-context-sizes.nix holds the program; the budgets and lists are modules/lib/agent-context.nix.
[doc("Print every fragment's bytes, the total and the budget of each user-level agent context file and of this repository's AGENTS.md; fails when one is over its budget")]
context-sizes:
    @{{ nix_cmd }} run --no-warn-dirty .#agent-context-sizes
