# flake.lib.observabilityNotifyLines: the units whose failure notice also has
# the last line that the failed run wrote, and which lines are allowed. Notices
# go to phones, so a line is allowed only where it holds no secret, no person's
# name and no text of another program or person.
# `reason` says how that is known.
#
# `units` matches the whole name without `.service`, `line` the whole last
# line. A last line that does not match is not sent, and no earlier one.
{ lib, ... }:
let
  # `lines` maps a message, as the program's source writes it after `prefix`, to
  # the pattern of what it prints; `leftOut` maps the messages that are never
  # sent to the reason. checks.x86_64-linux.otel-collector-config refuses a
  # message of these programs that is in neither.
  listed =
    {
      prefix,
      lines,
      leftOut ? { },
      ...
    }@entry:
    entry
    // {
      inherit leftOut;
      line = "${prefix}(${lib.concatStringsSep "|" (lib.attrValues lines)})";
    };
  rule = "[A-Z][A-Za-z0-9]*";
  query = "(${rule}|the open alerts for agents)";
  databases = "[a-z_]+(, [a-z_]+)*";
  status = "[0-9]{3}";
in
{
  flake.lib.observabilityNotifyLines = [
    (listed {
      units = "fleet-alert";
      prefix = "fleet-alert: ";
      reason = "each line holds only a rule's or a database's name, a status, a number of seconds or the path of failed.log";
      lines = {
        "this run was ended after \${limit}s; none has ended by itself for \${ago}s" =
          "this run was ended after [0-9]+s; none has ended by itself for [0-9]+s";
        "query deadline of \${query_deadline}s reached" = "query deadline of [0-9]+s reached";
        "unknown query language %s for %s" = "unknown query language [a-z]+ for ${query}";
        "the query of %s failed" = "the query of ${query} failed";
        "HTTP %s for the query of %s" = "HTTP ${status} for the query of ${query}";
        "no single records answer with a value column for %s" =
          "no single records answer with a value column for ${query}";
        "the store did not answer queries on %s; its instances are frozen this run" =
          "the store did not answer queries on ${databases}; its instances are frozen this run";
        "the store did not answer queries on %s; the instances on them are frozen" =
          "the store did not answer queries on ${databases}; the instances on them are frozen";
        "$failed_log exists but cannot be read" = "/[A-Za-z0-9/._-]+ exists but cannot be read";
        "heartbeat post failed; none accepted for \${missing}s" =
          "heartbeat post failed; none accepted for [0-9]+s";
        "post deadline of \${post_deadline}s reached; the rest waits for the next run" =
          "post deadline of [0-9]+s reached; the rest waits for the next run";
        "the post of %s failed (HTTP %s)" =
          "the post of ${rule}(, ${rule})* failed [(]HTTP (${status}|none)[)]";
        "posts have waited for \${waited}s" = "posts have waited for [0-9]+s";
        "the transition file could not be written" = "the transition file could not be written";
        "the file of the evaluated span could not be written" =
          "the file of the evaluated span could not be written";
        "no query failed, but these rules were not evaluated: $unjudged" =
          "no query failed, but these rules were not evaluated: (${rule}(, ${rule})*|rules it could not count)";
      };
      leftOut = {
        "no attribution for host label %q" = "the label is text of the store";
      };
    })
    {
      units = "fleet-deadman";
      line = "fleet-deadman: (R9[.]4: anonymous publish to .+|poll of .+ failed|post failed: .+|external ping failed)";
      reason = "these name a topic, a status or an alert's title; the line with the external watch's answer is left out, because another service writes it";
    }
    {
      units = "totum-main-release";
      line = "(the release names the build [0-9a-f]{12}, and ([0-9a-f]{12}|no build) runs|the build [0-9a-f]{12} does not answer|after 20 min the host does not start from the release with the build [0-9a-f]{12})";
      reason = "each line holds only the beginning of a build's SHA-256";
    }
    (listed {
      units = "greptimedb-schema";
      prefix = "greptimedb-schema: ";
      reason = "each line holds only a database's or a pipeline's name, a status or the store's own address; the store's answer stands on a line of its own before it";
      lines = {
        "$2 answered HTTP $1" =
          "(the statement|pipeline [A-Za-z0-9_-]+) on [a-z_]+ answered HTTP ${status}";
        "\${httpUrl}/health did not answer in 60 tries" =
          "http://[0-9.:]+/health did not answer in 60 tries";
        "a statement on the databases failed" = "a statement on the databases failed";
      };
    })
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
