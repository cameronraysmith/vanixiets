# The daily scores of the commit titles on main, for devloop.commit_title.
#
# The program is the followed repository's own (its
# pkgs/by-name/monorepo-tools), which this flake cannot name as an input. The job
# builds it from the one commit `programCommit` and never from the newest main:
# it runs unattended with the user's omp credentials, so its code has to be
# part of the signed release that installs the job. What the job fetches is only
# data to score.
#
# It runs in a clone of its own and changes nothing in the user's checkout, from
# which it only fetches `refs/remotes/origin/main`. That repository is private,
# and the user's credentials for GitHub need an unlocked agent or keychain. So the
# job reads main as the user fetched it last, and needs no credential but omp's,
# which lies in the user's home.
#
# It is a daemon that runs as the user, not an agent of the desktop session,
# because the host probe reads `system/<label>` only: a run that fails is
# reported by LaunchdJobFailed until a later run succeeds, and one that is not
# loaded by LaunchdJobNotRunning (launchdLabels in the collector's schema.nix).
{ config, ... }:
let
  inherit (config.flake.lib) devloopCollection fleetConvergence;
in
{
  flake.modules.darwin."machines/darwin/stibnite" =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      # PINNED: the commit of the followed repository whose
      # commits-title-record the job runs. It is updated by hand when the program
      # or the list of members that it knows changes, to a commit that has
      # landed on main; the job fails for one that main does not contain.
      programCommit = "d1a04dfbd66fcac27b37d0bf1f42fadfbbed4190";

      user = config.system.primaryUser;
      inherit (config.users.users.${user}) home;
      stateDir = "${home}/.local/state/commit-title-record";
      record = pkgs.writeShellApplication {
        name = "commit-title-record";
        runtimeInputs = [
          config.nix.package
          pkgs.coreutils
          pkgs.git
        ];
        text = ''
          source=${lib.escapeShellArg "${home}/projects/${fleetConvergence.built.slug}"}
          state=${lib.escapeShellArg stateDir}
          clone=$state/repository
          mkdir -p "$state"
          [ -e "$clone/.git" ] || git init -q "$clone"
          cd "$clone"

          program=${programCommit}
          titles() {
            local since=()
            # Without a state the first run reads two days: each day that
            # arrives is judged by CommitTitlesUnidiomatic.
            [ -s "$state/commit-title" ] || since=(--since "2 days ago")
            nix --log-format raw run "git+file://$clone?rev=$program#commits-title-record" -- \
              ${lib.escapeShellArg devloopCollection.commitTitleFile} "$state/commit-title" "''${since[@]}"
          }
          attempt() {
            git fetch -q --no-tags "$source" +refs/remotes/origin/main:refs/remotes/origin/main || return 1
            git merge-base --is-ancestor "$program" refs/remotes/origin/main || {
              echo "REFUSED: main does not contain the pinned commit $program, so its program is not run" >&2
              return 1
            }
            titles
          }

          # A Mac that has just woken has no network yet, and the model can be
          # away for a while. The next attempt scores what the last one left.
          for pause in 300 900 0; do
            if attempt; then exit 0; fi
            sleep "$pause"
          done
          exit 1
        '';
      };
    in
    {
      launchd.daemons.commit-title-record = {
        command = lib.getExe record;
        environment = {
          HOME = home;
          # omp is the user's own, with the user's credentials.
          PATH = "/etc/profiles/per-user/${user}/bin:/usr/bin:/bin";
        };
        serviceConfig = {
          UserName = user;
          ProcessType = "Background";
          LowPriorityIO = true;
          # Local time; launchd runs it at wake when the Mac slept.
          StartCalendarInterval = [
            {
              Hour = 7;
              Minute = 30;
            }
          ];
          StandardOutPath = "${home}/Library/Logs/commit-title-record.log";
          StandardErrorPath = "${home}/Library/Logs/commit-title-record.log";
        };
      };
      vanixiets.otelCollector.devloopRecordFiles.commit-title = {
        file = devloopCollection.commitTitleFile;
        table = "commit_title";
      };
    };
}
