## ADDED Requirements

### Requirement: Every secret has a rotation interval or the events that make it due

Every secret the repository holds, and every secret outside it that the fleet's services or the operator's tooling read, SHALL have a rotation place, a rotation interval or a stated set of events that make it due, and, when it is issued, its issuer.
A secret without them, or a record of one that names no secret, SHALL be detected when the change that introduces it is pushed.

#### Scenario: A secret is added without a rotation record

- **WHEN** a change adds a secret to a secret file and records no rotation place, interval or events for it
- **THEN** the change is reported as failing when pushed, naming that secret

#### Scenario: A secret is removed and its record stays

- **WHEN** a change deletes a secret and keeps the record that described it
- **THEN** the change is reported as failing when pushed, naming the record

#### Scenario: A memorized password

- **WHEN** the operator reads the record of a person's login password
- **THEN** it names no rotation interval and lists only the events that make it due, among them evidence of its exposure

### Requirement: A secret's last rotation is taken from the repository's history

The last rotation of a secret SHALL be the time its current value was first written to the repository, taken from the repository's history and the secret file's own records, and SHALL NOT be entered by a person.
Changing a secret file's readers, or renewing a secret file's protection without changing its secrets, SHALL NOT change the last rotation of any secret in it.

#### Scenario: A value is replaced

- **WHEN** the operator replaces one secret in a secret file that holds several
- **THEN** that secret's last rotation becomes the time of the replacement, and every other secret in the file keeps its own

#### Scenario: Readers are narrowed

- **WHEN** a reader is removed from a secret file and the file's protection is renewed, with no secret changed
- **THEN** no secret in the file has a new last rotation

#### Scenario: A secret file is brought in from another repository

- **WHEN** a secret file is committed for the first time with secrets written earlier elsewhere
- **THEN** each secret's last rotation is the time the secret file records for its writing, not the time of the commit

### Requirement: The operator can list what is due, in rotation batches by rotation place

On any day, the operator SHALL be able to obtain the secrets that are due on that day or overdue, grouped into one rotation batch per rotation place, each giving the steps to rotate its secrets in an order under which every consumer holds the new value before the old one is revoked wherever the issuer allows two values at once.

#### Scenario: Two secrets from one issuer are due

- **WHEN** two secrets issued by the same issuer, which allows two values at once, are due on the same day
- **THEN** they appear in one rotation batch, and each one's steps issue the new value and deploy its consumers before revoking the old value

#### Scenario: An authority is due

- **WHEN** an authority's key is due
- **THEN** its rotation batch has the hosts trust the new authority beside the old one before any key it vouches for is replaced, and lists those keys after it

### Requirement: Generated secrets are batched by the hosts that receive them

Secrets the fleet generates itself SHALL be grouped by the hosts that must be deployed to receive them, so that one deploy per group of hosts completes the rotation batch.

#### Scenario: Two generated secrets of one host are due

- **WHEN** two secrets the fleet generates for one host alone are due
- **THEN** they appear in one rotation batch whose steps end with a single deploy of that host

### Requirement: A value a removed reader still holds is due

A secret whose current value was in a secret file at any commit while a removed reader was one of that file's readers SHALL be due, together with the removed reader's name, unless the operator has recorded that the removed reader's key no longer exists.

#### Scenario: A personal key was retired without rotating the operator's credentials

- **WHEN** a retired personal key was a reader of an operator credential file while the current value of a secret in it was written, and no record says that key was destroyed
- **THEN** that secret is listed as due, naming the retired key

#### Scenario: The removed reader's key is recorded as destroyed

- **WHEN** the operator records that a removed reader's key was destroyed
- **THEN** no secret is listed as due on account of that reader alone

### Requirement: Copies of one secret are rotated together

Where the same secret is held in more than one place, the records SHALL name each copy, and a rotation batch that rotates one SHALL list every copy.

#### Scenario: A secret held in an operator credential file and by the build service

- **WHEN** a secret with a copy in an operator credential file and a copy held by the build service is due
- **THEN** its rotation batch lists both copies, and the steps replace both before the old value is revoked
