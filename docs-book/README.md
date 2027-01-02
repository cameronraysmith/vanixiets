<!-- presentation -->

# vanixiets

With vanixiets a small group sets up its Macs and servers from one repository, so that a lost or broken computer can be set up again and a bad change can be taken back.

## What vanixiets is for

A computer that somebody set up by hand is hard to set up again.
Nobody can say a year later which programs and settings it has, or which change broke it.

Here, files say what is on each computer: its programs, its accounts, its services and, encrypted, its secrets.
Whoever wants a change edits a file.
The change is checked and merged, and the servers take it only from a release that a person has signed.
A new Mac is built from the same files as the one before.

What the files do not hold, such as your documents, needs a backup of its own.

## Where to go

- [Something is down](when-something-is-down/index.md): a site, a computer or an alert, or a computer that is lost or stolen.
- [Set up and connect](set-up/index.md): a new Mac, and the way to our servers and sites.
- [Change something](configuration/index.md): a setting or a program, from the edit to the release.
- [People and access](people/index.md): somebody comes or leaves, passkeys, passwords and tokens.
- [Computers and services](computers/index.md): what runs where, and how it is joined.
- [Use it in your own project](elsewhere/index.md): what is of use to others. The repository is the real configuration of our computers, and no template.
- [Reference](reference/index.md): commands, words and credits.

## How it is built

- **Nix** builds every program and every system from the files, and **home-manager** does the same for a home directory.
- The files are modules of **flake-parts**, one for each subject. A file is found by its place under `modules/`, without an entry in a list.
- **clan** joins several computers: it knows which there are, which services each has, and who can open which secret.
- NixOS is the system of the servers, and nix-darwin manages the Macs.

[All commands](reference/all-commands.md) lists what you can type, and the [Glossary](reference/glossary.md) explains the words.
