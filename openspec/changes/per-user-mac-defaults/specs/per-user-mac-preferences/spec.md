## ADDED Requirements

### Requirement: Every person on a Mac receives the preference baseline in their own account

Each deploy of a Mac SHALL write the preference baseline into the Mac preferences of every attached account on that Mac, whether or not that account is the admin account or the primary user's, and whether or not anyone is logged in to it, except for each Mac preference that the person's record sets otherwise.

#### Scenario: argentum's three accounts

- **WHEN** argentum is deployed and the Mac preferences of christophersmith, cameron and raquel are read back
- **THEN** each account holds every Mac preference of the preference baseline that its person's record does not set otherwise

#### Scenario: The other Macs

- **WHEN** stibnite, rosegold and blackphos are deployed and every attached account's Mac preferences are read back
- **THEN** janettesmith (rosegold), raquel (blackphos), cameron (rosegold) and crs58 (stibnite, blackphos) each hold the preference baseline, except where their person's record sets otherwise

#### Scenario: A person is attached to a Mac

- **WHEN** a person's account is newly attached to a Mac and that Mac is deployed
- **THEN** the account receives the preference baseline with no other addition to the repository than the attachment

### Requirement: Each person can override any baseline preference through their own record

A person's record SHALL be able to set, for that person, a value of their own for any Mac preference in the preference baseline, including the Dock application list, or mark it as theirs to leave alone; the person's value SHALL replace the baseline's, and an exception recorded for that person on one Mac SHALL replace the person's value on that Mac.

#### Scenario: A person sets their own value

- **WHEN** a person's record sets a baseline Mac preference to a value of their own, or marks it as theirs to leave alone
- **THEN** each deploy writes that value into the person's accounts, or leaves that Mac preference as the person last set it

#### Scenario: Lists are replaced, not combined

- **WHEN** a person's record names a Dock application list of their own, and an exception for one Mac names another
- **THEN** the person's accounts hold exactly the person's list, except on that Mac, where the account holds exactly the exception's list

### Requirement: Each person's Dock application list follows their record

Each deploy of a Mac SHALL write into each attached account the Dock application list its person's record names, which is the shared list unless the record names another.
The shared list SHALL be crs58's Dock application list without the developer tools and administration tools in it, with Google Chrome added.

#### Scenario: crs58 keeps his list

- **WHEN** the Dock application list of crs58 on stibnite or blackphos, or of cameron on argentum or rosegold, is read after a deploy
- **THEN** it is, in order: NeoHtop, WezTerm, Fork, JayJay, Zed, Helium, Zen, Linear, Raindrop.io, Skim, LivePDFviewer, calibre, Zotero, Cyberduck, AgentsView, Claude, TablePlus, Obsidian, Bitwarden, OrbStack, OBS, Element, Discord, zoom.us, WhatsApp, Slack, System Settings

#### Scenario: The shared list

- **WHEN** the Dock application list of christophersmith, raquel or janettesmith is read after their Mac's deploy
- **THEN** it is, in order: Helium, Zen, Google Chrome, Linear, Raindrop.io, Skim, LivePDFviewer, calibre, Zotero, Claude, Obsidian, Bitwarden, OBS, Element, Discord, zoom.us, WhatsApp, Slack, System Settings, which is crs58's list without NeoHtop, WezTerm, Fork, JayJay, Zed, Cyberduck, AgentsView, TablePlus and OrbStack, with Google Chrome added

### Requirement: A person's Dock applications are installed wherever the person works

Each Mac SHALL install, as a Homebrew entry or Mac App Store application, every application in the Dock application list of every person attached to it, and SHALL NOT install an application only because a person attached to another Mac docks it.

#### Scenario: Google Chrome

- **WHEN** the Homebrew entries of the four Macs are read
- **THEN** argentum, rosegold and blackphos, where christophersmith, raquel or janettesmith is attached, install Google Chrome, and stibnite, where only crs58 is attached, does not

#### Scenario: A person docks a new application

- **WHEN** a person's record adds to their Dock application list an application no Mac installs
- **THEN** every Mac that person is attached to installs it at its next deploy, and no other Mac does

### Requirement: No Dock names an application its Mac does not install

A Mac's configuration SHALL be refused before any deploy when the Dock application list of any account attached to it names an application that the Mac's configuration neither installs as a Homebrew entry or Mac App Store application nor receives with macOS.

#### Scenario: An exception names an application one Mac lacks

- **WHEN** an exception recorded for one person on one Mac names, in that person's Dock there, an application that Mac does not install
- **THEN** that Mac's configuration is refused, naming the Mac, the account and the application, where before this capability the Dock would have shown a placeholder

### Requirement: A running Dock shows a changed list without a login

When a deploy changes an account's Dock preferences, the deploy SHALL restart that account's Dock if it is running, and SHALL NOT restart it when they are unchanged.

#### Scenario: A list changes while the person is logged in

- **WHEN** a deploy changes the Dock application list of an account whose person is logged in
- **THEN** that account's Dock restarts during the deploy and shows the new list, and no other account's Dock restarts

#### Scenario: Nothing changed

- **WHEN** a deploy leaves an account's Dock preferences as they were
- **THEN** that account's Dock is not restarted

### Requirement: System-wide Mac settings stay host-wide

The system-wide Mac settings (the login window, automatic installation of macOS updates, and the startup chime) SHALL be written once per Mac and SHALL NOT depend on which accounts are attached to it.

#### Scenario: The system-wide settings are read

- **WHEN** a Mac's system-wide Mac settings are read after a deploy
- **THEN** they hold the same values they held before this capability, on every Mac

### Requirement: crs58's preferences are unchanged by the move

Moving the Mac preferences from the admin account to every person SHALL leave every Mac preference the fleet manages for crs58 on stibnite with the value and type it held before.

#### Scenario: Before and after on stibnite

- **WHEN** crs58's Mac preferences that the fleet manages on stibnite are read before the first deploy with this capability and after it
- **THEN** every one holds the same value with the same type

#### Scenario: The same person's other accounts

- **WHEN** the Mac preferences generated for cameron on argentum and rosegold and for crs58 on blackphos are compared with those generated for them before this capability
- **THEN** they are identical

### Requirement: Mac preferences the fleet does not manage are left alone

A deploy SHALL NOT change a Mac preference that neither the preference baseline nor the person's record manages.

#### Scenario: A person's own unmanaged setting

- **WHEN** a person changes a Mac preference that the fleet does not manage, and their Mac is deployed
- **THEN** the setting keeps the person's value
