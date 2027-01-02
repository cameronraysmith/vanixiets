# omp

`default.nix` configures omp (oh-my-pi); its header comment explains which files it owns and why.

## Browser relay

omp's browser relay lets the Eval `browser` API drive the user's own browser, with its profiles and extensions, through a Chrome extension.
In omp 19.2.1 nothing listens on a fixed port and no omp session starts the relay.
The extension's service worker calls `chrome.runtime.connectNative("sh.omp.browser")` (`packages/browser-relay/extension/worker/relay.ts`), and the browser starts the program named in that native messaging host's manifest, which runs `omp browser-relay native-host`.
The host serves the relay on a port the OS assigns and publishes it as `~/.omp/browser-relay/endpoints/<pid>-<port>` (`src/tools/browser/relay/native-relay.ts`, `discovery.ts`), and an omp session's `browser` calls with `app: "relay"` use the newest endpoint whose process is alive.
The relay therefore runs exactly while the browser runs with the extension loaded, and the extension's badge shows `on` while it is linked.
If the browser refuses the host, the extension retries after 1 s, doubling to at most 10 s, and its 30 s keep-alive alarm reconnects after the browser stops its service worker.

### Extension

`pkgs/by-name/omp-browser-relay-extension` builds the extension by running `omp browser-relay install` with the omp that `programs.omp.package` installs.
The build fails unless the extension's version stamp equals that omp's version.
On darwin, `programs.omp.browserRelay.extension` copies the extension to `~/.omp/browser-relay/extension` on every activation.
That is the directory omp's relay updates by default.
Activation makes the directory mirror the package: it deletes extra files, makes the files writable, and leaves identical files untouched.

The directory is a real directory, not a symlink into the nix store.
Helium records the resolved path of an unpacked extension and derives the extension ID from it.
A store symlink would give the extension a new ID on every omp bump, and the browser would treat it as a different extension.
Activation fails if the directory is a symlink.

After an omp bump, activation writes the new extension files first.
Going by omp's relay source, the new relay's own update then finds identical files, writes nothing, and asks the extension to reload, so the browser picks up the new version without another manual step.
This has not yet been observed on a real bump.

### Native messaging host

`omp browser-relay install` registers the host only in the browsers omp knows (`chromiumUserDataDirs` in `src/tools/browser/relay/chromium-profiles.ts`), and omp 19.2.1 does not know Helium.
The extension package is built with `HOME` pointing into the build directory, so that command registers nothing in the real home either.
`programs.omp.browserRelay.nativeHost`, on wherever the extension option is on, therefore links `sh.omp.browser.json` into `~/Library/Application Support/net.imput.helium/NativeMessagingHosts/`, the directory Helium reads for the current user.
Its fields are those omp writes (`src/tools/browser/relay/native-host-manifest.ts`): `type` is `stdio`, and `allowed_origins` holds `chrome-extension://<id>/` for the ID that `programs.omp.browserRelay.nativeHost.extensionId` computes from the extension directory, `oijoeegnoohbebikmcjkffchcokmdndn` for `/Users/crs58/.omp/browser-relay/extension`.
Its `path` is a store script that runs the installed `omp browser-relay native-host`.

The module does not write omp's own launcher, `~/.omp/browser-relay/native-host`.
While that file exists, omp's start-up sync rewrites it to run the unwrapped binary and rewrites the manifests of the browsers it knows; without it, the sync leaves every manifest alone (`refreshRelayNativeHost`), so omp and home-manager never write the same file.
Running `omp browser-relay install` by hand creates that launcher again, but omp still does not touch Helium's manifest.
An open upstream change, [can1357/oh-my-pi#20226](https://github.com/can1357/oh-my-pi/pull/20226), adds Helium to omp's browser list; once a release with it is installed, omp writes the same file itself, and this option should be revisited.

### Manual steps per Helium profile

Each Helium profile needs one manual step: open `chrome://extensions`, turn on Developer mode, choose Load unpacked, and select `~/.omp/browser-relay/extension`.
The extension keeps retrying the host, so after the manifest first appears the relay comes up within seconds, without reloading the extension or restarting Helium.
If the loaded path and omp's default directory ever differ (for example when `$XDG_DATA_HOME/omp` exists, or under an omp profile), the extension ID and omp's updater no longer agree with this module.

The relay is used per call with `app: "relay"`, for example `browser.open({ app: "relay", ... })` or `browser.targets({ app: "relay" })` in Eval.
`browser.relay` is not set in `config.yml`, because it would make every top-level session in every project drive the real browser.

Bitwarden is installed by hand in each Helium profile.
Force-installing it would need a macOS configuration profile that has to be approved manually.
Helium also ignores extension update URLs that do not go through its proxy on Macs not enrolled in MDM.

## omp pass

The `ai` aggregate uses an omp pass (provider `stencil`) in four ways:

- **Spotlight** ranks tool output, `find` candidates and old context in every session, whichever provider serves the model, so parts of every session go to Stencil.
- **Jev** (`modelRoles.judge`) answers the judge role's questions; Jev through OpenRouter is its fallback.
- **Web search** needs no setting: omp's list starts with Parallel, which goes through Stencil while there is a Stencil login and no Parallel key.
- **Claude Opus 5.6**, at low to save allowance, and **Sonnet 5.6** come last in the fallback lists.

## Fallback order

A session leaves a model before a turn once every Claude account has at most `retry.usageReservePct` (5) percent of a limit left.
The 5-hour and the weekly limit both count, and the session goes back once an account has more.
When it leaves, it takes the next entry of the role's list that has a login and quota.
The Omnigent worker homes have lists of their own and walk them on any error, so this table does not describe them:

| Role | Claude accounts | Google AI Ultra | omp pass |
|---|---|---|---|
| `default`, `task`, `scout`, `vision`, `plan`, `slow` | Opus high | Neon high | Opus low |
| `advisor`, and Watchdog, which starts at xhigh | Opus high | Neon xhigh | Opus low |
| Fable, when a person picks it | Fable, then Opus high | Neon high | Opus low |
| `smol` | Sonnet high, then Opus medium | Helium high | Sonnet high |
| `commit`, `widget` | Sonnet medium, then Haiku medium | Helium high | Sonnet high |
| `tiny`, `memory` | Haiku medium, then Sonnet medium | Helium high | Sonnet high |

The `review` role starts on Google instead: Neon at xhigh, then Opus at max on the Claude accounts, then Opus at low on the omp pass.
omp matches a list keyed by model before the role's own, so its list is the one keyed `google-ai-ultra/gemini-4-neon:xhigh`.

### What goes to Google

Google may train on what Neon and Helium are sent, and people may read it (`flake.lib.providerTerms`).
Text or audio goes there in these cases, in every repository:

- **The `reviewer` agent sends the code it reviews to Google on every run**, because it takes the `review` role.
- A session of any other chat role goes there once the Claude accounts are at their reserve.
- **Background requests go there when the Claude models before it in the list fail**, for any reason.
- An agent can start any subagent on Neon, because `task.perCallModelAllow` lists it.
- A transcript of a recording is made by Neon, because the Claude models take no audio.

The background requests are memory extraction, session titles, commit messages of isolated subagents, widgets and other short side requests, and `completion()` in Eval.
`retry.fallbackOn` and the reserve do not hold them back.
The `judge` role never goes to Google.

In a repository whose code must not go to Google, put this in `.omp/config.yml`:

```yaml
disabledProviders:
  - antigravity-cli
  - google-ai-ultra
  - openai-codex
task:
  agentModelOverrides:
    reviewer: "@slow"
```

omp reads this file only in the directory where a session starts.
A session started in a subdirectory still sends code to Google.
`reviewer: "@slow"` alone only keeps reviews from starting there.

### Logins

On each host, sign in once with `/login stencil`, and turn model training off in the Stencil account's settings.
An API key in place of the login works too, but omp cannot read the pass's usage with one before a turn.
Without a login, Spotlight's shaping falls back to rules without ranking, and the fallback lists skip the pass.

`auth.accountPolicies` names accounts by email address, so it is not declared here; activation keeps what `omp config set auth.accountPolicies '<json>'` wrote.
A `reservePct` there replaces the 5 percent for that account.

The Omnigent worker homes have no Stencil login and keep Spotlight off.

## Antigravity CLI provider

omp's `antigravity-cli` provider is disabled (`disabledProviders` in the shared settings), and `flake.lib.providerTerms` classes it as a provider whose terms allow training and human review, so omp is installed unwrapped and does not run agy.
The agy CLI itself stays installed in homes for direct use.
Do not sign in to that provider through omp: omp's own sign-in for it overwrites the person's agy keychain entry, which signs out the agy CLI used directly ([can1357/oh-my-pi#20363](https://github.com/can1357/oh-my-pi/issues/20363)), and omp then installs its own agy under `~/.omp/antigravity-cli/bin`.

## Cross-instance agent messaging

The `ai` aggregate sets `task.crossInstance: true` in `config.yml`, so the interactive omp sessions of one user in one project directory can list each other with `agent://peers`, read each other's agent outputs and transcripts through `agent://<pid>/<id>`, and send messages that wake each other's agents.
Only the interactive main session joins (`bindAgentMesh` in `src/main.ts`); print mode (`-p`) and `omp acp` sessions do not.
The worker homes import `homeManager.omp` without the aggregate and run omp only through ACP, so they leave the key at omp's default `false`.
The room is a unit of the per-user omp daemon, which omp starts on demand; it listens on a socket in a `0700` directory and requires a `0600` token, so another account on the same host cannot join.
An instance accepts at most 20 messages from one peer in 10 minutes (`WAKE_BUDGET` in `src/irc/mesh.ts`).

## Project context

omp gives a subagent no context file named `AGENTS.md`, but does give it a `CLAUDE.md` with the text that file imports, and this repository's `CLAUDE.md` is the one line `@AGENTS.md`.
Of an `AGENTS.md` and a `CLAUDE.md` in one directory a session keeps one: omp 19.8.7's sessions keep `CLAUDE.md`, while its documentation and `omp render-system` say `AGENTS.md`.
The repository's `.omp/config.yml` therefore disables `context-file:project:AGENTS.md`, which leaves the place to `CLAUDE.md`, so that a top-level session and its subagents all get the repository's text.
The project's list adds to the user's `disabledExtensions` rather than replacing it.

At each omp bump, repeat the proof in a checkout that holds both files, because a change in omp would take the text from every subagent without a message:

- `omp render-system` names the repository's `CLAUDE.md` and not its `AGENTS.md` in a `<file path=…>` line.
- After `omp -p --session-dir <dir>` with a prompt that starts one subagent, the subagent's `.jsonl` file under `<dir>` holds the heading `## Repository overview`.

## ovnfs checkouts

`programs.omp.ovnfs.enable` (off by default) sets omp's `ovnfs.path` to the binary from `programs.omp.ovnfs.package`, which defaults to `pkgs/by-name/ovnfs`.
It does not add ovnfs to `home.packages`, so a shell has no `ovnfs` on PATH and only omp knows where the binary is.
With the switch off, `config.yml` carries no `ovnfs` key and omp behaves as before, as long as nothing else puts `ovnfs` on PATH.

From omp 18.17.0 the setting alone turns omp's ovnfs integration on (`ovnfsCommand` in `src/task/settings.ts`), with these effects:

- The system prompt gains a "Separate checkouts" section: an agent that wants a second copy of a folder MUST run `ovnfs new` instead of `git worktree add`, `git clone` or `cp -r`, unless the user asks for those (`src/prompts/system/system-prompt.md`).
- `grep` and `glob` inside an ovnfs checkout search through the ovnfs daemon, found with `ovnfs --json status`.
- The bash git guard names `ovnfs new` in its refusal hints when `bash.gitGuard` is on.
- Isolated subagents run in ovnfs checkouts only when `task.isolation.enabled` (off by default) is set and `isolation.backend` is `auto`; this module sets neither, so subagents are unaffected.

omp 18.17.0 and later require ovnfs admin protocol 5; ovnfs v0.3.0 serves protocol 5 (`protocolVersion` in `ops.go`).
`omp worktree clear` removes ovnfs checkouts that omp lost track of, from omp 18.18.1.

Enabling the switch conflicts with the fleet's worktree rule (`plugins/agent-context-vcs-jj/.apm/instructions/040-worktree-interop-and-external-frameworks.instructions.md`).
That rule keeps work in the jj development join and makes creating a separate tree an ask that is answered yes only when a separate tree is the point.
In a flake repository that tree must be a colocated jj workspace or a git worktree.
omp's prompt section instead tells agents they MUST use an ovnfs checkout whenever they want a separate copy, and no ask gate covers `ovnfs new`.
Neither text yields to the other, so with the switch on an agent receives two contradictory instructions about separate trees, and which one it follows is not settled by configuration.
Whether jj and flake evaluation work inside an ovnfs checkout has not been tested here.
