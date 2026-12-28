{ config, ... }:
let
  flakeLib = config.flake.lib;
in
{
  perSystem =
    {
      lib,
      pkgs,
      inputs',
      config,
      self',
      ...
    }:
    let
      # Match the home-manager python environment from modules/home/languages/python.nix.
      # duckdb resolves to nixpkgs' python3Packages.duckdb. The local
      # duckdb/python-duckdb pair that used to shadow it on machines now lives
      # in pkgs/disabled/ (see pkgs/disabled/README.md), so nixpkgs is the only
      # source here and on machines alike.
      python = pkgs.python3.withPackages (
        ps: with ps; [
          duckdb
          huggingface-hub
          pip
          trafilatura
        ]
      );
    in
    {
      devShells.default = pkgs.mkShell {
        # The commit hooks' tools; the shellHook below runs the installation
        # itself, which this shell must not do in every repository.
        nativeBuildInputs = config.pre-commit.settings.enabledPackages;

        # Regenerates the repo-root AGENTS.md/CLAUDE.md from the
        # agent-context-* apm fragments whenever their inputs changed, so a
        # fresh clone or jj workspace gets them on first entry and a
        # fragment edit reaches them on the next one. The unchanged case
        # must exec nothing: the compile wrapper's runtimeInputs (apm, git,
        # yq-go, coreutils, findutils) exec roughly 20 non-Apple binaries
        # even just to hash the inputs. Each exec of non-Apple code on
        # macOS triggers a syspolicyd Gatekeeper adjudication, and paying that
        # cost on every shell entry and direnv reload, across every
        # worktree, contributed to a syspolicyd lockup.
        #
        # So the prefilter below uses only bash builtins (globs, `-nt`, `read`). It
        # execs the compiler only when an output is missing or a symlink, the
        # digest stamp is missing, the recorded compile key (compiler store path,
        # tier) differs, or apm.yml, a fragment or its directory is newer than the
        # stamp. Looking at the directory catches removals. The compiler's
        # `--if-stale` then decides on a content hash, and touches the stamp
        # when the hash still matches, so a jj rewrite that only moved
        # mtimes costs one exec, not one per entry.
        #
        # Stamp and key live in the git-ignored .agents/. `--auto` picks the repository tier vs
        # every tier from the user-level context file, the same test the
        # prefilter uses for the key. The directory is found by walking up
        # from $PWD to apm.yml beside the file vanixiets-root looks for, so
        # entry from a subdirectory works, and so does a repository that
        # holds vanixiets below its top. The `if !` guard means a compile
        # failure only warns, since a missing or stale AGENTS.md degrades an
        # agent session but must not block a human terminal or direnv.
        #
        # Hooks and git and jj settings belong to a whole repository, which may
        # be another one with this flake in a folder. Its top then lacks that
        # same file, and the shell installs and sets none of them. That
        # repository judges its commits its own way, and these hooks refuse
        # every commit where this flake's files are not at the top.
        shellHook = ''
          _vanixiets_inside_another=
          if _vanixiets_top=$(git rev-parse --show-toplevel 2>/dev/null) &&
            [[ ! -e $_vanixiets_top/modules/lib/_fleet-source.nix ]]; then
            _vanixiets_inside_another=1
          fi
          if [[ -z $_vanixiets_inside_another ]]; then
            ${config.pre-commit.settings.installationScript}
          fi
          export PATH=${config.pre-commit.settings.package}/bin:$PATH

          _vanixiets_agents_context() {
            local root=$PWD tool=${lib.getExe config.packages.apm-context-compile}
            while [[ ! ( -f $root/apm.yml && -e $root/modules/lib/_fleet-source.nix ) ]]; do
              [[ $root == / ]] && return 0
              root=''${root%/*}
              [[ -n $root ]] || root=/
            done
            local stamp=$root/.agents/.context-inputs-sha256 tier=full key= stale=0 f
            [[ -e $HOME/.claude/CLAUDE.md ]] && tier=default
            [[ -r $root/.agents/.context-compile-key ]] && read -r key <"$root/.agents/.context-compile-key"
            if [[ ! -f $stamp || $key != "$tool $tier" ]]; then
              stale=1
            else
              for f in "$root/AGENTS.md" "$root/CLAUDE.md"; do
                [[ -f $f && ! -L $f ]] || stale=1
              done
              for f in "$root/apm.yml" "$root"/modules/home/ai/plugins/agent-context-*/.apm/instructions{,/*.instructions.md}; do
                if [[ $f -nt $stamp ]]; then
                  stale=1
                  break
                fi
              done
            fi
            ((stale)) || return 0
            if ! "$tool" --auto --if-stale; then
              echo "apm-context-compile: failed; AGENTS.md/CLAUDE.md may be stale or missing (run 'just agents context' to see why)" >&2
            fi
          }
          _vanixiets_agents_context
          unset -f _vanixiets_agents_context

          # clan commits the vars and secrets files it generates, which in a jj
          # checkout moves git HEAD off the commit jj tracks as the working
          # copy's parent. With CLAN_NO_COMMIT set, clan only registers new
          # files with `git add --intent-to-add`, so flakes still see them and
          # jj snapshots them into the working-copy change. Plain-git clones
          # keep clan's commit. The repo root comes from git so entry from a
          # subdirectory works.
          if [[ -d .jj || -d "$(git rev-parse --show-toplevel 2>/dev/null)/.jj" ]]; then
            export CLAN_NO_COMMIT=1
          fi

          # git-hooks.nix (the installation above) writes
          # core.hooksPath relative to the checkout it installs from. A value
          # written from the primary checkout therefore resolves to nothing in a
          # linked worktree or colocated jj workspace, whose `.git` is a file, and
          # git there silently runs no hooks. The absolute common-dir path names the
          # same directory from every checkout. mergify's hooks mint the
          # Change-Id trailer for git-native commits; jj commits get theirs from
          # templates.commit_trailers and run no git hooks. stack setup asks a
          # question when its input is a terminal (mergify-cli 2026.11.19 offers
          # to enable git rerere), and a shell hook must not wait for an answer.
          if [[ -z $_vanixiets_inside_another ]] &&
            git_common_dir=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null); then
            git config --local core.hooksPath "$git_common_dir/hooks"
            if ! ${lib.getExe self'.packages.mergify-cli-bin} stack setup </dev/null >/dev/null; then
              echo "mergify stack setup: failed; git commits will lack a Change-Id trailer" >&2
            fi
            # A plain `git fetch` of origin also brings the notes naming each
            # main commit's pull request (pkgs/by-name/pull-request-notes);
            # jj's fetch never does. The pattern matches the one ref, and a
            # pattern, unlike an exact ref, lets the fetch go on while origin
            # has no such ref. Added once: a later entry finds it in place.
            # jj reads git's fetch refspecs only while
            # remotes.origin.fetch-bookmarks is unset, and warns on every
            # fetch about one outside refs/heads/; the repository setting "*"
            # fetches the same branches without reading them. A value set in
            # any jj configuration is left alone.
            notes_refspec='+refs/notes/pull-requests*:refs/notes/pull-requests*'
            if git config --get remote.origin.url >/dev/null &&
              ! git config --local --get-all --fixed-value remote.origin.fetch "$notes_refspec" >/dev/null; then
              git config --local --add remote.origin.fetch "$notes_refspec"
            fi
            unset notes_refspec
            if [[ -d "$git_common_dir/../.jj" ]] && command -v jj >/dev/null &&
              ! jj --ignore-working-copy config get remotes.origin.fetch-bookmarks >/dev/null 2>&1; then
              jj --ignore-working-copy config set --repo remotes.origin.fetch-bookmarks '*'
            fi
          fi
          unset _vanixiets_inside_another _vanixiets_top
        ''
        + lib.optionalString pkgs.stdenv.hostPlatform.isLinux ''
          # WPE WebKit aborts with "Could not create EGL display: no supported
          # platform available" wherever there is no DRM device -- headless
          # servers, containers, and the nix build sandbox alike -- because
          # playwright-web-flake ships no software EGL vendor. Point libglvnd at
          # mesa's llvmpipe vendor, but only when /dev/dri is absent, so a
          # workstation keeps its hardware driver. The hermetic check sets the
          # same two variables unconditionally (pkgs/by-name/vanixiets-docs).
          if [[ ! -d /dev/dri ]]; then
            export __EGL_VENDOR_LIBRARY_FILENAMES="${pkgs.mesa}/share/glvnd/egl_vendor.d/50_mesa.json"
            export LD_LIBRARY_PATH="${
              lib.makeLibraryPath [ pkgs.mesa ]
            }''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
          fi
          # The fork drops webkit revisionOverrides, so playwright resolves the
          # linux webkit directory under the ubuntu-24.04 name.
          export PLAYWRIGHT_HOST_PLATFORM_OVERRIDE="ubuntu-24.04"
        '';

        # The playwright-web-flake default devShell is intentionally not inherited;
        # select the browser set explicitly. Use the full flake set (chromium,
        # firefox, webkit) on both platforms: the fork carries webkit builds for darwin
        # and for Linux, so the all-browser local `just docs test` passes. The fork's darwin
        # webkit layout is side-by-side, with a newest base build of macOS-26
        # (rev 2388, matching playwright 1.65.0) alongside a macOS-14 fallback.
        # The hermetic e2e check in pkgs/by-name/vanixiets-docs/package.nix now
        # uses this same browser set on both platforms; the nixpkgs-chromium
        # wrapper it used to carry was removed after a differential experiment
        # disproved the Chrome-for-Testing sandbox-crash premise behind it.
        PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD = "1";
        PLAYWRIGHT_BROWSERS_PATH = "${inputs'.playwright-web-flake.packages.playwright-driver.browsers}";

        packages = [
          # The fleet client (flake.lib.fleetNix) rather than nixpkgs' default,
          # which nix-fast-build and nix-prefetch-github otherwise put on PATH
          # ahead of /run/current-system/sw/bin inside the project directory.
          # Its `nix` is iets' classic mode only for a user who opted in
          # (nixClassic.enable); everywhere else it execs the fleet's nix.
          (flakeLib.nixClassic pkgs)
          python
          self'.packages.clan-cli
          inputs'.nix2container.packages.skopeo-nix2container
          pkgs.just
          (flakeLib.withFleetNix pkgs "nh" pkgs.nh)
          pkgs.nix-output-monitor
          pkgs.dix
          self'.packages.nix-fast-build
          pkgs.nix-update
          pkgs.nix-prefetch-github
          self'.packages.uncomment-bin
          # Tools required by Makefile verify target
          pkgs.age
          pkgs.ssh-to-age
          pkgs.sops
          # apply-public-halves and reencrypt-all act on the checkout they are
          # run in, so they come from that checkout's own shell.
          self'.packages.reader-reencryption
          # Identity administration; version tracks the kanidm server on magnetite
          pkgs.kanidm_1_12
          # Kubernetes cluster management
          pkgs.clusterctl
          pkgs.kluctl
          pkgs.k3d
          pkgs.ctlptl
          pkgs.kyverno-chainsaw
          pkgs.rsync # nixidy-sync manifest deployment
          # Tools required by TypeScript packages CI
          pkgs.bun
          inputs'.bun2nix.packages.default
          pkgs.nodejs_24 # semantic-release >= 24.10.0
          pkgs.fuc
          pkgs.rip2
          # Language detection
          pkgs.github-linguist
          # Document typesetting
          pkgs.typstWithPackages
          # Fleet topology views (packages/docs/diagrams/topology/*.d2)
          pkgs.d2
          pkgs.svgo
          # The skills apm deploys into .agents/skills/ shell out to these CLIs.
          # Home-manager supplies them on a fleet machine and nowhere else, so
          # on a CI runner, an agent sandbox, or a fresh checkout a skill loads
          # and then dies on its first command. duckdb here is the CLI; the
          # python binding above is a separate output.
          pkgs.jujutsu
          self'.packages.ghq-shared
          pkgs.jaq
          pkgs.duckdb
          self'.packages.linear-cli
          self'.packages.mergify-cli-bin
          self'.packages.playwright-cli
          pkgs.llm-agents.openspec
          # Supplies both `renovate` and `renovate-config-validator`. The
          # validator is what `checks.renovate-config` runs in the sandbox;
          # having it on PATH lets an edit to modules/lib/renovate-rules.json
          # be checked in a second rather than through a nix build. `just ci
          # renovate` carries its own Renovate (pkgs/by-name/renovate-preview).
          pkgs.renovate
        ]
        # Every language server modules/home/development/language-servers.nix
        # gives a home, so a checkout without that home has them too; inside
        # the shell these copies come first on PATH.
        ++ flakeLib.languageServerPackages {
          inherit pkgs;
          inherit (self'.packages) likec4;
          denoFmt = self'.packages.deno-fmt;
        };

        passthru.meta.description = "Development environment with clan CLI and build tools";
      };
    };
}
