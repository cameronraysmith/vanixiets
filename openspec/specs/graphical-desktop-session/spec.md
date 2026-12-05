# graphical-desktop-session Specification

## Purpose

This capability covers a graphical desktop reachable on the machine's own panel with no network involved, which is what travel-readiness amounts to for a laptop.
It governs a stock GNOME session under GDM enabled at system level, complete without GNOME home-manager configuration, and a second selectable niri session with typed home-manager settings; niri's shell assembly remains outside this slice.
The criterion it holds is a rendered greeter and a reached, interactive shell observed at the machine, since a display manager reporting active is compatible with a blank panel and with a session that restart-loops back to the greeter.
Enabling the display manager leaves the stage-1 unlock prompt a stage-1 event, so reaching the desktop still begins with a credential typed before any graphical target starts.
Among the fleet's NixOS hosts pyrite carries this capability; the other laptops run nix-darwin and the servers are headless.

## Requirements

### Requirement: The pyrite host provides a local GNOME desktop under GDM

The pyrite host module SHALL enable a stock GNOME desktop with `services.displayManager.gdm.enable = true` and `services.desktopManager.gnome.enable = true`, the two options nixpkgs seeds into `nixos-generate-config` at `nixos/modules/services/desktop-managers/gnome.nix:250-251`.
The desktop SHALL be system-level: no home-manager desktop configuration is required, because a stock GNOME session takes nothing from the admin user's already-imported home-manager.

#### Scenario: niri is in scope and its shell assembly is not

- **WHEN** what this capability covers is read
- **THEN** niri IS part of it, as a second desktop a person may choose at the login screen
- **AND** niri's Wayland shell assembly — bar, launcher, notification daemon, lock screen, wallpaper, clipboard manager — is NOT

#### Scenario: the two GNOME system options are set

- **WHEN** `nix eval .#nixosConfigurations.pyrite.config.services.displayManager.gdm.enable` and `nix eval .#nixosConfigurations.pyrite.config.services.desktopManager.gnome.enable` are evaluated
- **THEN** both return `true`
- **AND** these are the post-rename option paths at the pinned nixpkgs — not `services.xserver.displayManager.gdm` or `services.xserver.desktopManager.gnome`, which are renamed away — so the eval resolving at all is part of the check

#### Scenario: no home-manager desktop configuration is required

- **WHEN** the admin user cameron's home-manager is imported at the machine level and carries no GNOME desktop module
- **THEN** the GNOME session is nonetheless complete, because `services.desktopManager.gnome.enable` supplies the shell, portals, polkit agent, keyring, dconf, settings daemon, applet, and control center at system level
- **AND** the GNOME side of the desktop is therefore near-zero on the user side, since home-manager carries no GNOME desktop toggle; home-manager now carries desktop configuration for the second desktop only, and that configuration has no effect on the GNOME session

#### Scenario: the machine reaches a graphical login

- **WHEN** the installed machine boots, the LUKS container holding the ZFS root is unlocked at the stage-1 prompt, and boot completes
- **THEN** the GDM greeter renders on the internal Retina panel, and an operator authenticating as cameron with the clan-generated user password (`clan vars get pyrite user-password-cameron/user-password`) reaches an interactive GNOME shell whose Activities overview responds
- **AND** `systemctl is-active display-manager` returning `active` is necessary but NOT sufficient evidence, because GDM reports `active` while `i915` KMS leaves the panel blank on the installed 6.18.37 kernel and while a session restart-loops back to the greeter — so the criterion is discharged only by a rendered greeter plus a reached, interactive shell observed at the machine
- **AND** the check depends on no audio, which is a Non-Goal, and on no network, since the login is local — which is what travel-readiness requires
- **AND** travel-readiness now also depends on a credential typed before the desktop exists, because reaching this login means first passing the stage-1 unlock: the committed clan-vars passphrase, which is the only credential the installed machine carries until D30's post-boot enrollments land, and thereafter an enrolled token seated with its client PIN typed, with the passphrase as fallback
- **AND** that fallback is reached by pressing Enter on an empty PIN at the token prompt rather than by any timeout, so a traveller carrying the passphrase but not the tokens needs that keypress to reach the greeter at all

#### Scenario: enabling GDM does not perturb the stage-1 unlock prompt

- **WHEN** GDM is enabled on a machine whose root is unlocked by a stage-1 initrd prompt against a LUKS container (D1, D11)
- **THEN** the unlock prompt remains a stage-1 initrd event that unlocks the root before any graphical target starts, because `systemd.services.display-manager` is a stage-2 unit ordered after `systemd-user-sessions.service` (`nixos/modules/services/display-managers/gdm.nix:294-300`) and is reached only after the root the prompt gates is mounted
- **AND** GDM enables no plymouth: its only plymouth definition is guarded by `lib.mkIf config.boot.plymouth.enable` (`gdm.nix:313`), so with plymouth off per D11 the console ask-password path `systemd-cryptsetup` uses is unchanged, decidable by `nix eval .#nixosConfigurations.pyrite.config.boot.plymouth.enable` returning `false`
- **AND** the stage-1/stage-2 separation is unaffected by the FIDO2 enrollment, because systemd stage 1 is unconditional since nixpkgs removed scripted stage 1 (`316b009d0df3`), so the initrd's agent stack does not change

### Requirement: The laptop does not suspend itself when nobody is using it

The pyrite host SHALL NOT enter a suspended state on account of inactivity alone, whether the operator is at the login screen or in a desktop session, and whether the machine is running on mains power or on its battery.
A person SHALL remain able to suspend the host deliberately, and the host SHALL continue to blank and lock its panel after a period of inactivity, so that "does not suspend itself" does not mean "stays visible and unlocked".

**Discharged by**: world assumption `A13 — Resuming this laptop from a suspended state is unreliable, and recovering a failed resume requires a person at the machine`, which is what makes an unattended suspend a cost rather than a convenience.

#### Scenario: the requirement reduces exposure, not the risk

- **WHEN** what this requirement achieves against the resume risk is assessed
- **THEN** it is harm reduction and not a repair: it reduces how often the host takes the resume risk, and does not reduce the risk, which remains unexplained and is tracked separately

#### Scenario: Nobody touches the machine at the login screen

- **WHEN** the host has reached its greeter and no person interacts with it for any length of time, on mains power or on battery
- **THEN** the host stays awake and remains reachable over the network, rather than suspending itself and requiring a person to be present to wake it

#### Scenario: Nobody touches the machine during a desktop session

- **WHEN** an operator is logged in to the desktop and stops interacting with it for any length of time, on mains power or on battery
- **THEN** the panel blanks and the session locks after the established period, and the host stays awake

#### Scenario: The operator suspends the machine on purpose

- **WHEN** an operator chooses to suspend the host, from the desktop or from a shell
- **THEN** the host suspends, unchanged by this requirement, and the operator accepts the resume risk knowingly on that occasion

#### Scenario: A person changes the power settings from the desktop's own settings panel

- **WHEN** a person sets an automatic-suspend policy through the desktop's settings panel
- **THEN** that person's choice takes effect over the declared fleet policy, because the fleet deliberately leaves these settings changeable at the machine
- **AND** the declared policy is therefore what the host does absent such a change, not a guarantee about what it does

### Requirement: A person at the panel can choose between two desktops, and the established one is what they get if they do not choose

The pyrite host SHALL offer more than one desktop at its login screen.
The established GNOME desktop SHALL remain registered and selectable at the greeter, and SHALL remain the default for users with no recorded session choice.
A person's own choice SHALL persist across logins for that person alone, and SHALL NOT be overwritten on the host's behalf.
The sign-in and recovery guarantees here exclude the state caused by restarting display-manager while a niri session is live.

#### Scenario: display-manager is restarted while a niri session is live

- **WHEN** display-manager is restarted while a niri session is live
- **THEN** GNOME reachability does not hold (CAM-66), and repair may be required

#### Scenario: the established desktop stays the default so the new one is tried, not imposed

- **WHEN** a second desktop is offered while the established GNOME desktop stays registered, selectable and the default
- **THEN** a newly offered desktop is something a person tries rather than something they are moved to

#### Scenario: two desktops are offered where one was offered before

- **WHEN** a person is at the login screen of a host that offers two desktops
- **THEN** both are presented as choices and the person can sign in to either
- **AND** the choice is presented without anyone having asked for it to be presented, because a login screen that has only one desktop to offer does not offer a choice at all

#### Scenario: a person signs in without choosing

- **WHEN** a person who has never chosen a desktop on this host signs in
- **THEN** they reach the desktop that was established before the second one was offered

#### Scenario: a person's own choice is remembered, and nothing else changes it

- **WHEN** a person chooses a desktop, signs in, and later signs in again
- **THEN** they reach the desktop they chose
- **AND** no other person's choice is altered by that, and no person's recorded choice is replaced on the host's behalf when the host next presents its login screen

#### Scenario: the newly offered desktop is unusable at the panel

- **WHEN** a person signs in to the newly offered desktop and finds it unusable at the machine's own panel, without display-manager having been restarted while niri was live (the CAM-66 exception)
- **THEN** the established desktop is still offered at the next login and still works, so recovering costs a sign-out rather than a repair
- **AND** this remains true without anyone being at the machine having done anything to prepare for it

### Requirement: The operator quits niri before restarting display-manager

The operator MUST quit niri before restarting display-manager and confirm the affected user's niri.service is inactive.

#### Scenario: display-manager is to be restarted where a niri session may be live

- **WHEN** the operator is to restart display-manager on the pyrite host while a niri session may be live
- **THEN** the operator quits niri first and confirms the affected user's niri.service is inactive before restarting display-manager

### Requirement: A newly offered desktop does not suspend the host when nobody is using it

A desktop newly offered at this host's login screen SHALL NOT cause the host to enter a suspended state on account of inactivity alone, whether the host is running on mains power or on its battery.
This SHALL be established for that desktop in its own right, and SHALL NOT be inferred from the fact that another desktop on the same host does not suspend it.
A person SHALL remain able to suspend the host deliberately from the newly offered desktop.

**Discharged by**: world assumption `A13 — Resuming this laptop from a suspended state is unreliable, and recovering a failed resume requires a person at the machine`. A13 is what makes an unattended suspend a cost rather than a convenience, and it applies to every desktop this host offers, not to the one it happened to be written about.

#### Scenario: a property established for one desktop is not one of the host

- **WHEN** the newly offered desktop's not suspending is to be established
- **THEN** it is not inferred from another desktop's not suspending, because a property established for one desktop is a property of that desktop and not of the host

#### Scenario: nobody touches the machine during a session on the newly offered desktop

- **WHEN** a person signs in to the newly offered desktop and stops interacting with the host for any length of time, on mains power or on battery
- **THEN** the host stays awake and remains reachable over the network, rather than suspending itself and requiring a person to be present at the machine to wake it

#### Scenario: the established desktop and the login screen are unaffected

- **WHEN** the second desktop is offered
- **THEN** the established desktop still does not suspend the host on inactivity, and the login screen still does not, exactly as before
- **AND** neither behaves differently on mains power than on battery, in either direction

#### Scenario: the operator suspends the host on purpose from the newly offered desktop

- **WHEN** an operator deliberately chooses to suspend the host from the newly offered desktop, rather than by pressing the physical control that is its wake source
- **THEN** the host suspends, and the operator accepts the resume risk knowingly on that occasion, as they would from any other desktop

#### Scenario: the reason the guarantee had to be re-established is that it did not carry

- **WHEN** the mechanism that keeps one desktop from suspending the host is one that only that desktop runs
- **THEN** a second desktop inherits nothing from it, and stating the guarantee for the host as a whole without checking the second desktop would assert something nobody established

### Requirement: Pressing the host's only wake source neither suspends nor powers off the host

An ordinary press and release of the physical control that is this host's only wake source (A13), while using either a desktop newly offered at this host's login screen or the established GNOME desktop session, SHALL NOT suspend or power off the host. That control SHALL remain a wake source; preventing an accidental suspend SHALL NOT prevent a person from waking the host after a deliberate one.

**Discharged by**: world assumption `A13 — Resuming this laptop from a suspended state is unreliable, and recovering a failed resume requires a person at the machine`.

#### Scenario: a person presses the host's only wake source while the host is awake

- **WHEN** a person makes an ordinary press and release of the physical control that is this host's only wake source while using either the newly offered desktop or the established GNOME desktop session
- **THEN** the host neither suspends nor powers off, and the desktop remains usable
- **AND** a person can still deliberately suspend the host from that desktop and use that same wake source afterwards, without any promise that this unreliable host will successfully resume

### Requirement: A desktop is not offered until the settings it will start with have been checked by the program that will start it

Where this host generates the settings a desktop starts with, those settings SHALL be checked before the desktop is offered, and SHALL be checked by the very program that will start the desktop rather than by another copy or another version of it.
Every file those settings draw in SHALL be fixed at the time of the check and unchangeable afterwards, so that what was checked is what is used.

#### Scenario: settings that would be rejected are caught before anyone can select the desktop

- **WHEN** settings are generated for a desktop and the program that starts that desktop would reject them
- **THEN** the rejection surfaces while the host's configuration is being prepared, not at the moment a person selects the desktop at the login screen
- **AND** the failure is therefore recoverable from anywhere, rather than only by a person standing at the machine

#### Scenario: the checking program and the running program are the same

- **WHEN** settings are checked and the desktop is later started
- **THEN** the program that performed the check and the program that starts the desktop are the same one
- **AND** a check performed by a different copy would be a guarantee that looks present and is hollow, so it does not count as having checked

#### Scenario: a drawn-in file cannot change after the check

- **WHEN** the settings draw in a further file
- **THEN** that file is fixed at the time of the check and cannot be altered afterwards
- **AND** a file that could be altered afterwards would mean the settings in force are not the settings that were checked, however well the check went

## Verification follow-up (non-normative)

The two-desktop requirement and unusable-desktop recovery scenario were **amended after the demonstrated counterexample**, by spec-owner decision (CAM-63 task 9.4).
Narrowed: unconditional reachability regardless of earlier sessions, and only recovery WHEN, to exclude restarting display-manager while niri is live.
Retained: GNOME registration/selectability, default for no recorded choice, per-user persistence/no host overwrite, and unchanged recovery THEN/AND outside that exception.
This corrects a promise of upstream behavior no configuration of ours supplies: niri v26.04 lacks GNOME 50.1's leader-death bridge, not an available configuration fix we omitted.
**[CAM-66](https://linear.app/cameronraysmith/issue/CAM-66)** tracks the excluded, unrepaired case; [incident and exact-pin sources](../../changes/archive/2026-09-10-pyrite-niri-second-session/known-limitations.md#verification-lesson-and-decided-undischarged-requirement) retain the original counterexample and historical FAIL.
Final [verification §9.12](../../changes/archive/2026-09-10-pyrite-niri-second-session/verify.md#912-final-operator-dispositions-and-independent-archive-ready-verdict) is PASS WITH WARNINGS: **8.2 no-history is a source-read-only method limitation**, not discharged by evaluation; remembered choice is discharged; **8.3/8.4/8.5 evaluation, not observation; 8.6 declined under CAM-59; 8.7 physical tests with same-boot positive/negative controls and whole-boot 1/1**.
The operator declined deleting their real AccountsService preference; a disposable no-history account is the safe future observation.
These behavioral dispositions do not discharge the missing named-S formal obligations; [V-interface and V-vocabulary follow-ups](../../changes/archive/2026-09-10-pyrite-niri-second-session/retrospective.md#6-promote-candidates--long-term-learning) remain open.
