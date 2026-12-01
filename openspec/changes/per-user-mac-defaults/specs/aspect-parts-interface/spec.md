## MODIFIED Requirements

### Requirement: A file adding to base, ai or an existing part, or an unlisted part, fails a small check

`checks.x86_64-linux.structure-aspect-parts` SHALL fail, naming each violation, when an aspect is defined outside its list file, a listed part is defined outside its own file (or a multi-file part outside its listed files), or a `base-` or `ai-` module is in no list. This relies on A375.

Trust boundary: definition sites and listing only; not whether a part belongs, nor any derivation.

#### Scenario: The check's form and size

- **WHEN** `modules/checks/structure/aspect-parts.nix` and `testSizes.checks.structure-aspect-parts` are read
- **THEN** the check is `self.lib.mkStructuralCheck` with `expected = [ ]` under a literal name, it reads the modules only in its value, its size is `{ class = "small"; measured = false; }`, `ai-skills` and `ai-skills-compose` are exempt from the listing rule because `ai-capabilities` imports them, and the only multi-file part it lists is `ai-claude-code` (`modules/home/ai/claude-code/{default,ccstatusline-settings,hooks,mcp-servers,wrappers}.nix`); `base-system-defaults` is a single-file part defined in `modules/darwin/system-defaults.nix`

#### Scenario: A file assigns into base directly

- **WHEN** a throwaway tree adds a file assigning `flake.modules.nixos.base = { }`
- **THEN** `structure-aspect-parts` fails naming that file

#### Scenario: A part is in no list

- **WHEN** a throwaway tree removes `base-zram-swap` from `flake.lib.nixosBaseParts`, or adds `flake.modules.darwin.base-unlisted = { }`
- **THEN** `structure-aspect-parts` fails naming `base-zram-swap`, or `base-unlisted`

#### Scenario: A second file assigns into an existing part

- **WHEN** a throwaway tree adds a file assigning `flake.modules.nixos.base-zram-swap = { }`, or a second file assigning into `flake.modules.darwin.base-system-defaults`
- **THEN** `structure-aspect-parts` fails naming that file and the part

#### Scenario: The key set is read

- **WHEN** `nix eval .#checks.x86_64-linux --apply builtins.attrNames` runs
- **THEN** it lists `structure-aspect-parts` without evaluating any module the check reads
