# The host names deploy-record-append takes, as an extended regular expression:
# what NixOS admits for networking.hostName. modules/system/deploy-record.nix
# reads it to refuse any other name at evaluation, since a refused line would
# fail the activation that writes it.
"[A-Za-z0-9]([A-Za-z0-9_-]{0,61}[A-Za-z0-9])?"
