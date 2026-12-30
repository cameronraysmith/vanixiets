# flake.lib.scheduledSteps: the steps nixbot starts by a repository's own
# schedule that ScheduledStepSilent (modules/nixos/fleet-alert/rules.nix)
# expects to keep running, as
# { repository; schedule; step; longestSilenceHours; }. `repository` is
# owner/name; `schedule` and `step` are the names nixbot shows on the
# repository's page. nixbot forgets a step that its repository renames or
# removes, so this list alone knows that a step is missing.
{
  flake.lib.scheduledSteps = [
    {
      repository = "sciexp/orbifold";
      schedule = "weekly-update";
      step = "weekly-update";
      longestSilenceHours = 180;
    }
  ];
}
