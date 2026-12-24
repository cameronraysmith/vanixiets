# Nix-native effects

nixbot runs effects as Hercules CI does, and [hercules-ci-effects](https://github.com/hercules-ci/hercules-ci-effects) is the library to write them with.
nixbot's `docs/EFFECTS.md` documents its own additions, such as ordering, locks and pull-request events.

- [Where effects are defined](#where-effects-are-defined)
- [Writing an effect](#writing-an-effect)
- [Secrets](#secrets)
- [Ready-made effects](#ready-made-effects)
- [When an effect runs](#when-an-effect-runs)
- [The sandbox](#the-sandbox)
- [Local testing](#local-testing)

## Where effects are defined

With flake-parts, import `hercules-ci-effects.flakeModule`.
It adds the `hci-effects` argument to `perSystem`, the top-level `herculesCI` option, and `defaultEffectSystem`, the system the effects are evaluated for.

```nix
{ withSystem, config, ... }: {
  herculesCI = { primaryRepo, ... }: {
    onPush.default.outputs.effects = withSystem config.defaultEffectSystem (
      { hci-effects, ... }: {
        deploy = hci-effects.runIf (primaryRepo.branch == "main") (hci-effects.mkEffect {
          effectScript = "echo deploying";
        });
      }
    );
  };
}
```

- `primaryRepo` has `ref`, `branch` (null for a tag), `tag` (null for a branch), `rev` and `remoteHttpUrl`.
- nixbot takes only effects from `onPush`; what it builds is the `attribute` of `nixbot.toml`.
- Without `herculesCI.onPush` it uses the flake's top-level `effects` output.
- `onSchedule.<job>` has `outputs.effects` and a `when`, such as `{ hour = [ 4 ]; dayOfWeek = [ "Mon" ]; }`.
  Times are UTC, and nixbot reads the schedules again whenever it builds the default branch.

## Writing an effect

`mkEffect` takes the arguments of `mkDerivation` and:

- `effectScript`: what the effect does;
- `userSetupScript`: runs before it, for example to write credentials;
- `inputs`: tools on the `PATH`;
- `secretsMap`: the secrets it may read.

`modularEffect` takes the same through the module system, with `imports`.
Its module `hci-effects.modules.git-auth` authenticates git over HTTPS with the `token` field of a secret:

```nix
hci-effects.modularEffect {
  imports = [ hci-effects.modules.git-auth ];
  git.checkout.remote.url = "https://github.com/org/repo.git";
  secretsMap.token = "github-token";
  effectScript = "git clone https://github.com/org/repo.git";
}
```

## Secrets

`secretsMap` maps a name used in the script to a key of the secrets file that the CI host holds for the repository ([nixbot-configuration.md](nixbot-configuration.md), "Effect pipeline configuration").
The file has the form `{ "<key>": { "data": { "token": "…" } } }`, and the functions below read below `data`.
Read secrets only in the script; a secret in a Nix expression ends up in the world-readable store.

- `readSecretString <name> <jq path>` prints one string, for example `readSecretString registry .token`.
- `readSecretJSON <name> <jq path>` prints JSON.
- `writeSSHKey <name>` writes the key pair to `~/.ssh/id_rsa`.
- `writeAWSSecret <name>` writes `~/.aws/credentials`, and `writeGPGKey <name>` imports the key.
- `writeDockerKey <name>` writes the TLS client key and certificates for a Docker host; it is not a registry login.

## Ready-made effects

| Function | Does |
|---|---|
| `runNixOS`, `runNixDarwin` | copy a system closure over SSH and switch to it; `buildOnDestination = true` builds on the target instead |
| `ssh` | run commands on a host, with the store paths they need copied there |
| `flakeUpdate` | update `flake.lock` and open a pull request |
| `gitWriteBranch` | write a derivation's output to a branch, such as a built site |
| `cargoPublish`, `netlifyDeploy`, `runPutUrl` | publish a crate, a site, a file |

The flake-parts options `hercules-ci.flake-update`, `hercules-ci.github-pages` and `hercules-ci.github-releases` set up whole jobs.

## When an effect runs

nixbot starts a build's effects after all its attributes succeeded, in parallel unless `after` orders them or a `lock` serialises them.
Pushes to the default branch and tags run effects; on every other build nixbot evaluates them and builds their dependencies only, so a deployment that no longer builds fails before the merge.
Order effects of a tag with a shared `lock`, because one with `after` is skipped there.

`runIf condition effect` gives the same within one job: with a false condition the effect is not run, its dependencies are still built, and its `prebuilt` attribute stays available.
nixbot names the effect at this wrapper, `default.deploy` for the example below, and selects what to run inside it.
Never add `.run` to the name: an `after` entry with it names no effect.

```nix
effects.deploy = hci-effects.runIf
  (primaryRepo.branch == "main")
  (hci-effects.runNixOS {
    ssh.destination = "root@<server>";
    configuration = self.nixosConfigurations.server;
    secretsMap.ssh = "deploy-ssh-key";
    userSetupScript = "writeSSHKey ssh";
  });
```

This condition does not keep a pull request from deploying: nixbot sets `primaryRepo.branch` to the branch the pull request targets, so for one against `main` it is true.
What prevents it is nixbot's `effects_on_pull_requests`, which is off by default.

## The sandbox

An effect runs in bubblewrap:

- with the host's network, so it can use SSH and HTTP;
- with a read-only store and a Nix daemon socket that does not treat it as a trusted user;
- as root inside its user namespace, unless configured otherwise;
- with `IN_HERCULES_CI_EFFECT=true` and `HERCULES_CI_SECRETS_JSON` naming the secrets file;
- without storage between runs, except through `getStatePhase` and `putStatePhase`.

## Local testing

```bash
nbo effects list
nbo effects run --secrets ./local-secrets.json default.deploy
```

The name is the `onPush` job and the attribute path, also for an effect wrapped in `runIf`; when its condition is false, only the dependencies are built.
This naming was read in nixbot's source, and the command was not run.
The command runs the effect for real in the same sandbox: with real credentials it deploys, so use a staging target or dummy secrets, and keep the secrets file out of the repository.
