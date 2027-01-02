# Glossary

The words that these pages use, each in the meaning that it has here.

## Computers and networks

| Word | Meaning |
|---|---|
| fleet | All computers that this repository configures. |
| host, hostname | One of these computers, and its name. `<hostname>` stands for it in a command. |
| private network | Our own encrypted network between the computers, made with tinc. Names in it end in `.sciexp.internal`. Commands and files also call it "mesh". |
| tailnet | The network for phones and other devices, made with Headscale and the app Tailscale. It reaches the same internal sites. |
| certificate of our network | The file by which a device trusts our internal sites. |

[What runs where](../computers/what-runs-where.md) has the names of the computers.

## Changes and releases

| Word | Meaning |
|---|---|
| activate | Put a built configuration into effect on a computer. |
| build service | The server that builds and checks every proposed change. Its program is nixbot. |
| binary cache | The store from which computers download what was built already. Its program is niks3. |
| merge queue | The line in which checked changes wait for their way to `main`. |
| release | A signed decision that the computers shall run a certain commit of `main`. |
| follow releases | Take each release without a person at the computer. Computers that do so are called enrolled. |
| hold | A mark on a computer, with a reason, by which it takes no release. |
| generation | One of the states of a computer or a home that Nix keeps, so that you can go back to it. |
| closure | A program or a system with everything that it needs to run. |
| derivation | Nix's exact instructions for one build. |

## Keys and secrets

| Word | Meaning |
|---|---|
| home key | A person's own key on one computer. It opens that person's secrets. |
| machine key | A computer's own key. It opens the secrets made for that computer. |
| root key | A key in an administrator's security key. It opens every secret. |
| recovery key | The key that opens every secret without a security key. |
| release key | A key in a security key with which a release is signed. |
| login key | The SSH key with which a person logs in to a computer. |
| public half, private half | A key has both. The public half encrypts or recognizes, and anybody may see it. The private half opens or signs, and stays where it was made. |
| age, sops | The programs that encrypt our secrets: age with the keys, sops inside a file. |
| vars | The secrets and values that clan makes for a computer, in the folder `vars/`. |
| generator | The description by which clan makes one of them. |
| passkey | The sign-in to a site by a device instead of a password. |

## The configuration

| Word | Meaning |
|---|---|
| Nix | The program that builds everything here from a description. |
| nixpkgs | The collection of packages and of NixOS that we build from. |
| NixOS, nix-darwin | Linux, and macOS, configured with Nix. |
| home-manager | The same for a person's home: programs and their settings. |
| [clan](../computers/what-clan-does-here.md) | The program that joins our computers. |
| flake | A folder with a `flake.nix`, which names its sources and what can be built from them. |
| input, `flake.lock` | A source of the flake, and the file that holds the exact revision of each. |
| flake-parts | The library with which we write the flake in many small files. |
| module | A file that sets options of a configuration. |
| [aspect](../configuration/where-a-setting-goes.md#why-aspect) | One concern, such as the shell or the editor, with its modules for every kind of computer. |
| aggregate | A named set of modules for homes, such as `development`. |
| development shell | The programs for the work in this repository, opened with `nix develop`, or by direnv by itself. |
| check | A test that Nix builds. A change reaches `main` only if the checks pass. |
| [input health](../configuration/repair-a-broken-package.md) | The program that looks whether known faults of packages are still there. |
