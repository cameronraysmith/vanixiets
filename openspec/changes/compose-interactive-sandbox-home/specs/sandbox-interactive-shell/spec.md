## ADDED Requirements

### Requirement: A person's terminal has his interactive environment

(S1) In a sandbox environment with an interactive sandbox home, a person's terminal SHALL have the home's session variables, his prompt, his shell history tool, his directory jumper, his fuzzy finder, his per-directory environment loader, his editor with its configuration, and his shell aliases.

**Relies on**: A660, A661, A623.

**Discharged by**: the `"platform-append"` mode and its entry file; the shared aggregate lists (C1, C1a).

#### Scenario: A fresh conversation's terminal

- **WHEN** a person opens a terminal in a fresh conversation
- **THEN** his prompt is drawn, `which starship atuin zoxide fzf direnv nvim` resolves each from his home's profile, and `type e` in bash reports an alias of `nvim`

#### Scenario: History without sync

- **WHEN** a person runs commands in his terminal in an environment that holds no history key
- **THEN** his history tool records them locally and never syncs

### Requirement: Agent commands launched non-interactively do not gain the person's environment

(S2) Where the platform launches agent commands as non-interactive shells, an agent command in a sandbox environment with an interactive sandbox home SHALL keep the search path order, the platform launcher, the git author and the environment variables it has in the same environment with an agent-only home.

**Relies on**: A615, A620, A621, A665, which is this requirement's condition: where agent commands run inside the person's interactive shells, it does not apply.

**Discharged by**: the entry file's own test for an interactive shell.

#### Scenario: An agent command after setup

- **WHEN** the platform runs an agent command in a conversation whose person's terminal has his environment
- **THEN** `command -v gh` prints the platform launcher's path, the search path starts as it did before, `$-` holds no `i`, `ATUIN_SESSION` and `STARSHIP_SHELL` are unset, and no session variable of the home appears that was absent before

#### Scenario: The agent strips the startup file's guard

- **WHEN** the platform's agent has removed the non-interactive guard from the shell startup file
- **THEN** an agent command still gains none of the home's session variables, prompt hooks or traps

### Requirement: The shell startup file stays the person's

(S3) The shell startup file SHALL remain a writable regular file after every setup, holding the home's startup line exactly once and every other line unchanged; setup SHALL create the file only when it is absent and SHALL NOT replace or link it.

**Relies on**: A661, A662.

**Discharged by**: the activation step of the `"platform-append"` mode.

#### Scenario: Two setups in one environment

- **WHEN** setup runs twice in one environment whose shell startup file holds lines the platform's agent appended
- **THEN** the file holds the home's startup line once and the agent's lines byte for byte

#### Scenario: A missing startup file

- **WHEN** setup runs where the shell startup file does not exist
- **THEN** it creates the file holding only the home's startup line

### Requirement: The terminal hands over to fish without risking the terminal

(S4) In the Antigravity profile, a person's terminal SHALL start fish at its first prompt, after the shell startup file has run, when fish passes a start probe, and SHALL NOT start it when the opt-out variable is set; once fish has passed the probe, the terminal SHALL exit with fish's status, whatever it is, when fish exits, and it SHALL stay in the configured bash when the probe fails or times out.

**Relies on**: A660, A662.

**Discharged by**: the entry file's one-shot prompt hook, which runs the start probe and hand-over at the first prompt, turned on by the profile's `handOverShell`.

#### Scenario: Fish starts

- **WHEN** a person opens a terminal with the opt-out variable unset
- **THEN** he is at a fish prompt with his prompt, history tool, directory jumper and aliases, and leaving fish with `exit` after a failed command closes the terminal without a message

#### Scenario: Fish does not start

- **WHEN** fish's start probe fails or does not finish in time
- **THEN** the person is at a configured bash prompt with one line saying fish did not start

#### Scenario: The person opts out

- **WHEN** `SANDBOX_NO_FISH=1` is set in the terminal's environment
- **THEN** fish is not started and the person is at a configured bash prompt

#### Scenario: The platform's agent appends to the startup file

- **WHEN** lines after the home's startup line export a variable and add a directory to the search path, and a person opens a terminal
- **THEN** fish has the variable and the directory, no bash prompt is drawn before fish's, and leaving fish closes the terminal with fish's status without starting fish again

#### Scenario: A later line replaces the prompt hook

- **WHEN** a line after the home's startup line assigns the prompt hook outright rather than adding to it
- **THEN** fish is not started and the person is at a configured bash prompt
