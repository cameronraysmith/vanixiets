# Two-phase migration pattern

From a hand-written CI matrix to nix-native CI, in four commits.
The repository works after each, and `ci-build-category.sh` stands for whatever script builds the matrix in yours.

1. **Phase 1.** Make every validation a flake check, then replace the matrix and its script with one nix-fast-build step.
2. **Archive.** Move the superseded script and workflows to `.github/deprecated/`, or delete them.
3. **Phase 2.** Enable the repository in nixbot first, so that the statuses exist; then add a `nixbot.toml` where the defaults do not suit, and require the statuses.
4. **Clean up.** Remove the check job from GitHub Actions once the nixbot statuses gate merges.

## Phase 1

A matrix that runs `nix flake check` and then builds the same outputs again by category does the work twice, and its script changes with every new output.
nix-fast-build finds the attributes itself:

```yaml
- name: nix-fast-build
  run: |
    nix-fast-build \
      --flake ".#checks.$(nix eval --impure --raw --expr 'builtins.currentSystem')" \
      --skip-cached \
      --no-nom \
      --eval-workers "$EVAL_WORKERS" \
      --eval-max-memory-size "$EVAL_MAX_MEMORY_MIB" \
      --result-format junit \
      --result-file results.xml
- name: upload results
  if: always()
  uses: actions/upload-artifact@v4
  with:
    name: junit-results
    path: results.xml
```

Set the two evaluation variables from a measurement on a machine like the runner, never on a host that is running CI, as `SKILL.md`, "Workers and memory", describes.

Before phase 2, compare the results with the old CI.
A difference is a check that never reached the flake, or one that was defined twice.

## Phase 2

It needs a running nixbot with access to the forge; [nixbot-configuration.md](nixbot-configuration.md) covers setting it up, enabling the repository, restricting it to one system and gating merges.
Go on when nixbot has posted `nixbot/nix-eval` and `nixbot/nix-build` on a test pull request.

## What stays in GitHub Actions

- Effects whose target is GitHub or a registry (`SKILL.md`, "Effect execution strategies").
- A fast-forward check, where no merge queue lands pull requests.
- Pull requests that update the lock file, unless a scheduled effect makes them; nixbot checks the result like any other.
- Labelling, triage and notifications.

## Variations

- **Container images.** Building the image is a check; pushing it is an effect.
- **nix-darwin.** `SKILL.md`, "Pipeline architecture for multi-system repositories", has the choices for a system the CI host cannot build.
- **Several languages.** They may move at different times; browser tests and others that need tools outside Nix come last or stay.

Across repositories, start with the most complex one, or with the one that defines the CI service, because it exercises the whole pattern.
A small repository whose CI is a single `nix flake check` gains least and can come last.
