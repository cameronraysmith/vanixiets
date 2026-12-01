## MODIFIED Requirements

### Requirement: The fleet sets no Helium extension or debugger policy

The fleet's configuration SHALL install no configuration profile carrying Chromium policy, and the defaults it writes for the `net.imput.helium` domain, at user or system level, SHALL carry none of the Chromium policy keys `ExtensionInstallForcelist`, `ExtensionInstallBlocklist`, `ExtensionInstallAllowlist`, `ExtensionSettings`, `DeveloperToolsAvailability` or `DisableScreenshots`.
Non-policy defaults, such as Helium's `SUAutomaticallyUpdate` written by `modules/home/mac-defaults/app-prefs.nix`, are outside it.

#### Scenario: A darwin host's configuration is evaluated

- **WHEN** a darwin host's configuration and the Home Manager configurations it embeds are evaluated
- **THEN** no configuration profile carrying Chromium policy is declared, and no defaults declared for `net.imput.helium` contain any of the listed keys
