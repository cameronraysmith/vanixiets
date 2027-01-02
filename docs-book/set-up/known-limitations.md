# Known limitations

## If you use one of our computers

- **A new Mac by these pages is untried as a whole.** The single steps were checked against the programs that they use, but nobody has followed [Set up a new Mac](set-up-a-new-mac.md) from beginning to end, and nobody has [taken a Mac out](set-up-a-new-mac.md#take-a-mac-out) by its steps.
- **A Mac outside the private network cannot join it yet.** There is no tried way to bring it [its machine key](set-up-a-new-mac.md#join-the-private-network).
- **FileVault does not protect `/nix`**, where Nix keeps all programs and built settings. So nothing secret may lie there.
- **We do not back up your documents.** The repository holds the setup of a Mac, and not what you write on it.
- **Nobody has to approve a change.** What a listed person signs is merged once the checks pass.

## If you run the servers

- **The disks of the rented servers are not encrypted.** A server that waits for a person after each restart would stop checks and alerts meanwhile.
- **Backups are made once a night**, so up to a day of data can be lost. [Backups and restoring](../when-something-is-down/backups-and-restoring.md) lists what is in them.
- **Whoever holds one certificate of the telemetry can send measurements under any computer's name.**
- **New checks for macOS need one of our Macs.** While none that builds is switched on, no change with a new macOS check can be merged.

## If you want to copy this

- **It is the configuration of our own computers, and no template.** A computer installed from an unchanged copy lets us in, because it accepts our login keys.
- **No guide leads to a working fleet of your own yet.** [Keys for your own fleet](../elsewhere/keys-for-your-own-fleet.md) says how far it goes.
- **Macs need Apple silicon**, and the servers are `x86_64-linux` only.
