<!--
Raw capture of the brainstorming pass for per-user-mac-defaults.
Written by a delegated session without a live interlocutor: each question was
answered from the repository, the locked upstream sources and probes on
stibnite, and the answers a person must still give are collected at the end.
-->

# per-user-mac-defaults: decision log

## Background

`modules/darwin/system-defaults/*.nix` (nine files, one multi-file part `base-system-defaults` of the darwin base) set macOS preferences through nix-darwin's `system.defaults`.
nix-darwin writes every user-scoped domain with `launchctl asuser "$(id -u -- <primaryUser>)" sudo --user=<primaryUser> -- defaults write …` (`modules/system/defaults-write.nix`, `userDefaultsToList`, nix-darwin `594c680c`, the revision `flake.lock` pins), and `system.primaryUser` is the admin attachment (`modules/system/home-manager-integration.nix`).
So the 123 user-scoped `defaults write` lines stibnite's activation runs today (counted from `darwinConfigurations.stibnite.config.system.activationScripts.userDefaults.text`) reach exactly one account per Mac:

| Mac | admin (gets the settings today) | other people (get none) |
|---|---|---|
| stibnite | crs58 (also primary) | — |
| argentum | cameron | christophersmith (primary), raquel |
| rosegold | cameron | janettesmith (primary) |
| blackphos | crs58 | raquel (primary) |

Homebrew and Mac App Store applications install system-wide, so every account has the applications; only the per-account preferences, the Dock among them, are missing.

## Q1. Which settings are per-account and which are system-wide?

Read from `defaults-write.nix` at `594c680c`, not from option names:

- System scope (`defaultsToList` on a `/Library/Preferences/...` path, run as root): `loginwindow` (9 keys written; `autoLoginUser` and `LoginwindowText` are null and skipped), `SoftwareUpdate` (1 key), `smb` (both keys null: writes nothing).
  `system.startup.chime` is NVRAM (`activationScripts.nvram`), also system scope.
- User scope (`userDefaultsToList`, primary user only): `NSGlobalDomain` (`-g`), `.GlobalPreferences` (both keys null: writes nothing), `LaunchServices` (`com.apple.LaunchServices`, so `LSQuarantine` is per-account although it sounds system-wide), `dock`, `finder`, `magicmouse` (two domains: `com.apple.AppleMultitouchMouse` and `com.apple.driver.AppleMultitouchMouse.mouse`), `trackpad` (two domains: `com.apple.AppleMultitouchTrackpad` and `com.apple.driver.AppleBluetoothMultitouch.trackpad`), `screencapture`, `spaces`, `WindowManager`, and every `CustomUserPreferences` domain.
- The evaluated `system.requiresPrimaryUser` on stibnite holds 110 `system.defaults.*` paths plus `homebrew.enable` and `launchd.user.agents.secure-input-watch`, so `system.primaryUser` stays needed after the move, for Homebrew and that agent.

Decision: system scope stays in the darwin base part; everything user-scoped moves.
The two all-null declarations (`smb`, `.GlobalPreferences`) write nothing and are deleted rather than moved.

## Q2. How does home-manager write them, at the revision the flake locks?

home-manager `54f903fd`, `modules/targets/darwin/user-defaults/default.nix`: for each domain of `targets.darwin.defaults` it renders the non-null keys with `lib.generators.toPlist { escape = true; }` into `pkgs.writeText "<domain>.plist"` and runs `run /usr/bin/defaults import <domain> <file>` in `home.activation.setDarwinDefaults` (after `writeBoundary`); `currentHostDefaults` adds `-currentHost`.
nix-darwin renders each value with the same `lib.generators.toPlist { escape = true; }` and writes it with `defaults write <domain> <key> <plist>`.
home-manager's nix-darwin module runs each home's activation as `launchctl asuser "$(id -u <user>)" sudo -u <user> --set-home …/activate`, the same bootstrap context nix-darwin uses for the primary user.

Probe on stibnite (macOS 26.7.1, 2026-12-01), on a scratch domain: `defaults import` merged by top-level key (an existing key the file lacked stayed; a dictionary key in the file replaced the old dictionary whole).
That is the same granularity as nix-darwin's per-key `defaults write`, so moving a key between the two mechanisms cannot touch neighbouring keys.

Neither writer restarts anything except nix-darwin's `killall -qu <primaryUser> Dock` after the user writes, every activation with a non-empty dock set; home-manager has no Dock restart.
Neither calls `activateSettings` (absent from nix-darwin at `594c680c`; the binary exists on macOS 26.7.1 at `/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings`).

Decision: home-manager `targets.darwin.defaults` for every key nix-darwin wrote; no `currentHostDefaults` for them, because nix-darwin writes none of these keys with `-currentHost` and the invariant forbids moving a key to another store. The exception is a person's per-keyboard modifier mappings (`com.apple.keyboard.modifiermapping.<VendorID>-<ProductID>-0` in `NSGlobalDomain`): macOS keeps them only in the current-host store, nix-darwin never wrote them, so writing them with `currentHostDefaults` moves nothing.

## Q3. Can every value be expressed identically in home-manager?

home-manager declares typed options for some keys inside `targets.darwin.defaults` (`opts-allhosts.nix`); the rest is freeform `attrsOf (attrsOf anything)`.
Collisions with our keys:

- `NSGlobalDomain.AppleMetricUnits`: home-manager types it `nullOr bool`; nix-darwin types it `enum [ 0 1 ]` and stibnite stores `0` as an integer (`defaults read-type -g AppleMetricUnits`: integer). Writing `false` would change the stored type.
  Probe: `defaults import` accepts `NSGlobalDomain`, `-g` and `Apple Global Domain` as the same global store.
  Decision: the key goes under the freeform domain name `"-g"` (the name nix-darwin itself writes), with integer `0`; every other global key stays under `NSGlobalDomain`, where home-manager's types check them.
- `com.apple.finder`: home-manager's typed option is `ShowPathBar`; the real key nix-darwin writes is `ShowPathbar`. Decision: write the freeform key `ShowPathbar`, never the typed option, which would add a second, different key.
- `com.apple.dock.persistent-apps`: home-manager's `apply` builds tiles exactly as nix-darwin's (`tile-data.file-data._CFURLString = <path>`, `_CFURLStringType = 0`). Decision: pass app paths; same tiles.
- All other keys: either untyped in home-manager or typed with a matching type (`autohide`, `orientation`, `tilesize`, `expose-group-apps`, `AppleMeasurementUnits`, `KeyRepeat`, …).

Duplicates in today's files (`AppleSpacesSwitchOnActivate` in `NSGlobalDomain` and in `CustomUserPreferences.NSGlobalDomain`; `spans-displays` in `spaces` and in `CustomUserPreferences."com.apple.spaces"`) carry equal values; the move keeps one definition of each.

## Q4. Where does the behaviour live, and how does every person on a Mac get it?

Options:
1. Add an aggregate to every person's `aggregates` list (`defaultAggregates` and crs58's literal list), guarded by `isDarwin`.
2. `home-manager.sharedModules` on darwin hosts.
3. The darwin branch of `home-manager-integration` adds the aspect to every attachment's home imports.

(1) puts the assignment on each person: a new person who forgets it on a Mac silently gets nothing, and the aspect needs a platform guard because standalone Linux homes import aggregates too.
(2) reaches every home-manager user on the host, including Omnigent worker homes, which are not people.
(3) is a rule over the host-user relation: every attachment on a darwin host. It is den's `den.schema.user.includes` policy shape ("attach an aspect to entities by a rule", `docs/explanation/choosing-a-mechanism.mdx`), and the integration aspect is already the one writer of attached homes.

Decision: (3). The aspect is `flake.modules.homeManager.mac-defaults` (a home aggregate directory, `modules/home/mac-defaults/`); the integration's darwin branch imports it after the person's modules and before the attachment's `extraImports` and `overrides`.
A new person or Mac needs only the attachment entry it already needs.

## Q5. Where does per-person data live?

The Dock list and per-person exceptions are data about the person, not behaviour.
Options: a home-manager option set in `users/<name>/default.nix` (`contentPrivate`), or fields on the person entity.
`contentPrivate` is documented as identity-bound, secret-bearing content, and a module-valued override cannot be read without evaluating a home.
Decision: two typed fields on the person entity, `flake.users.<name>.meta.mac.dockApps` (names from an application table; default the shared list) and `flake.users.<name>.meta.mac.preferences` (domain → key → value; `null` means "leave this key unmanaged for this person").
`aliases-fold.nix` copies `meta`, so cameron carries crs58's fields with no extra entry.
A difference that holds for one person on one Mac only is the attachment's `overrides` (an existing relation field).

The aspect writes the baseline at `lib.mkDefault` and the person's `preferences` at normal priority, so a person's value or `null` wins without `mkForce`.

## Q6. The Dock list: shared default, crs58's list, missing applications

crs58's list today (27 entries, `modules/darwin/system-defaults/dock.nix`), in order:
NeoHtop, WezTerm, Fork, JayJay, Zed, Helium, Zen, Linear, Raindrop.io, Skim, LivePDFviewer, calibre, Zotero, Cyberduck, AgentsView, Claude, TablePlus, Obsidian, Bitwarden, OrbStack, OBS, Element, Discord, zoom.us, WhatsApp, Slack, System Settings.

Administration and developer tools in it: NeoHtop (process monitor), WezTerm (terminal), Fork (git client), JayJay (jj client), Zed (code editor), Linear (engineering issue tracker), Cyberduck (SFTP/S3 file transfer), AgentsView (coding-agent session viewer), TablePlus (database client), OrbStack (containers and Linux VMs).

Shared default (crs58's order minus those ten, 17 entries):
Helium, Zen, Raindrop.io, Skim, LivePDFviewer, calibre, Zotero, Claude, Obsidian, Bitwarden, OBS, Element, Discord, zoom.us, WhatsApp, Slack, System Settings.
Borderline, kept: Claude (consumer chat app; raquel's "no AI tools" in `users/raquel/default.nix` concerns the `ai` home aggregate's secrets, not this app), OBS (screen recording).

crs58 sets his own full list on his entity, in today's order; it cannot be "default plus extras" because the developer entries are interleaved with the shared ones.

Every one of the 27 is installed on every Mac today by `base-homebrew` (casks or `masApps`) or ships with macOS, so no Mac is missing an entry now.
Missing applications become possible once a person's list names a host-specific cask.
Options: filter at activation by testing the path (makes the written value depend on host state and breaks the comparison of generated data), filter at evaluation (silently drops a tile), or fail at evaluation.
Decision: an application table `flake.lib.macApplications` (name → app path and provider: a Homebrew cask, a Mac App Store app, or macOS itself); `dockApps` names table keys; a fleet obligation fails a Mac whose attachment's Dock names an application that Mac's configuration does not install.
An application removed by hand after the deploy leaves a placeholder tile until the next change (observed at apply; A412 in the change's world assumptions).

## Q7. Dock restart

nix-darwin restarts the primary user's Dock on every activation.
home-manager restarts nothing, and the Dock reads its preferences when it starts.
Decision: an activation step after `setDarwinDefaults` restarts the account's own Dock (`killall -q Dock`) only when the rendered Dock domain differs from the one last applied, recorded as the store path of the rendered plist under the account's XDG state directory.
For accounts with no screen session at deploy (argentum's three, rosegold's two, blackphos's raquel), no Dock runs and the step does nothing beyond recording.

## Q8. The invariant: stibnite's crs58 keeps byte-identical values

Two comparisons, both run at apply:
1. Evaluation: from the parent revision's `darwinConfigurations.stibnite.config.system.defaults`, map every user-scoped scope to its domain(s) as `defaults-write.nix` does and render each non-null value with `toPlist`; from the change's `home-manager.users.crs58.config.targets.darwin.defaults`, render each non-null value the same way after applying home-manager's `persistent-apps` apply; fold `-g` and `NSGlobalDomain` into one global domain on both sides; require equal sets of `(domain, key, rendered value)`.
   A mutant (one value changed on the change's side) must make it fail.
2. On the host: before deploying, `defaults export <domain> -` for each of the 17 domains to a directory; after, again; for every managed key, `plutil -extract <key> raw`/`xml1` on both must match, and `defaults read-type` of each managed key must match.
   Unmanaged keys (`mod-count`, `recent-apps`, window positions) may move and are reported, not judged.

## Q9. den versus clan, and nix-darwin versus den

- clan-core's `users` service at the locked revision (`78d5de23`, `clanServices/users/default.nix`) has a `nixosModule` per instance and no darwin module, and this fleet declares darwin accounts through the attachment relation (`darwin-workstation.nix`). A per-person preference is also not a service with roles on several hosts and needs no vars. Den wins: a homeManager-class aspect delivered over the host-user relation.
- nix-darwin models user-scoped preferences as system state written for one `system.primaryUser`; den's model puts a user's own state in the user's class. Den wins; nix-darwin keeps only system scope and the Homebrew and launchd uses of `primaryUser`.

## Q10. What keeps it from regressing

A darwin fleet obligation, `perUserMacDefaults`, in every darwin machine check:
- no `system.defaults.*` path in `system.requiresPrimaryUser` (nix-darwin writes no per-account preference);
- every attachment's home declares the aspect's options (so it imported `mac-defaults`);
- every Dock app tile's path is a table entry whose provider the Mac installs (or under `/System/`).
Its fixtures and mutants are one `mkJudgeCheck` check.

## Questions only a person can answer (recommendations in the design)

1. Do christophersmith, raquel and janettesmith want crs58's desktop baseline (hidden menu bar, natural scrolling off, fast key repeat, Fahrenheit and inches, Dock autohide, bottom-right hot corner starting the screen saver)? Their current values are captured before their first deploy so each difference can be kept as a person-level override.
2. The borderline Dock entries (Claude, OBS kept; Linear dropped).
3. Keep `AppleMetricUnits` as integer (invariant) or move it to home-manager's boolean later.
4. Restart the Dock only on change (recommended) or every activation as today.
5. Whether a never-logged-in account's first login resets its Dock.

## Revision 1: review against den, gen and clan-core

- Per-person data moves out of `meta` to a feature-declared `flake.users.<account>.macDefaults` (re-declared `attrsOf submodule`, as `lib/host-users.nix` does on `flake.fleet.hosts`), valued in `users/<account>/mac-defaults.nix`, resolved with `accountOf`; `aliases-fold.nix` unchanged.
- `preferences` is no longer an `anything` bag: a deferredModule in home-manager's `targets.darwin.defaults` option space, so its types check values.
- Priority ladder: baseline `mkDefault` per key, person `mkOverride 900`, per-Mac `overrides` normal; needed because `persistent-apps` is a list and equal priorities concatenate.
- Selection by a declared list, appended by the integration without naming parts (mirrors `darwinBaseParts`); README gains a row and line 109 is reworded. A later pass made the list the typed option `flake.darwinHomeParts : listOf str`, declared in `system/home-manager-integration.nix`, because a `flake.lib` key (`lazyAttrsOf raw`) cannot take a second feature's contribution.
- The judge moves beside the aspect; clause 3 (raw tiles) is reachable only through `overrides` or `preferences`.
- `primaryUser`'s remaining readers listed fully (Homebrew and mas, launchd user agents, sudo rule, colima, omnigent host).
- A413 keeps only the macOS fact; the writers' behaviour becomes a trust-boundary note. A412 is observed before family deploys; A414 added for first login.
- The host-user spec's omission of `sharedModules` is fixed in the same delta.

## Revision 2: corrections from the person steering

1. Shared defaults stay crs58's; no export or capture before family deploys. Every baseline key is overridable per person through `macDefaults.preferences` (now a requirement).
2. The borderline applications stay in the default Dock, Linear included.
3. A missing application fails the build (new: today it shows a "?" tile).
4. The Dock restarts only on change.
5. janettesmith takes the default Dock.
6. New: Google Chrome for janettesmith, raquel and christophersmith, not crs58. No Mac installs a Chrome cask today (checked in `homebrew.nix` and every Mac's evaluated `homebrew.casks`). Smallest den-shaped answer: the Dock list on the person entity also decides installs; a darwin base part provides each attached person's Dock providers to the host (den's user-to-host `policy.provide`), so Chrome lands on argentum, rosegold and blackphos and not on stibnite, with no host entries. Brewfile duplicates collapse in `base-package-order`.
