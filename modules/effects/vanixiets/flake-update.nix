# flake-update and flake-update-nixpkgs: the programs behind the two
# scheduled flake-update effects (./effects.nix), and
# checks.flake-update-rehearsal, which runs both against a fake forge.
#
# All come from mkFlakeUpdate, a function of pkgs, the nix executable
# nixbot's script runs and a selection of root inputs, so the rehearsal
# differs from production only in a stand-in nix. The program
# (./flake-update.sh) mints an installation token of the
# vanixiets-flake-updater App and runs nixbot's vendored flakeUpdate script
# (inputs.nixbot, herculesCI/nixbot-flake-update.py) with it. That gives one
# branch `update-<input>` and one pull request per moved root input of the
# program's selection, with commits by the App's bot user. Auto-merge is
# switched on for none of these pull requests while mergeAlone is false; true
# switches it on for all but the nixbot input's.
# flake-update takes every root input of flake.lock but
# playwright-web-flake and nixpkgs, read from the lock at each run;
# flake-update-nixpkgs takes nixpkgs alone.
#
# The rehearsal is modelled on nixbot's checks/effects-lib-flake-update.nix.
# It has:
# - a bare repository behind git's smart HTTP and a fake GitHub API on
#   127.0.0.1 (./flake-update-forge.py);
# - a checkout set up as nixbot sets one up (its token in origin and in
#   insteadOf entries);
# - a test App key generated in the build;
# - a stand-in nix that rewrites flake.lock and commits as
#   `nix flake update <input> --commit-lock-file` does, deterministically, so
#   a second run sees no input move.
#
#   case 1: two rounds over a lock with nixbot, nixpkgs, playwright-web-flake,
#     systems and utils, each running flake-update and then
#     flake-update-nixpkgs. Each run signs a JWT the forge verifies against
#     the test key and App id, and logs the installation it found. It mints a
#     token restricted to the repository and two permissions, makes every
#     later API and git request with that token and revokes it at exit.
#
#     After flake-update in the first round, update-nixbot, update-systems and
#     update-utils are each one bot-authored commit ahead of main and have
#     pull requests. Auto-merge is requested for none of them or, with
#     mergeAlone, for update-systems and update-utils alone, and no
#     update-nixpkgs or
#     update-playwright-web-flake exists. flake-update-nixpkgs then adds
#     update-nixpkgs the same way and touches no other branch. The second
#     round changes no branch head.
#
#   case 2: the installation lookup answers 404: the program fails, names no
#     installation, and makes no push and no pull request call.
#
#   case 3, after every run: no file in the checkout, its git objects, the
#     forge's or $HOME holds a line of the key, and the program's private
#     directory is gone. While nixbot's script ran (checked by the
#     stand-in nix), no FLAKE_UPDATER_* variable or file held the key.
#
# x86_64-linux only, the system the effects are bound to.
{
  config,
  inputs,
  lib,
  ...
}:
let
  identity = config.flake.lib.flakeUpdaterIdentity;
  selections = config.flake.lib.flakeUpdateSelections;

  # For now a person puts the green pull requests into the merge queue.
  mergeAlone = false;

  # With mergeAlone, green pull requests go through gitea-mq, except those of
  # these inputs, whose change a person reads first: the nixbot input holds the
  # script the next weekly run executes with this App's token, before any deploy.
  # A name that is no root input would hold nothing, so it fails evaluation.
  readFirst =
    let
      names = [ "nixbot" ];
      unknown = lib.filter (name: !inputs ? ${name}) names;
    in
    assert lib.assertMsg (
      unknown == [ ]
    ) "flake-update: readFirst names ${toString unknown}, no root input of the flake";
    names;

  mkFlakeUpdate =
    pkgs: nix: name:
    let
      selection = selections.${name};
      update =
        args:
        (inputs.nixbot.lib.effects { inherit pkgs; }).flakeUpdate (
          {
            perInput = true;
            updateBranch = "update";
            forgeType = "github";
            createPullRequest = true;
            autoMergeMethod = if mergeAlone then "rebase" else null;
            inherit nix;
          }
          // args
        );
      updates =
        if selection ? excludeInputs then
          [
            (update { excludeInputs = selection.excludeInputs ++ readFirst; })
            (update {
              inputs = readFirst;
              autoMergeMethod = null;
            })
          ]
        else
          [ (update selection) ];
    in
    pkgs.writeShellApplication {
      inherit name;
      runtimeInputs = [
        pkgs.git
        pkgs.curl
        pkgs.jq
        pkgs.gh-token
        pkgs.coreutils
      ];
      text = ''
        nixbot_flake_update() {
          local status=0
          ${lib.concatMapStringsSep "\n" (u: "${u.effectScript} || status=1") updates}
          return "$status"
        }
        export GIT_AUTHOR_NAME=${lib.escapeShellArg identity.name}
        export GIT_AUTHOR_EMAIL=${lib.escapeShellArg identity.email}
        export GIT_COMMITTER_NAME=${lib.escapeShellArg identity.name}
        export GIT_COMMITTER_EMAIL=${lib.escapeShellArg identity.email}
        ${builtins.readFile ./github-app-token.sh}
        ${builtins.readFile ./flake-update.sh}
      '';
    };

  mkRehearsal =
    pkgs:
    let
      appId = "4242";
      author = "${identity.name} <${identity.email}>";

      standInNix = pkgs.writeShellApplication {
        name = "nix";
        runtimeInputs = [
          pkgs.git
          pkgs.jq
          pkgs.coreutils
          pkgs.gnugrep
        ];
        text = ''
          printf '%s\n' "$*" >>"$FAKE_NIX_CALLS"
          # nixbot's script starts without the key: no variable holds it and
          # no file under the run's TMPDIR, HOME or checkout contains it.
          key_line="$(cat "$FAKE_NIX_KEY_LINE")"
          if [ -n "''${FLAKE_UPDATER_APP_ID+x}''${FLAKE_UPDATER_PRIVATE_KEY+x}" ]; then
            echo "a FLAKE_UPDATER_* variable reached nixbot's script" >>"$FAKE_NIX_VIOLATIONS"
          fi
          if grep -rlF -- "$key_line" "$TMPDIR" "$HOME" "$PWD" >>"$FAKE_NIX_VIOLATIONS"; then
            echo "^ held a line of the key while nixbot's script ran" >>"$FAKE_NIX_VIOLATIONS"
          fi
          input=""
          summary=""
          while [ $# -gt 0 ]; do
            case "$1" in
              update)
                input="$2"
                shift
                ;;
              --commit-lockfile-summary)
                summary="$2"
                shift
                ;;
            esac
            shift
          done
          jq --arg input "$input" '.nodes[$input].locked.rev = "moved-\($input)"' flake.lock >flake.lock.new
          mv flake.lock.new flake.lock
          git commit -q -m "$summary" -m "Updated input '$input'" flake.lock
        '';
      };

      programs = lib.mapAttrs (name: _: lib.getExe (mkFlakeUpdate pkgs standInNix name)) selections;

      seedLock = builtins.toJSON {
        nodes = {
          root.inputs = {
            nixbot = "nixbot";
            nixpkgs = "nixpkgs";
            playwright-web-flake = "playwright-web-flake";
            systems = "systems";
            utils = "utils";
          };
          nixbot.locked.rev = "base";
          nixpkgs.locked.rev = "base";
          playwright-web-flake.locked.rev = "base";
          systems.locked.rev = "base";
          utils.locked.rev = "base";
        };
        root = "root";
        version = 7;
      };

      pull = input: {
        method = "POST";
        path = "/api/v3/repos/acme/widget/pulls";
        auth = "minted";
        body = {
          base = "main";
          body = "Updated input '${input}'";
          head = "update-${input}";
          title = "Update ${input}";
        };
      };
      # nixbot's script asks for auto-merge on every run, looking the pull
      # request up when it is open already.
      autoMerge =
        again: input:
        lib.optional again {
          method = "GET";
          path = "/api/v3/repos/acme/widget/pulls?state=open&head=acme%3Aupdate-${input}";
          auth = "minted";
          body = null;
        }
        ++ [
          {
            method = "POST";
            path = "/api/graphql";
            auth = "minted";
            body.enablePullRequestAutoMerge = {
              id = "PR_update-${input}";
              method = "REBASE";
            };
          }
        ];
      lookup = {
        method = "GET";
        path = "/api/v3/repos/acme/widget/installation";
        auth = "jwt";
        body = null;
      };
      mintRequest = {
        permissions = {
          contents = "write";
          pull_requests = "write";
        };
        repositories = [ "widget" ];
      };
      run =
        again: moved:
        [
          lookup
          {
            method = "POST";
            path = "/api/v3/app/installations/777/access_tokens";
            auth = "jwt";
            body = mintRequest;
          }
        ]
        ++ lib.concatMap (
          input: [ (pull input) ] ++ lib.optionals (mergeAlone && input != "nixbot") (autoMerge again input)
        ) moved
        ++ [
          {
            method = "DELETE";
            path = "/api/v3/installation/token";
            auth = "minted";
            body = null;
          }
        ];
      round =
        again:
        run again [
          "systems"
          "utils"
          "nixbot"
        ]
        ++ run again [ "nixpkgs" ];
      requestLines =
        entries: pkgs.writeText "requests" (lib.concatMapStrings (e: builtins.toJSON e + "\n") entries);

      # Case 3 runs after every run of the others.
      cases = [
        "1"
        "2"
      ];
    in
    pkgs.runCommand "flake-update-rehearsal"
      {
        nativeBuildInputs = [
          pkgs.git
          pkgs.jq
          pkgs.openssl
          pkgs.coreutils
          pkgs.gnugrep
          pkgs.diffutils
          (pkgs.python3.withPackages (ps: [ ps.cryptography ]))
        ];
        meta.description = "behavioural check: the flake-update programs against a fake forge";
      }
      ''
        set -euo pipefail
        fail() {
          echo "flake-update-rehearsal: $*" >&2
          exit 1
        }
        cd "$TMPDIR"
        export HOME="$TMPDIR/harness-home" GIT_CONFIG_NOSYSTEM=1
        mkdir -p "$HOME" key

        openssl genrsa -traditional -out key/app.pem 2048 2>/dev/null
        openssl rsa -in key/app.pem -pubout -out key/app.pub 2>/dev/null
        # An interior line of the key, the needle of every case 3 search.
        sed -n 5p key/app.pem >key/line
        # Stands in for a token the run must never use.
        echo '{ "token": { "data": { "token": "checkout-token" } } }' >nixbot-secrets.json

        forge_root="$TMPDIR/forge"
        bare="$forge_root/acme/widget.git"
        forge_pid=""
        trap '[ -z "$forge_pid" ] || kill "$forge_pid" 2>/dev/null || true' EXIT

        seed() {
          rm -rf "$forge_root" seed
          mkdir -p "$forge_root/acme"
          git init -q --bare -b main "$bare"
          git -C "$bare" config http.receivepack true
          git clone -q "$bare" seed 2>/dev/null
          printf '%s\n' ${lib.escapeShellArg seedLock} >seed/flake.lock
          git -C seed add flake.lock
          git -C seed -c user.name=seed -c user.email=seed@example.com commit -qm init
          git -C seed push -q origin HEAD:main
          rm -rf seed
          base="$(git -C "$bare" rev-parse main)"
        }

        start_forge() {
          rm -f port requests git-requests
          touch requests git-requests
          python3 ${./flake-update-forge.py} port requests git-requests "$forge_root" key/app.pub ${appId} "$1" &
          forge_pid=$!
          while [ ! -s port ]; do sleep 0.1; done
          port="$(cat port)"
        }

        stop_forge() {
          kill "$forge_pid"
          wait "$forge_pid" 2>/dev/null || true
          forge_pid=""
        }

        heads() {
          git -C "$bare" for-each-ref --format='%(refname:short) %(objectname)' refs/heads
        }

        # run_program <label> <program>: a fresh checkout as nixbot sets one
        # up, then the program as the registry's entry point runs it.
        run_program() {
          rm -rf checkout home run-tmp nix-calls violations
          mkdir home run-tmp
          touch nix-calls violations
          git clone -q "$bare" checkout
          git -C checkout remote set-url origin "http://x-access-token:checkout-token@127.0.0.1:$port/acme/widget.git"
          for prefix in "http://127.0.0.1:$port/" "git@127.0.0.1:"; do
            git -C checkout config --add \
              url."http://x-access-token:checkout-token@127.0.0.1:$port/".insteadOf "$prefix"
          done
          status=0
          (
            cd checkout
            FLAKE_UPDATER_PRIVATE_KEY="$(cat "$TMPDIR/key/app.pem")"
            export FLAKE_UPDATER_PRIVATE_KEY
            exec env -i PATH=${pkgs.coreutils}/bin HOME="$TMPDIR/home" TMPDIR="$TMPDIR/run-tmp" \
              GIT_CONFIG_NOSYSTEM=1 \
              HERCULES_CI_SECRETS_JSON="$TMPDIR/nixbot-secrets.json" \
              FLAKE_UPDATER_APP_ID=${appId} \
              FLAKE_UPDATER_PRIVATE_KEY="$FLAKE_UPDATER_PRIVATE_KEY" \
              FAKE_NIX_CALLS="$TMPDIR/nix-calls" \
              FAKE_NIX_VIOLATIONS="$TMPDIR/violations" \
              FAKE_NIX_KEY_LINE="$TMPDIR/key/line" \
              "$2"
          ) >"$1.out" 2>&1 || status=$?
          sed "s/^/$1> /" "$1.out"
        }

        check_no_key() {
          if [ -s violations ]; then
            cat violations >&2
            fail "$1: case 3: the key was within reach of nixbot's script"
          fi
          line="$(cat key/line)"
          if grep -rlF -- "$line" checkout home run-tmp "$forge_root"; then
            fail "$1: case 3: the files above hold a line of the key"
          fi
          for repo in checkout/.git "$bare"; do
            if git --git-dir="$repo" cat-file --batch-all-objects --batch | grep -F -- "$line" >/dev/null; then
              fail "$1: case 3: a git object in $repo holds a line of the key"
            fi
          done
          if [ -n "$(ls -A run-tmp)" ]; then
            fail "$1: case 3: the program left $(ls -A run-tmp) in its TMPDIR"
          fi
        }

        check_jwt() {
          invalid="$(jq -r 'select(.auth // "" | startswith("jwt-invalid")) | "\(.method) \(.path): \(.auth)"' requests)"
          [ -z "$invalid" ] || fail "$1: JWT check: $invalid"
        }

        check_auth() {
          bad="$(jq -c 'select(.auth != "jwt" and .auth != "minted" and (.auth // "" | startswith("jwt-invalid") | not))' requests)"
          [ -z "$bad" ] || fail "$1: authentication check: API calls not made with the minted token: $bad"
          bad="$(jq -c 'select(.token != "minted" or .user != "x-access-token")' git-requests)"
          [ -z "$bad" ] || fail "$1: authentication check: git requests not made with the minted token: $bad"
          # git's store helper rewrites the entry with the port's colon encoded.
          grep -Eqx "http://x-access-token:minted-token@127\.0\.0\.1(:|%3a)$port" home/.git-credentials ||
            fail "$1: authentication check: the credential store does not hold the minted token"
          if grep -q checkout-token home/.git-credentials; then
            fail "$1: authentication check: the credential store holds the checkout's token"
          fi
          grep -qx "access-tokens = 127.0.0.1:$port=minted-token" home/.config/nix/nix.conf ||
            fail "$1: authentication check: nix's access token is not the minted token"
        }

        # check_run <label>: what every successful run satisfies.
        check_run() {
          check_no_key "$1"
          check_jwt "$1"
          check_auth "$1"
          [ "$status" = 0 ] || fail "$1: the program exited $status"
          [ "$(tail -n1 requests | jq -r '"\(.method) \(.path) \(.auth)"')" = "DELETE /api/v3/installation/token minted" ] ||
            fail "$1: the minted token was not revoked at exit"
        }

        # check_moved <label> <input>...: the forge has main and an
        # update-<input> branch for exactly the inputs named, each one
        # bot-authored commit ahead of main.
        check_moved() {
          label="$1"
          shift
          expected="$(printf '%s\n' main "''${@/#/update-}" | sort)"
          [ "$(git -C "$bare" for-each-ref --format='%(refname:short)' refs/heads | sort)" = "$expected" ] ||
            fail "$label: branches are $(git -C "$bare" for-each-ref --format='%(refname:short)' refs/heads | tr '\n' ' '), expected $(echo $expected)"
          for input in "$@"; do
            branch="update-$input"
            [ "$(git -C "$bare" rev-parse "$branch^")" = "$base" ] &&
              [ "$(git -C "$bare" rev-list --count "main..$branch")" = 1 ] ||
              fail "$label: $branch is not one commit ahead of main"
            who="$(git -C "$bare" log -1 --format='%an <%ae>|%cn <%ce>' "$branch")"
            [ "$who" = ${lib.escapeShellArg "${author}|${author}"} ] ||
              fail "$label: commit author and committer of $branch are '$who', expected '${author}'"
          done
        }

        case_1() {
          seed
          start_forge installed

          run_program "case 1 run 1" ${programs.flake-update}
          check_run "case 1 run 1"
          grep -qxF "flake-update: App installation 777 on acme/widget" "case 1 run 1.out" ||
            fail "case 1 run 1: the log does not name the installation it looked up"
          mint="$(jq -c 'select(.path | endswith("/access_tokens")) | .body' requests | sort -u)"
          [ "$mint" = ${lib.escapeShellArg (builtins.toJSON mintRequest)} ] ||
            fail "case 1 run 1: the mint request is not restricted to the repository and two permissions: $mint"
          grep -q '"request":"POST git-receive-pack?"' git-requests || fail "case 1 run 1: nothing was pushed"
          check_moved "case 1 run 1" nixbot systems utils
          [ "$(grep -c . nix-calls)" = 3 ] || fail "case 1 run 1: expected one update per input: $(cat nix-calls)"

          run_program "case 1 run 1 nixpkgs" ${programs.flake-update-nixpkgs}
          check_run "case 1 run 1 nixpkgs"
          check_moved "case 1 run 1 nixpkgs" nixbot nixpkgs systems utils
          [ "$(grep -c . nix-calls)" = 1 ] && grep -q ' flake update nixpkgs ' nix-calls ||
            fail "case 1 run 1 nixpkgs: expected an update of nixpkgs alone: $(cat nix-calls)"

          before="$(heads)"
          run_program "case 1 run 2" ${programs.flake-update}
          check_run "case 1 run 2"
          run_program "case 1 run 2 nixpkgs" ${programs.flake-update-nixpkgs}
          check_run "case 1 run 2 nixpkgs"
          [ "$(heads)" = "$before" ] || fail "case 1 run 2: a branch head changed with no input moved"

          stop_forge
          diff -u ${
            requestLines (round false ++ round true)
          } requests || fail "case 1: unexpected API requests"
        }

        case_2() {
          seed
          start_forge uninstalled
          before="$(heads)"
          run_program "case 2" ${programs.flake-update}
          check_no_key "case 2"
          check_jwt "case 2"
          if grep -qF "flake-update: App installation" "case 2.out"; then
            fail "case 2: the log names an installation the lookup did not find"
          fi
          [ "$status" != 0 ] || fail "case 2: the program succeeded without an installation"
          [ "$(heads)" = "$before" ] || fail "case 2: a branch changed without an installation"
          if grep -q receive-pack git-requests; then fail "case 2: something was pushed"; fi
          stop_forge
          diff -u ${requestLines [ lookup ]} requests || fail "case 2: requests beyond the installation lookup"
        }

        ${lib.concatMapStrings (c: "case_${c}\n") cases}
        touch $out
      '';
in
{
  # The commit identity of the App's bot user, which ./pull-request-notes.nix
  # writes its notes commits as too.
  flake.lib.flakeUpdaterIdentity = {
    name = "vanixiets-flake-updater[bot]";
    email = "246545483+vanixiets-flake-updater[bot]@users.noreply.github.com";
  };

  # The root inputs each flake-update program takes, as nixbot's flakeUpdate
  # arguments. nixpkgs is the one package set the hosts build from, and an
  # update of it can change stdenv and so rebuild everything, so it has a
  # program of its own that runs an hour after the other
  # (./effects.nix). flake-update takes every other root input of
  # flake.lock but playwright-web-flake, read from the lock at each run.
  flake.lib.flakeUpdateSelections =
    let
      held = [ "nixpkgs" ];
    in
    {
      flake-update.excludeInputs = [ "playwright-web-flake" ] ++ held;
      flake-update-nixpkgs.inputs = held;
    };

  perSystem =
    { pkgs, system, ... }:
    let
      linux = system == "x86_64-linux";
    in
    {
      apps = lib.optionalAttrs linux (
        lib.mapAttrs (name: _: {
          type = "app";
          program = lib.getExe (mkFlakeUpdate pkgs pkgs.nix name);
        }) selections
      );
      testSizes.checks = lib.optionalAttrs (system == "x86_64-linux") {
        flake-update-rehearsal.class = "small";
      };
      checks = lib.optionalAttrs linux {
        flake-update-rehearsal = mkRehearsal pkgs;
      };
    };
}
