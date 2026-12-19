# Brainstorm: state-attachments-without-host-list

tara is no longer attached to galena or scheelite. Two statements in the
main specs named her there, and both became false although the
requirements they illustrate still hold:

- `host-user-attachment-interface`, the scenario "The attachments are
  listed", enumerates every host's attachments.
- `world-assumptions` A121's evidence says the NixOS hosts use the
  decrypted bridge keys of crs58 and tara.

Options considered:
- Replace the enumeration by today's attachments. The next attachment
  change would make it false again.
- State the scenario as the correspondence between the evaluated lists,
  the attachments written in `modules/lib/host-users.nix` and
  `flake.lib.hostsOfAccount`. It then checks what the requirement is
  about and survives a change to who is attached.

Chosen: the scenario without an enumeration, and A121's evidence stated
as the rule that a person's bridge key goes to the hosts attaching that
person, with the observation of which keys are installed today.
