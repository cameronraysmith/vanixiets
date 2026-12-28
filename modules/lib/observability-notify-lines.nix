# flake.lib.observabilityNotifyLines: the units whose failure notice also has
# the last line that the failed run wrote, and which lines are allowed. Notices
# go to phones, so a line is allowed only where it holds no secret, no person's
# name and no text of another program or person.
# `reason` says how that is known.
#
# `units` matches the whole name without `.service`, `line` the whole last
# line. A last line that does not match is not sent, and no earlier one.
{
  flake.lib.observabilityNotifyLines = [
    {
      units = "fleet-alert";
      line = "fleet-alert: .+";
      reason = "it names a rule, a signal, a host, a database, a time or a status, and never a query, an answer of the store or an alert's text";
    }
    {
      units = "fleet-deadman";
      line = "fleet-deadman: (R9[.]4: anonymous publish to .+|poll of .+ failed|post failed: .+|external ping failed)";
      reason = "these name a topic, a status or an alert's title; the line with the external watch's answer is left out, because another service writes it";
    }
    {
      units = "greptimedb-schema";
      line = "greptimedb-schema: .+";
      reason = "it names a database or a pipeline and a status; the store's answer stands on a line of its own before it";
    }
    {
      units = "queue-delivery-probe";
      line = "queue-delivery-probe: journalctl exited [0-9]+";
      reason = "it holds nothing but a number";
    }
    {
      units = "zfs-(set|assert)-[a-z0-9-]+";
      line = "cannot (open|set property for) '[^']+': .+";
      reason = "zfs names a dataset of modules/lib/zfs-boot-invariants.nix, which is public, and what is wrong with it";
    }
  ];
}
