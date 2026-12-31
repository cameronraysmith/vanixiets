# The text of the alert NixStoreStillFull, which modules/nixos/fleet-alert.nix
# runs as the rule's `say`. The input is {value, now, since, facts}: the share
# of the disk in use, the time, the start of the pending alert, and the
# answers of the rule's `facts` queries, an empty list where there was none.
# When the clean-up's metrics are more than five minutes old, the text says
# that its state is not known.
def number($name): .facts[$name][0].value | if . == null then null else tonumber end;
# Run under TZ=America/New_York.
def clock: strflocaltime("%-I:%M %p ET");
def percent: . * 100 | floor;

. as $in
| (number("written") as $at | $at == null or .now - $at > 300) as $silent
| [ .facts.free[] | {limit: .labels.limit, bytes: (.value | tonumber)} ] as $limits
| ( if $silent or $limits == [] then null else ($limits | min_by(.bytes)) end ) as $tight
| ( if $tight == null then number("disk_free") else $tight.bytes end ) as $bytes
| (.facts.result[0].labels.result // "none") as $result
| (number("ended") // 0) as $ended
| [ "/nix is \(.value | tonumber | percent) % full."
    + ( if $tight == null then ""
        elif $tight.limit == "quota" then " The limiting factor is its own quota."
        else " The limiting factor is the ZFS pool that it shares with everything else on this server." end ),
    ( if $bytes == null then empty else
        "\($bytes / 1e9 | floor) GB are left"
        + ( number("full_in") as $s
            | if $silent or $s == null or $s >= 21600 then ""
              elif $s < 3600 then ", enough for about \($s / 60 | floor) minutes at this rate"
              else ", enough for about \($s / 3600 | floor) hours at this rate" end )
        + "." end ),
    ( if $silent then "The clean-up's state is not known."
      elif $result == "held" then "The clean-up is held back until \(number("held_until") // 0 | clock)."
      elif $result == "waiting" then "The clean-up waits for another collection to end."
      elif $result == "running" then "The clean-up is running."
      elif $result == "none" or $ended < .since - 300 then "No clean-up has started."
      elif $result == "failed" then "The clean-up failed."
      else "It was cleaned, and \(.value | tonumber | percent) % is still in use." end ) ]
| join("\n")
