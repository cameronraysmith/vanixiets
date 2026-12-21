## MODIFIED Requirements

### Requirement: The host-onboarding guide lists every generated step with the check that enforces it

One section of the host-onboarding guide SHALL list, in order, the steps a new host needs that no registry field can derive: machine key and vars, bridge files re-encrypted for the new recipient, and regenerated topology files; each SHALL name the check that fails until it is done.
The section SHALL also say that a deploy target's machine key gets no `fleet-deployers` link, and name the check that fails on one.

**Trust boundary**: the list and its checks; not the key material itself.

#### Scenario: A new enabled host's machine key names the deployer group

- **WHEN** a throwaway tree adds an enabled host whose machine key has a `groups/fleet-deployers` link
- **THEN** `sops-correspondence` fails naming that link, and the guide's section says the link is not made and names that check
