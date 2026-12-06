# Runbook: measure one Namespace devbox and one Namespace instance as burst nodes

This runbook is for a guided walkthrough (the `guided-runbook-walkthrough` skill): the person runs it under their own Namespace login, with an agent beside them that explains each step, waits for a yes, and compares each output with what is expected here.
Agents create nothing at Namespace on their own; the fleet's `nsc` token is read-only and stays so.
The person approved one paid machine of each kind for an hour or two.

**Stopping at any step means running A13 and A14 next.** The devbox, the cache volume tag, the vault object and the scoped token carry no deadline of their own, so a session abandoned midway leaves them, billed, until A13 removes them; only the instances end by themselves at their deadlines.

Part A measures what decides `design.md`'s open questions 1, 2, 3, 9 and 10 and the undetermined facts A640-A647, A656-A658.
Part B is the guided generation of the node's one-year Anthropic token (design D9); it runs only after the store D8 compares has been chosen and, in the sops route, after the node secret file and its creation rule exist (tasks 3.2, 3.3), not in the same sitting as Part A unless they do.

## What the measurement does to the Mac

Everything it writes on the Mac is under one temporary directory `$T`, except these, each undone in A13:

- an `nsc` login kept under the keychain name `burst-measure` (A0; logged out in A13);
- a scoped Namespace token named `burst-measure` (A3; revoked in A13);
- herdr's control socket under `/tmp/hssh-501`, which closes ten minutes after the last attach, and herdr's per-target sidebar preferences under `~/.local/state/herdr`, which A14 lists.

`ssh` never reads the person's own configuration: in the step shell, `$T/bin/ssh` is `runbook/ssh-wrapper.sh`, which drops every `-F` its caller passes (herdr passes its own generated file, which includes `~/.ssh/config`) and runs the real `ssh` with `$T/ssh_config` alone, so no identity of the person's is offered, no agent is consulted (`IdentityAgent none`), and host keys go to `$T/kh`, never `~/.ssh/known_hosts`.
This was checked on stibnite on 2026-12-05: `herdr --remote` against a printing stub as the real `ssh` received exactly `-F $T/ssh_config -C -S /tmp/hssh-501/<hash>-%C -o ControlMaster=auto -o ControlPersist=600 -T <target> /bin/sh -s` with `HOME=$T/home`, and `~/.ssh/known_hosts` was unchanged.
Every direct `ssh` below goes through the same wrapper.

The devbox CLI is downloaded into `$T/bin` and never installed, and runs with `HOME=$T/home`, so its login (stored in the operating system's user configuration directory under `HOME`, A647) and the SSH block `devbox configure-ssh` writes (to `$HOME/.ssh/config`) both land under `$T`.
Without that, `devbox configure-ssh` would try to write `~/.ssh/config`, which on stibnite is a read-only symlink into the Nix store made by home-manager (`ls -l ~/.ssh/config` on 2026-12-05), and fail; nothing here writes there.

## What it costs

At the prices read on 2026-12-05 (A644): four 2 to 4 vCPU instances for about 120 minutes together, under $0.70; one size S devbox for about 90 minutes, $0.36; one 20 GB cache volume attached for under an hour, under $0.10, plus storage until released.
Expected total: under $2.
Every step that creates something names the step that destroys it.

## Preconditions

- [ ] The person is at their Mac with herdr 0.9.5, `nsc` and `jq`.
- [ ] `scripts/bootstrap/install-nix.sh` is on `main` (the change moving it there has landed); otherwise A5 and A10 name the revision that carries it.
- [ ] No real secret is used anywhere in Part A: the only secret-like value is a canary string made in A1.
- [ ] Every command below is fish, run in the person's own terminal, in one shell for the whole of Part A (the variables are that shell's).
- [ ] The agent beside the person is shown only the named fields each step prints, never a whole JSON document from Namespace.

Unverified and read before use: the devbox CLI's flags (`create`, `stop`, `delete`, `configure-ssh`, services, environment from a vault object) and `nsc token create`'s action names; before each such step, run its `--help` and compare.

## Measurements to fill in

| id | measurement | instance | devbox |
|---|---|---|---|
| M1 | seconds from the create command to a shell over SSH, cold | | |
| M2 | account, PID 1, systemd runtime present, `sudo -n true` succeeds, the files under `/etc` that assign PATH (the probe's `path files:` lines, which the profile's `platformPathFiles` is set from), the probe's `user manager:`, `NIX_PROFILES:` and `XDG_DATA_DIRS:` lines, and whether a login shell has `nix` on PATH after install | | |
| M3 | seconds for `scripts/bootstrap/install-nix.sh`, and which mode it took (daemon, root-only, refused) | | |
| M4 | `sandbox-setup`'s marker: `select=`, `realise=`, `activate=` for claude-sandbox's closure, and the store size | | |
| M5 | seconds from the create command to an attachable `herdr --remote` session, cold | | |
| M6 | seconds from resume to an attachable `herdr --remote` session; whether `/nix` survived | n/a | |
| M7 | host key the SSH path presents equals the machine's own `/etc/ssh/ssh_host_ed25519_key.pub` (yes or no) | | |
| M8 | that key is the same for two different machines (yes or no) | | n/a |
| M9 | the lines `devbox configure-ssh` wrote to `$T/home/.ssh/config`, and whether its `ProxyCommand` is a raw stream to the machine's sshd | n/a | |
| M10 | cache volume: after `nsc destroy`, is the marker visible to the next instance on the same tag (yes or no) | | n/a |
| M10b | cache volume: after the deadline ends an instance, is its marker visible to the next (yes or no) | | n/a |
| M11 | canary from the vault: present in an SSH session's environment at start (yes, no, or no mechanism) | | |
| M12 | canary found on the root file system after a stop and resume, or on the instance's disk (yes or no) | | |
| M13 | quiet attached herdr session: did the machine stop at its idle timeout, and when | n/a | |
| M14 | cost shown for the session on Namespace's usage page | | |
| M15 | anything A14 lists that A0 did not | | |
| M17 | where the devbox CLI kept its login (expected under `$T/home`) | n/a | |
| M18 | a token granted only `devbox` refused `nsc create` of an instance (yes or no) | | n/a |
| M19 | whether a revocable token can be kept under an `nsc --keychain` name (yes, no, or no documented way) | | n/a |
| M20 | a start with no client connected runs a start hook (a devbox service with an on-boot policy) | n/a | |
| M21 | the probe's `shell file:` lines at first contact and again after setup (instance) or after a stop and resume (devbox): whether anything but the person changed `~/.bashrc`, `~/.profile` or `~/.bash_profile` | | |
| M22 | the probe's `login shell:` line, whether the account can change it (root, or `sudo -n true` in M2), and what `echo $0` prints in a new herdr pane | | |

## Part A

### A0. Log in, and record what exists

For: a login of the person's own under its own keychain name, and a baseline so A14 can show nothing created here remains.
Creates: the `burst-measure` keychain login. Undone by A13.

```fish
nsc auth login --keychain burst-measure
nsc --keychain burst-measure list --all -o json | jq -r '.[]? | .instance_id? // .id? // empty'
nsc --keychain burst-measure volume list -o json | jq -r '.. | .tag? // empty' | sort -u
nsc --keychain burst-measure vault list
nsc --keychain burst-measure token list
```

The `jq` filters print ids and tags only; their field names are unverified, so compare with the command's help and adjust the filter, not by showing the whole document.
Record: the instance ids, volume tags, vault object names and token names already present.

### A1. The measurement directory, its `ssh` and a canary

For: an identity, a configuration and an `ssh` used only by this measurement, and a canary value that is not a secret.
Creates: `$T` on the Mac. Undone by A13.

```fish
set -gx R (git -C ~/projects/vanixiets rev-parse --show-toplevel)/openspec/changes/attach-burst-nodes-over-ssh/runbook
set -gx T (mktemp -d)
mkdir -p $T/bin $T/home/.ssh $T/remote/bootstrap
set -gx BURST_REAL_SSH (command -s ssh)
set -gx BURST_SSH_CONFIG $T/ssh_config
set -gx BURST_HOME $T/home
sed "s|@T@|$T|g" $R/ssh_config.in >$T/ssh_config
cp $R/ssh-wrapper.sh $T/bin/ssh; chmod +x $T/bin/ssh
cp $R/remote-*.sh $T/remote/
git -C ~/projects/vanixiets archive origin/main scripts/bootstrap | tar -x -C $T/remote/bootstrap --strip-components 2
fish_add_path --global --move --prepend $T/bin
ssh-keygen -t ed25519 -N '' -C burst-measure -f $T/key
printf 'burst-canary-%s' (random) >$T/canary
command -s ssh
ssh -G burst-check | grep -E '^(identityfile|identityagent|userknownhostsfile|forwardagent) '
```

Expected: `command -s ssh` prints `$T/bin/ssh`; `ssh -G` shows `$T/key`, `identityagent none`, `$T/kh` and `forwardagent no`.
Record: `$T`.

### A2. Store the canary in the vault

For: M11 and M12.
Creates: one vault object. Undone by A13.

```fish
nsc --keychain burst-measure vault add --from_file $T/canary -d burst-measure-canary -o json | jq -r '.id? // .object_id? // empty' | tee $T/vault-id
```

Record: the object id.

### A3. A scoped token, and whether it is enforced

For: M18 and M19, the credential the create command would use (design D4, A657).
Creates: one revocable token with a one-hour expiry, written to `$T/scoped-token.json`. Undone by A13 (`nsc token revoke`).

```fish
nsc token create --help
nsc --keychain burst-measure token create --name burst-measure --expires_in 1h \
  --grant '{"resource_type":"devbox","resource_id":"*","actions":["create","list"]}' \
  --token_file $T/scoped-token.json -o json >/dev/null
env NSC_TOKEN_FILE=$T/scoped-token.json nsc create --bare --machine_type 2x4 --duration 2m --purpose burst-measure-scope -o json | jq -r '.instance_id? // empty'
nsc auth login --help
```

Expected: the `create` call is refused. If it prints an instance id, the grant is not enforced per resource type: record M18 as no and destroy that instance at once with `nsc --keychain burst-measure destroy <id>`.
Read `nsc auth login --help` and `nsc token --help` for any way to keep a revocable token under a keychain name; record M19.

### A4. Instance, cold

For: M1, M2, M7.
Creates: one instance with a 90-minute deadline and a 20 GB cache volume tagged `burst-measure-store`. Undone by A13.

```fish
set -l t0 (date +%s)
nsc --keychain burst-measure create --bare --machine_type 4x8 --duration 90m \
  --ssh_key $T/key.pub --volume cache:burst-measure-store:/store:20gb \
  --purpose burst-measure --output_json_to $T/i1.json >/dev/null
set -gx I1 (jq -r .instance_id $T/i1.json)
set -gx G (jq -r .region $T/i1.json)
ssh $I1@ssh.$G.namespace.so true
echo (math (date +%s) - $t0)
ssh-keygen -lf $T/kh
ssh $I1@ssh.$G.namespace.so sh -s <$T/remote/remote-probe.sh
```

The JSON field names `instance_id` and `region` are unverified; if they differ, adjust the `jq` expressions and show the agent only the two values.
`StrictHostKeyChecking accept-new` in `$T/ssh_config` is trust on first use, accepted here only to record which key the SSH path presents, into `$T/kh`, which A13 deletes.
Record: M1 (the printed seconds), M2, M7 (whether the fingerprint in `$T/kh` equals the probe's host key fingerprint).

### A5. Instance: the repository's Nix installer and sandbox-setup

For: M3 and M4 on the real path (the repository's `scripts/bootstrap/install-nix.sh`; `sandbox-setup`'s own marker timings), and M5.
Creates: files on the instance only.

```fish
tar -C $T/remote -c . | ssh $I1@ssh.$G.namespace.so 'mkdir -p /tmp/burst && tar -x -C /tmp/burst'
ssh $I1@ssh.$G.namespace.so sh -s <$T/remote/remote-install-nix.sh
ssh $I1@ssh.$G.namespace.so sh -s <$T/remote/remote-setup.sh
set -l t0 (date +%s)
herdr --remote $I1@ssh.$G.namespace.so
ssh $I1@ssh.$G.namespace.so sh -s <$T/remote/remote-probe.sh
```

`install-nix.sh` takes the root-only mode with no daemon where the instance has no systemd runtime; that mode is part of what M3 records.
`remote-setup.sh` runs `sandbox-setup` for claude-sandbox, the published profile nearest the node profile, and prints its marker line.
For herdr, answer its install prompt with yes on this throwaway machine, and detach with `ctrl+b q` once the UI shows the remote session.
In the herdr pane, before detaching, run `echo $0`.
Record: M3, M4 (the marker's `select=`, `realise=`, `activate=` and the store size), M5 (A4's seconds plus this step's install, setup and herdr's attach), M21 (the second probe's `shell file:` lines against A4's), M22.

### A6. Instance: does destroying commit the cache volume?

For: M10 and M8 (A656).
Creates: a marker on the volume, then a second instance on the same tag with a 30-minute deadline. Undone by A13.

```fish
ssh $I1@ssh.$G.namespace.so 'date >/store/marker-destroy; sync'
nsc --keychain burst-measure destroy $I1
nsc --keychain burst-measure create --bare --machine_type 4x8 --duration 30m \
  --ssh_key $T/key.pub --volume cache:burst-measure-store:/store:20gb \
  --purpose burst-measure --output_json_to $T/i2.json >/dev/null
set -gx I2 (jq -r .instance_id $T/i2.json)
ssh $I2@ssh.$G.namespace.so 'cat /store/marker-destroy 2>/dev/null || echo no-marker'
ssh-keygen -lf $T/kh
```

Record: M10, and M8 (whether `$T/kh` now holds one key for the endpoint name or two).

### A7. Instance: does a deadline commit the cache volume?

For: M10b (A656).
Creates: a third instance with a 10-minute deadline, which ends by itself, and a fourth with a 5-minute deadline to read the volume afterwards. A13 destroys either if it has not ended.

```fish
nsc --keychain burst-measure create --bare --machine_type 2x4 --duration 10m \
  --ssh_key $T/key.pub --volume cache:burst-measure-store:/store:20gb \
  --purpose burst-measure --output_json_to $T/i3.json >/dev/null
set -gx I3 (jq -r .instance_id $T/i3.json)
ssh $I3@ssh.$G.namespace.so 'date >/store/marker-deadline; sync'
```

Wait until `nsc --keychain burst-measure list -o json | jq -r '.[]? | .instance_id? // empty'` no longer shows `$I3`, then read from a fork made after it ended:

```fish
nsc --keychain burst-measure create --bare --machine_type 2x4 --duration 5m \
  --ssh_key $T/key.pub --volume cache:burst-measure-store:/store:20gb \
  --purpose burst-measure --output_json_to $T/i4.json >/dev/null
set -gx I4 (jq -r .instance_id $T/i4.json)
ssh $I4@ssh.$G.namespace.so 'cat /store/marker-deadline 2>/dev/null || echo no-marker'
```

A node that has not yet received the newest generation forks an older one (A645), so `no-marker` is recorded as "not committed, or not yet distributed", and a single repeat from another fresh instance settles it.
Record: M10b.

### A8. Instance: can the vault inject into a bare instance?

For: M11 and M12 on the instance.
Creates: nothing if no documented flag exists.
Look in `nsc create --help` and Namespace's secrets documentation for a way to inject a vault object into a bare instance; if none exists, record M11 and M12 as "no mechanism" and skip.

### A9. Devbox CLI, run from `$T`

For: a devbox CLI that is never installed and keeps its login under `$T` (M17).
Creates: the CLI binary in `$T/bin` and its login under `$T/home`. Undone by A13.

```fish
curl -fsSL get.namespace.so/devbox/install.sh -o $T/devbox-install.sh
less $T/devbox-install.sh
set -gx DV <the release version, e.g. read from Namespace's devbox changelog>
curl -fsSL https://nsl-public-assets.t3.tigrisfiles.io/devbox/releases/v$DV/checksums.txt -o $T/devbox-checksums.txt
curl -fsSL https://get.namespace.so/packages/devbox/v$DV/devbox_{$DV}_darwin_arm64.tar.gz -o $T/devbox.tgz
shasum -a 256 $T/devbox.tgz; grep "devbox_{$DV}_darwin_arm64.tar.gz" $T/devbox-checksums.txt
tar -xzf $T/devbox.tgz -C $T/bin devbox
env HOME=$T/home $T/bin/devbox auth login
find $T/home -type f
```

The two URLs are those the install script uses for a pinned version; the script's own last step, `./devbox install`, is not run.
Expected: the two checksums agree; `find` lists the login under `$T/home`.
Record: M17.

### A10. Devbox, cold, with the canary injected

For: M1, M2, M9, M11 for the devbox.
Creates: one size S devbox with an environment variable taken from the vault object of A2. Undone by A13 (`devbox delete`).

```fish
env HOME=$T/home $T/bin/devbox create --help
set -l t0 (date +%s)
env HOME=$T/home $T/bin/devbox create --name burst-measure --image builtin:default --size s
env HOME=$T/home $T/bin/devbox configure-ssh burst-measure | tee $T/devbox-host
echo (math (date +%s) - $t0)
cat $T/home/.ssh/config
set -gx DH <the hostname configure-ssh printed>
ssh $DH sh -s <$T/remote/remote-probe.sh
tar -C $T/remote -c . | ssh $DH 'mkdir -p /tmp/burst && tar -x -C /tmp/burst'
ssh $DH env BURST_ENV_CHECK=1 sh /tmp/burst/remote-find-canary.sh <$T/canary
```

Add to `devbox create` the flag its help names for an environment variable from a vault object (`from_secret_id` in the SDK); its spelling is unverified.
The canary goes on standard input, so it is in no argument list on either side, and the search walks only the root file system.
Record: M1, M2, M9 (the block written to `$T/home/.ssh/config`), M11 (the `canary in environment` line).

### A11. Devbox: Nix, sandbox-setup and herdr

For: M3, M4, M5 for the devbox.

```fish
ssh $DH sh -s <$T/remote/remote-install-nix.sh
ssh $DH sh -s <$T/remote/remote-setup.sh
herdr --remote $DH
```

If `install-nix.sh` refuses (no root, no systemd runtime), record that in M3 and skip `remote-setup.sh`.
Record: M3, M4, M5.

### A12. Devbox: quiet attach, a start with no client, stop and resume

For: M13, M20, M6, M12.
Creates: one devbox service with an on-boot policy that writes the start time to a file. Removed with the devbox in A13.

1. Attach with `herdr --remote $DH`, type nothing for 20 minutes, then read the devbox's state with `env HOME=$T/home $T/bin/devbox list`. Record M13.
2. Read `env HOME=$T/home $T/bin/devbox --help` for how to add a service with an on-boot policy; add one that runs `date >>/tmp/burst-start-hook`; detach every client; stop the devbox; start it from Namespace's dashboard with no client connected; then `ssh $DH cat /tmp/burst-start-hook`. Record M20 (whether a line carries that start's time).
3. Stop and resume, timing the attach, and search the disk for the canary:

```fish
env HOME=$T/home $T/bin/devbox stop burst-measure
set -l t0 (date +%s)
herdr --remote $DH
echo (math (date +%s) - $t0)
ssh $DH 'test -d /nix/store && echo nix-kept'
ssh $DH sh /tmp/burst/remote-find-canary.sh <$T/canary
ssh $DH sh -s <$T/remote/remote-probe.sh
```

Record: M6, M12 (any path printed holds the canary), M21 (this probe's `shell file:` lines against A10's), and M22 (`echo $0` in a new pane of the resumed devbox).

### A13. Destroy everything created, and log out

For: leaving nothing running, stored or logged in.
Destroys: the instances (A4, A6, A7), the devbox (A10), the cache volume tag (A4), the vault object (A2), the scoped token (A3), the devbox login and binary (A9), the keychain login (A0) and `$T` (A1).

```fish
for i in $I1 $I2 $I3 $I4; nsc --keychain burst-measure destroy $i; end
env HOME=$T/home $T/bin/devbox delete burst-measure
env HOME=$T/home $T/bin/devbox auth logout
nsc --keychain burst-measure volume release --help
nsc --keychain burst-measure volume release burst-measure-store
nsc --keychain burst-measure vault delete (cat $T/vault-id)
nsc --keychain burst-measure token revoke --help
nsc --keychain burst-measure token revoke burst-measure
fish_add_path --erase $T/bin
set -e BURST_REAL_SSH BURST_SSH_CONFIG BURST_HOME
rm -r $T
```

Destroying an instance already ended prints that it is gone, which is expected; the `volume release` and `token revoke` argument forms are read from their help first.
The keychain login is logged out in A14, after the listing that needs it.

### A14. List what remains, then log out

For: M15, the evidence that A13 left nothing.
Destroys: the keychain login.

```fish
nsc --keychain burst-measure list --all -o json | jq -r '.[]? | .instance_id? // .id? // empty'
nsc --keychain burst-measure volume list -o json | jq -r '.. | .tag? // empty' | sort -u
nsc --keychain burst-measure vault list
nsc --keychain burst-measure token list
nsc auth logout --keychain burst-measure
command -s devbox; or echo no-devbox-on-path
rg -l 'burst-measure|namespace.so' ~/.local/state/herdr 2>/dev/null
```

Expected: the first four print exactly what A0 recorded; `devbox` is not on PATH; any herdr state file listed holds only sidebar preferences for the measured targets, which the person may delete.
Record: M15; any other difference stops the walkthrough until the person decides.

## Part B: generate the node's model login

Run only after the store is chosen (design D8) and, in the sops route, after the node secret file and its creation rule exist on `main` (tasks 3.2, 3.3).
Nothing in this part is typed into an agent session; the agent beside the person reads only the person's description of each output, never the token.

### B1. Choose the account and find revocation

For: knowing which subscription the token draws on, and how to end it early.
Creates nothing.
Name the Claude subscription account to use, and find, in that account's settings and Anthropic's documentation, how a long-lived token is revoked before it expires.
Record: the account name and the revocation control; if none exists, the person decides here whether to continue (design open question 5).

### B2. Decide about the clipboard window

For: an informed choice about the one exposure in this part.
Between copying the token from the terminal in B3 and clearing the clipboard in B4, any process running as the person on this Mac can read it with `pbpaste`, agent sessions included.
The person either accepts that window or stops the agent sessions running on the Mac until B4 ends; either is recorded.

### B3. Produce the token

For: a token made for burst nodes alone.
Creates: one long-lived token on the chosen account. Undone by the revocation control of B1.
In a terminal window that is not a herdr pane and runs no agent:

```fish
fish --private
claude setup-token
```

Complete the browser sign-in; the token is printed to this window only. Copy it.

### B4. Put it into the chosen store

For: the token's only store, without a process listing, history or file holding it in plaintext.
Creates: one new value in the store.
In the same private shell, in the sops route:

```fish
read --silent token
printf '"%s"' $token | sops set --value-stdin secrets/home-manager/users/burst-node/secrets.yaml '["anthropic-oauth-token"]'
set -e token
pbcopy </dev/null
```

In the vault-value route, the second line is `printf '%s' $token | nsc --keychain burst-measure vault add --from_file /dev/stdin -d burst-node-anthropic-oauth-token` (after a fresh `nsc auth login --keychain burst-measure`, logged out afterwards).
Paste the token at the silent prompt. Then clear the terminal's scrollback and close the window.
In the sops route this edits a file in the shared working copy: the person runs the command, and the session beside them routes the edit into the change chain named for it at that time, under the repository's jj lock.
Record: the date, and an expiry 365 days later, for the rotation entry (task 3.7).

### B5. Land the ciphertext

For: delivering the value to nodes through the profile, in the sops route.
The session beside the person publishes the chain holding the edit through the repository's usual route.
Record: the commit.
