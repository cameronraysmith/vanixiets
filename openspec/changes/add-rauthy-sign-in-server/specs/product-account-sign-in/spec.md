## ADDED Requirements

### Requirement: A person signs in without typing anything

A person whose product account has a passkey on the device at hand SHALL be able to sign in to a product by choosing the passkey, without typing an e-mail address or a name.

**Discharged by**: `sign-in-server-interface` requirement `The runtime test signs people in`.

#### Scenario: signing in a second time

- **WHEN** a person signs out of a product and opens it again
- **THEN** choosing the passkey signs them in to the same product account, and nothing was typed

### Requirement: One sign-in serves every app

A person who is signed in SHALL open a further app of the same server without typing or being asked for the passkey, and signing out SHALL end the person's sessions in every app they opened in it.

**Discharged by**: `sign-in-server-interface` requirement `The runtime test signs people in`.
**Trust boundary**: each app has to end its own session when the server's message arrives.

#### Scenario: a second app

- **WHEN** a person signed in at one app opens another
- **THEN** the other has them signed in as the same product account

#### Scenario: signing out

- **WHEN** the person signs out, at the server or at one of the apps
- **THEN** neither app has them signed in, and another person's session goes on

### Requirement: People register themselves where registration is open

Where registration is open, a person SHALL be able to make a product account with their e-mail address and register a passkey through the one-time link they receive. Where it is closed, nobody SHALL be able to register themselves, as long as no administrator has let an upstream provider make product accounts by itself.

**Discharged by**: `sign-in-server-interface` requirements `The settings have safe defaults` and `The runtime test signs people in`.

#### Scenario: registration is open

- **WHEN** a person gives their e-mail address and opens the one-time link sent to it
- **THEN** they register a passkey and can sign in to a product

#### Scenario: registration is closed

- **WHEN** a person opens the address of the registration page
- **THEN** there is no page

#### Scenario: registration is closed and there is an upstream provider

- **WHEN** a person without a product account signs in through an upstream provider that does not make accounts by itself
- **THEN** they are refused, and no product account is made

### Requirement: No product account has a password

No product account SHALL have a password, whether its owner or a product administrator tries to set one. A product administrator can allow passwords again; the change SHALL be found at the server's next start, which is then refused.

**Discharged by**: `sign-in-server-interface` requirements `The first start is part of the server's start` and `The runtime test signs people in`.
**Relies on**: A741.
**Commentary**: the forms for a password stay visible, and what is entered there is refused.

#### Scenario: a person tries

- **WHEN** a person enters a password behind their one-time link, or on their account's page
- **THEN** it is refused

#### Scenario: a product administrator tries

- **WHEN** a product administrator enters a password for somebody else's product account
- **THEN** it is refused

#### Scenario: a product administrator allows passwords

- **WHEN** a product administrator has changed the password policy, and the server starts again
- **THEN** it does not serve anybody until the operator has made passwords impossible again

### Requirement: A passkey protects the account it belongs to

A product account that has a passkey SHALL be reachable only with one of its passkeys, also for a person an upstream provider vouches for.

**Discharged by**: `sign-in-server-interface` requirement `The runtime test signs people in`.
**Relies on**: A742.

#### Scenario: the provider vouches, the passkey is lost

- **WHEN** a person who lost the only passkey of their product account signs in through their upstream provider
- **THEN** they are not signed in

### Requirement: Losing a passkey does not lose the account

A person who lost a passkey SHALL get back into their product account with another passkey of that account, or after a product administrator deleted the lost one: through their upstream provider if they have one, otherwise through a new one-time link. The deletion SHALL be told to the person by e-mail where the server can send mail.

**Discharged by**: `sign-in-server-interface` requirement `The runtime test signs people in`.

#### Scenario: another passkey

- **WHEN** a person has passkeys on two devices and loses one device
- **THEN** the other device signs them in

#### Scenario: a product administrator helps

- **WHEN** a product administrator deletes a person's lost passkey
- **THEN** the person receives an e-mail that says so, and can sign in to the same product account again

### Requirement: Deleted accounts can be deleted again after a restore

After product accounts were restored from an earlier copy, the operator SHALL be able to name every product account that was deleted since that copy was made and is back; after the loss of the host, every one deleted before its last nightly backup run.

**Discharged by**: `sign-in-server-interface` requirements `Deletions are recorded outside the database` and `The restore command says what remains`.
**Commentary**: the record says whether the owner or an administrator deleted it, not which administrator.

#### Scenario: a person closed their account yesterday

- **WHEN** the product accounts are restored from a copy made before that
- **THEN** the operator is shown that this person's product account is back
