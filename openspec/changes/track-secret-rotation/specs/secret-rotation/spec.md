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

A secret whose current value was in a secret file at any commit while a removed reader was one of that file's readers SHALL be due, together with the removed reader's name, unless the operator has recorded that the removed reader's key no longer exists, or the removed reader was a classical reader key removed by a re-encryption the operator declared for the post-quantum move after which the file had no classical reader key.

#### Scenario: A personal key was retired without rotating the operator's credentials

- **WHEN** a retired personal key was a reader of an operator credential file while the current value of a secret in it was written, and no record says that key was destroyed
- **THEN** that secret is listed as due, naming the retired key

#### Scenario: The removed reader's key is recorded as destroyed

- **WHEN** the operator records that a removed reader's key was destroyed
- **THEN** no secret is listed as due on account of that reader alone

#### Scenario: Classical reader keys removed by the declared re-encryption

- **WHEN** the operator declares a re-encryption for the post-quantum move that removed every classical reader key of a secret file and renewed its protection
- **THEN** no secret in that file is due on account of those removed reader keys, and each is due only by the post-quantum move's target date if not replaced

#### Scenario: One classical reader key removed while another stays

- **WHEN** a change removes an SSH-derived reader key from a secret file and renews its protection while the recovery key, also classical, still reads it
- **THEN** the secrets in that file are due, naming the removed reader key

### Requirement: Copies of one secret are rotated together

Where the same secret is held in more than one place, the records SHALL name each copy, and a rotation batch that rotates one SHALL list every copy.

#### Scenario: A secret held in an operator credential file and by the build service

- **WHEN** a secret with a copy in an operator credential file and a copy held by the build service is due
- **THEN** its rotation batch lists both copies, and the steps replace both before the old value is revoked

### Requirement: Every reader key has a recorded kind and key custody

Every reader key of every secret file SHALL have a record of its kind, that is whether it is a classical reader key, an SSH-derived reader key, a post-quantum reader key or a hardware-held reader key, of its key custody, and of who holds it.
A reader key without such a record, or a record whose kind contradicts the reader key's public key, SHALL be detected when the change that introduces it is pushed.

#### Scenario: A reader key is added without a record

- **WHEN** a change adds a reader key to the repository's reader rules and records no kind or key custody for it
- **THEN** the change is reported as failing when pushed, naming that reader key

#### Scenario: A classical reader key is recorded as post-quantum

- **WHEN** a change records a classical reader key's kind as post-quantum
- **THEN** the change is reported as failing when pushed, naming that reader key

### Requirement: The operator can see what one stolen key opens

For each reader key whose key custody includes a file on a disk or the password manager, the operator SHALL be able to obtain every secret one copy of that key opens, including every secret opened through another reader key whose private half that key can recover, and the listing SHALL state that key custody is as recorded.

#### Scenario: The operator identity opens the machine keys

- **WHEN** the operator identity's key custody includes a file on a disk, and it can recover the machine keys, which can recover the secrets meant for each host
- **THEN** the listing for the operator identity includes the secrets meant for every host whose machine key it can recover

### Requirement: A value a classical reader key could read stays exposed until it is replaced

A value of a secret that was in a secret file at any commit while a classical reader key or an SSH-derived reader key was one of that file's readers SHALL count as classical-exposed until it is replaced, whatever readers the file has afterwards and whether or not that reader key's private half has been destroyed.
A re-encryption SHALL NOT count as a replacement.

#### Scenario: A secret file is re-encrypted to post-quantum reader keys only

- **WHEN** a secret file whose readers were classical reader keys is re-encrypted so that its only readers are post-quantum reader keys, with no secret in it replaced
- **THEN** every value in it is still classical-exposed, and none has a new last rotation

#### Scenario: The removed classical reader key was destroyed

- **WHEN** a classical reader key that the operator recorded as destroyed was a reader of a secret file while a value in it was written
- **THEN** that value is classical-exposed, though it is not due on account of that removed reader

#### Scenario: A value is replaced after the re-encryption

- **WHEN** a value is replaced in a secret file whose only readers have been post-quantum reader keys since before the replacement
- **THEN** the new value is not classical-exposed

### Requirement: A secret file with any classical reader key is classical

A secret file SHALL count as protected by post-quantum reader keys only when none of its readers is a classical reader key or an SSH-derived reader key; a secret file with readers of both kinds SHALL be listed with its classical reader keys.

#### Scenario: One classical reader key left in a secret file

- **WHEN** a secret file has nine post-quantum reader keys and one classical reader key
- **THEN** every value in it is listed as still readable by a classical reader key, naming that reader key

### Requirement: The post-quantum move is a dated batch whose progress the operator can see

The operator SHALL be able to obtain, for the post-quantum move, how many values are still readable by a classical reader key, re-encrypted but not replaced, replaced, accepted as disclosed, and not secret, each value listed by its risk class and rotation place.
Values held only outside the repository SHALL be listed apart.

#### Scenario: Progress before any reader key is replaced

- **WHEN** the operator asks for the post-quantum move's progress while every reader key is classical
- **THEN** every live value that is not accepted is listed as still readable by a classical reader key, and no value is listed as replaced

### Requirement: The post-quantum move's target date makes its unfinished values due

The post-quantum move SHALL carry a target date, unset until the operator sets it; once that date has passed, every value still readable by a classical reader key or re-encrypted but not replaced SHALL be due.

#### Scenario: The target date passes

- **WHEN** the post-quantum move's target date has passed and a value is re-encrypted but not replaced
- **THEN** that value is due, naming the post-quantum move as the reason, and appears in the rotation batch of its rotation place

#### Scenario: No target date

- **WHEN** the post-quantum move has no target date
- **THEN** its progress is listed, and no value is due on its account

### Requirement: The post-quantum move replaces values in the order of their risk class

Within the post-quantum move, values SHALL be listed for replacement in the order of their risk class: those an outsider can use directly at an issuer, then those that let their holder be believed as the fleet or a person or read other secrets, then those usable only inside the fleet, then those guarding data obtained separately.
Values the operator accepted as disclosed, and values that are not secret, SHALL be listed apart and never be due on the move's account.

#### Scenario: An operator credential and a login password both await replacement

- **WHEN** an operator credential for the forge and a login password are both re-encrypted but not replaced
- **THEN** the operator credential is listed before the login password
