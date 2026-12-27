# gh-dash, a GitHub dashboard TUI. Enabling the home-manager module rather than
# listing the package in modules/home/development/tools.nix nix-manages
# $XDG_CONFIG_HOME/gh-dash/config.yml and registers gh-dash as a `gh` extension.
# Without the module, gh-dash writes its own default dump there on first run
# (createConfigFileIfMissing). Keys left unset stay at gh-dash's compiled-in
# defaults.
#
# Split across two aggregates because the tuicr review binding calls `tuicr` and
# `htab`, which only the ai aggregate delivers: every user gets gh-dash itself,
# and the ai user alone gets the binding.
{ lib, ... }:
let
  # keybindings.prs is written as an attribute set keyed by key, so two parts
  # defining bindings merge key by key, and prsKeyed renders it as the list
  # gh-dash reads, in prsOrder, whatever order the parts are imported in.
  prsOrder = [
    "C"
    "m"
    "M"
  ];
  # Imported by both parts; the key makes the module system include it once.
  prsKeyed = {
    key = "vanixiets/gh-dash-prs-keyed";
    options.programs.gh-dash.settings = lib.mkOption {
      apply =
        settings:
        let
          prs = settings.keybindings.prs or null;
          unplaced = lib.subtractLists prsOrder (lib.attrNames prs);
        in
        if prs == null then
          settings
        else if !lib.isAttrs prs then
          throw "programs.gh-dash.settings.keybindings.prs: write bindings as an attribute set keyed by key, not a list, so prsOrder (modules/home/development/gh-dash.nix) orders them"
        else
          lib.throwIf (unplaced != [ ])
            "gh-dash: prs bindings ${lib.concatStringsSep ", " unplaced} have no place in prsOrder (modules/home/development/gh-dash.nix)"
            (
              lib.recursiveUpdate settings {
                keybindings.prs = map (key: { inherit key; } // prs.${key}) (
                  lib.filter (key: prs ? ${key}) prsOrder
                );
              }
            );
    };
  };
in
{
  flake.modules.homeManager = {
    # Landing in this repository is queue-mediated, and gh-dash's built-in `m`
    # cannot express that: MergePR (internal/tui/components/tasks/pr.go) hardcodes
    # `gh pr merge <N> -R <repo>` with no flags. Our default-branch rulesets
    # require nixbot/nix-eval, nixbot/nix-build, nixbot/effects, and the App's
    # gitea-mq, so a fresh PR is BLOCKED. For such a PR gh's canMerge
    # (pkg/cmd/pr/merge in cli/cli) refuses with "add the `--auto` flag", and
    # gh-dash then reports the failure. gitea-mq is also not GitHub's native merge
    # queue, so gh's isMergeQueueEnabled path never fires and `--auto` stays the
    # enqueue signal.
    #
    # Custom bindings are matched before built-ins (internal/tui/ui.go).
    # Therefore `m` shadows the built-in merge with the enqueue that actually
    # works, and `M` covers the registered-stack case, where auto-merge on any
    # member is forbidden and the merge-queue label on the topmost PR is the
    # authorization. Both are non-interactive: one keystroke is a merge
    # authorization.
    #
    # mkDefault on both this set and the tuicr set below keeps them at equal
    # priority so the module system merges them key by key; a plain set here
    # would outrank the mkDefault one and silently drop the review binding.
    development =
      { lib, ... }:
      {
        imports = [ prsKeyed ];

        programs.gh-dash.enable = lib.mkDefault true;

        # A list here replaces gh-dash's compiled-in sections, so the three it
        # ships follow the first. gh-dash prepends `repo:<owner>/<name>` of the
        # checkout it is started in to a filter that names no repo
        # (smartFilteringAtLaunch), so the first section's empty filter lists
        # every pull request of that repository, in any state, by any author.
        programs.gh-dash.settings.prSections = lib.mkDefault [
          {
            title = "All Pull Requests";
            filters = "";
          }
          {
            title = "My Pull Requests";
            filters = "is:open author:@me";
          }
          {
            title = "Needs My Review";
            filters = "is:open review-requested:@me";
          }
          {
            title = "Involved";
            filters = "is:open involves:@me -author:@me";
          }
        ];

        programs.gh-dash.settings.keybindings.prs = lib.mkDefault {
          m = {
            name = "enqueue";
            command = "gh pr merge --auto --rebase --repo {{.RepoName}} {{.PrNumber}}";
          };
          M = {
            name = "enqueue stack";
            command = "gh pr edit --repo {{.RepoName}} {{.PrNumber}} --add-label merge-queue";
          };
        };
      };

    # Review the selected PR in tuicr, in a new herdr tab.
    #
    # A `prs:` binding is templated with RepoName, PrNumber, HeadRefName,
    # BaseRefName, and Author. RepoPath is resolved only through the `repoPaths`
    # mapping, falling back to the repo gh-dash was launched from
    # (resolveTemplateInput, internal/tui/modelUtils.go); with `repoPaths` unset a
    # dashboard row from any other repo leaves it missing, and the template runs
    # under missingkey=error. So the target is the checkout-independent
    # `owner/repo#N` form tuicr accepts (src/app/init.rs).
    #
    # `htab` (modules/home/herdr) is the herdr analogue of `tmux new-window`:
    # it creates the tab, runs the command in it over the socket, and exits, so
    # gh-dash's tea.ExecProcess resumes immediately. The command runs under
    # `$SHELL -c` (internal/shell/shell.go), so it stays free of substitutions
    # fish would read differently.
    #
    # Custom keybindings are matched before built-ins (internal/tui/ui.go), so `C`
    # shadows gh-dash's own checkout binding; Space still checks out.
    ai-gh-dash =
      { lib, config, ... }:
      {
        imports = [ prsKeyed ];

        programs.gh-dash.settings.keybindings.prs = lib.mkIf config.programs.tuicr.enable (
          lib.mkDefault {
            C = {
              name = "code review";
              command = "htab --label PR-{{.PrNumber}} tuicr pr {{.RepoName}}#{{.PrNumber}}";
            };
          }
        );
      };
  };
}
