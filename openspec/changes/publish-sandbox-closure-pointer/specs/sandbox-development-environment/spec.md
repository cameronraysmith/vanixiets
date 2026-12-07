## ADDED Requirements

### Requirement: A first entry at the published commit needs no network transfer

When setup ran from a published commit and the checkout is at that commit, a person's first entry into the development environment in that sandbox environment SHALL complete with no network transfer beyond the checks a binary cache answers without sending a file.

**Relies on**: A670, A673, A674.

**Commentary**: the warm-up is delivered first, without the pointer (design D14, interface R7d): it evaluates the checkout's own development environment and fetches every input from its origin or from a cache the flake's configuration names, so once its job has ended with both parts at status 0 this requirement holds for a checkout at whatever commit the platform cloned, with no published commit involved. The other three requirements of this capability hold without the pointer too: the environment the warm-up prepares is the checkout's own, setup approves nothing and loads nothing for the person, and setup still walks when nothing is published. The pointer's remaining steps are paused pending the measurement of task 5.5, which decides whether taking the inputs from the published manifest is still worth its machinery.

#### Scenario: A person enters the repository after setup

- **WHEN** setup has finished in a sandbox environment whose checkout is at the published commit, and the person gives his approval to the checkout's directory
- **THEN** the development environment loads, and no file is downloaded while it loads

#### Scenario: The person approves while setup's fetching still runs

- **WHEN** the person gives his approval before setup's fetching for the development environment has finished
- **THEN** the development environment loads once that fetching ends, and no file is downloaded twice

### Requirement: The development environment is always the checkout's own

A person's development environment in a sandbox environment SHALL be the one the checkout's own files declare, whatever commit setup ran from, and a difference between the two SHALL show as ordinary loading of the environment, never as an environment declared by another commit.

**Relies on**: A672.

#### Scenario: The checkout is on another branch

- **WHEN** the person moves the checkout to a branch whose development environment differs from the published commit's, and enters the development environment
- **THEN** he gets the branch's development environment, and what setup did not fetch is fetched or built while it loads, visibly

#### Scenario: The lock file is edited

- **WHEN** the checkout's lock file changes after the first entry
- **THEN** the next entry loads the environment the changed lock file declares

### Requirement: Approval stays the person's

Setup SHALL NOT give approval to any directory, and SHALL NOT load the development environment, in a sandbox environment.

#### Scenario: Setup finishes

- **WHEN** setup has finished, including its fetching for the development environment
- **THEN** the checkout's directory is not approved, and the development environment has not been loaded in it

### Requirement: Setup falls back rather than fails

When CI has published nothing setup can use, setup SHALL proceed by the fallback, and the sandbox environment SHALL end with the same home it would have had before this change.

#### Scenario: Nothing is published

- **WHEN** no published commit is announced, or what is announced is no longer served by the binary caches
- **THEN** setup says so in one line, proceeds by the fallback, and activates the home of the default branch's newest commit the caches serve
